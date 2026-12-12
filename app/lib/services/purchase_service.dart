import '../core/errors.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'inventory_service.dart';
import 'ledger_service.dart';
import 'payment_service.dart';

class PurchaseLine {
  final String itemId;
  final int qtyMilli;
  final int unitCostMinor;
  PurchaseLine(this.itemId, this.qtyMilli, this.unitCostMinor);
  int get total => Qty.lineTotal(qtyMilli, unitCostMinor);
}

class PurchaseService extends Service {
  final LedgerService ledger;
  final InventoryService inventory;
  final PaymentService payments;
  PurchaseService(super.ctx, this.ledger, this.inventory, this.payments);

  /// Stock purchase on credit (and optionally paid now). Stock goes up at
  /// the purchase cost; the supplier's balance goes up.
  Future<String> create({
    required String supplierId,
    required List<PurchaseLine> lines,
    String? supplierInvoiceNo,
    String? date,
    String? note,
    int paidNowMinor = 0,
    String paidMethod = 'cash',
    String? paidAccountId,
    required String idempotencyKey,
  }) async {
    requireWritable(Perm.purchasesManage);
    if (lines.isEmpty) throw ValidationException('Add at least one item');
    for (final l in lines) {
      if (l.qtyMilli <= 0 || l.unitCostMinor < 0) throw ValidationException('Check quantities and prices');
    }
    final total = lines.fold<int>(0, (s, l) => s + l.total);
    if (paidNowMinor < 0 || paidNowMinor > total) throw ValidationException('Paid amount must be between 0 and the total');
    return db.transaction((t) async {
      final dup = await t.query('purchases', where: 'idempotency_key = ?', whereArgs: [idempotencyKey]);
      if (dup.isNotEmpty) return dup.first['id'] as String;
      final d = date ?? clock.today();
      final id = newId();
      final no = await nextNumber(t, 'purchase');
      await t.insert('purchases', {
        'id': id, 'purchase_no': no, 'supplier_id': supplierId, 'kind': 'purchase', 'supplier_invoice_no': Service.str(supplierInvoiceNo),
        'date': d, 'total_minor': total, 'status': 'posted', 'note': Service.str(note), 'idempotency_key': idempotencyKey, 'created_by': userId, 'created_at': now,
      });
      for (final l in lines) {
        await t.insert('purchase_items', {
          'id': newId(), 'purchase_id': id, 'item_id': l.itemId, 'qty_milli': l.qtyMilli, 'unit_cost_minor': l.unitCostMinor, 'total_minor': l.total,
        });
        await inventory.move(t, l.itemId, MoveType.purchase, l.qtyMilli, unitCost: l.unitCostMinor, refType: 'purchase', refId: id, note: no, date: d);
        await t.update('items', {'purchase_price_minor': l.unitCostMinor, 'supplier_id': supplierId}, where: 'id = ?', whereArgs: [l.itemId]);
      }
      final jid = await ledger.post(t, date: d, sourceType: 'purchase', sourceId: id, memo: 'Purchase $no${note == null ? '' : ' - $note'}',
          lines: [JLine.dr('1200', total), JLine.cr('2000', total, partyType: 'supplier', partyId: supplierId)]);
      await t.update('purchases', {'journal_id': jid}, where: 'id = ?', whereArgs: [id]);
      if (paidNowMinor > 0) {
        await payments.payToSupplier(supplierId: supplierId, amountMinor: paidNowMinor, method: paidMethod, accountId: paidAccountId,
            date: d, purchaseId: id, idempotencyKey: 'pur:$idempotencyKey', confirmDuplicate: true, ex: t);
      }
      await audit(t, 'purchase.create', 'purchase', id, {'no': no, 'total': total});
      return id;
    });
  }

  /// Returns stock to the supplier. The supplier balance goes down by the
  /// purchase cost; any difference to our average cost is a stock gain/loss.
  Future<String> createReturn({required String supplierId, required List<PurchaseLine> lines, String? originalPurchaseId, String? note, String? date}) async {
    requireWritable(Perm.purchasesManage);
    if (lines.isEmpty) throw ValidationException('Add at least one item');
    return db.transaction((t) async {
      final d = date ?? clock.today();
      final id = newId();
      final no = await nextNumber(t, 'purchase_return');
      final total = lines.fold<int>(0, (s, l) => s + l.total);
      await t.insert('purchases', {
        'id': id, 'purchase_no': no, 'supplier_id': supplierId, 'kind': 'return', 'date': d, 'total_minor': total,
        'status': 'posted', 'original_id': originalPurchaseId, 'note': Service.str(note), 'created_by': userId, 'created_at': now,
      });
      var stockValue = 0;
      for (final l in lines) {
        if (l.qtyMilli <= 0) throw ValidationException('Quantity must be more than zero');
        await t.insert('purchase_items', {
          'id': newId(), 'purchase_id': id, 'item_id': l.itemId, 'qty_milli': l.qtyMilli, 'unit_cost_minor': l.unitCostMinor, 'total_minor': l.total,
        });
        final (_, cost) = await inventory.move(t, l.itemId, MoveType.purchaseReturn, l.qtyMilli, refType: 'purchase_return', refId: id, note: no, date: d);
        stockValue += Qty.lineTotal(l.qtyMilli, cost);
      }
      final diff = total - stockValue; // >0: supplier credits more than our cost (gain)
      final jid = await ledger.post(t, date: d, sourceType: 'purchase_return', sourceId: id, memo: 'Purchase return $no', lines: [
        JLine.dr('2000', total, partyType: 'supplier', partyId: supplierId),
        JLine.cr('1200', stockValue),
        if (diff > 0) JLine.cr('5280', diff),
        if (diff < 0) JLine.dr('5280', -diff),
      ]);
      await t.update('purchases', {'journal_id': jid}, where: 'id = ?', whereArgs: [id]);
      await audit(t, 'purchase.return', 'purchase', id, {'total': total});
      return id;
    });
  }

  /// Cancels a purchase entered by mistake (only while its stock is still on hand).
  Future<void> cancel(String purchaseId, String reason) async {
    requireWritable(Perm.purchasesManage);
    await db.transaction((t) async {
      final p = (await t.query('purchases', where: 'id = ?', whereArgs: [purchaseId])).first;
      if (p['status'] == 'cancelled') throw BusinessException('Already cancelled');
      if (p['kind'] != 'purchase') throw BusinessException('Only purchases can be cancelled');
      final paid = await t.query('payments', where: 'purchase_id = ? AND voided = 0', whereArgs: [purchaseId]);
      if (paid.isNotEmpty) throw BusinessException('Void the payment made with this purchase first');
      final items = await t.query('purchase_items', where: 'purchase_id = ?', whereArgs: [purchaseId]);
      for (final it in items) {
        await inventory.move(t, it['item_id'] as String, MoveType.purchaseReturn, it['qty_milli'] as int,
            unitCost: it['unit_cost_minor'] as int, refType: 'purchase_cancel', refId: purchaseId, note: 'Cancel ${p['purchase_no']}');
      }
      await ledger.reverse(t, p['journal_id'] as String, date: clock.today(), memo: 'Cancel ${p['purchase_no']}: $reason');
      await t.update('purchases', {'status': 'cancelled'}, where: 'id = ?', whereArgs: [purchaseId]);
      await audit(t, 'purchase.cancel', 'purchase', purchaseId, {'reason': reason});
    });
  }

  Future<List<Map<String, Object?>>> list({String? supplierId, String? from, String? to}) => db.rawQuery(
      'SELECT p.*, s.name AS supplier_name FROM purchases p JOIN suppliers s ON s.id = p.supplier_id '
      'WHERE (? IS NULL OR p.supplier_id = ?) AND (? IS NULL OR p.date >= ?) AND (? IS NULL OR p.date <= ?) '
      'ORDER BY p.date DESC, p.created_at DESC LIMIT 500',
      [supplierId, supplierId, from, from, to, to]);

  Future<List<Map<String, Object?>>> items(String purchaseId) => db.rawQuery(
      'SELECT pi.*, i.name, i.unit FROM purchase_items pi JOIN items i ON i.id = pi.item_id WHERE pi.purchase_id = ?', [purchaseId]);
}
