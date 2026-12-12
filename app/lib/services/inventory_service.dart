import 'package:sqflite_common/sqlite_api.dart';

import '../core/errors.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'ledger_service.dart';

/// Stock movement types. Inbound types increase stock.
class MoveType {
  static const opening = 'opening';
  static const purchase = 'purchase';
  static const purchaseReturn = 'purchase_return';
  static const jobIssue = 'job_issue';
  static const jobReturn = 'job_return';
  static const sale = 'sale';
  static const customerReturn = 'customer_return';
  static const adjustIn = 'adjust_in';
  static const adjustOut = 'adjust_out';
  static const damaged = 'damaged';
  static const inbound = {opening, purchase, jobReturn, customerReturn, adjustIn};
}

class InventoryService extends Service {
  final LedgerService ledger;
  InventoryService(super.ctx, this.ledger);

  Future<String> saveItem({
    String? id,
    required String name,
    String? sku,
    String? barcode,
    String unit = 'pcs',
    String? category,
    required int purchasePriceMinor,
    required int salePriceMinor,
    int minQtyMilli = 0,
    String? supplierId,
    int warrantyDays = 0,
    int openingQtyMilli = 0,
    bool active = true,
  }) async {
    requireWritable(Perm.inventoryManage);
    if (name.trim().isEmpty) throw ValidationException('Item name is required');
    if (purchasePriceMinor < 0 || salePriceMinor < 0) throw ValidationException('Prices cannot be negative');
    if (openingQtyMilli < 0) throw ValidationException('Opening stock cannot be negative');
    final iid = id ?? newId();
    await db.transaction((t) async {
      final skuVal = Service.str(sku);
      if (skuVal != null) {
        final clash = await t.query('items', where: 'sku = ? AND id <> ?', whereArgs: [skuVal, iid]);
        if (clash.isNotEmpty) throw ValidationException('SKU already used by ${clash.first['name']}');
      }
      final data = {
        'name': name.trim(), 'sku': skuVal ?? (id == null ? await nextNumber(t, 'item') : null),
        'barcode': Service.str(barcode), 'unit': unit, 'category': Service.str(category),
        'purchase_price_minor': purchasePriceMinor, 'sale_price_minor': salePriceMinor, 'min_qty_milli': minQtyMilli,
        'supplier_id': supplierId, 'warranty_days': warrantyDays, 'active': active ? 1 : 0, 'updated_at': now,
      };
      if (id == null) {
        await t.insert('items', {...data, 'id': iid, 'qty_milli': 0, 'avg_cost_minor': purchasePriceMinor, 'created_at': now});
        if (openingQtyMilli > 0) {
          await move(t, iid, MoveType.opening, openingQtyMilli, unitCost: purchasePriceMinor, note: 'Opening stock');
          final value = Qty.lineTotal(openingQtyMilli, purchasePriceMinor);
          if (value > 0) {
            await ledger.post(t, date: clock.today(), sourceType: 'stock_opening', sourceId: iid, memo: 'Opening stock: $name',
                lines: [JLine.dr('1200', value), JLine.cr('3900', value)]);
          }
        }
      } else {
        if (data['sku'] == null) data.remove('sku');
        await t.update('items', data, where: 'id = ?', whereArgs: [id]);
      }
      await audit(t, 'item.save', 'item', iid, {'name': name});
    });
    return iid;
  }

  Future<Map<String, Object?>> item(DatabaseExecutor ex, String id) async {
    final r = await ex.query('items', where: 'id = ?', whereArgs: [id]);
    if (r.isEmpty) throw BusinessException('Item not found');
    return r.first;
  }

  /// Low-level stock movement inside the caller's transaction. Positive
  /// [qtyMilli] for inbound types, the method applies the sign itself.
  /// Returns (movementId, unitCostUsed).
  Future<(String, int)> move(DatabaseExecutor ex, String itemId, String type, int qtyMilli,
      {int? unitCost, String? refType, String? refId, String? note, bool allowNegative = false, String? reversesId, String? date}) async {
    if (qtyMilli <= 0) throw ValidationException('Quantity must be more than zero');
    final it = await item(ex, itemId);
    final inbound = MoveType.inbound.contains(type);
    final oldQty = it['qty_milli'] as int;
    final oldAvg = it['avg_cost_minor'] as int;
    final signed = inbound ? qtyMilli : -qtyMilli;
    final newQty = oldQty + signed;
    if (newQty < 0 && !allowNegative) {
      throw BusinessException('Not enough stock for ${it['name']}: available ${Qty.format(oldQty)} ${it['unit']}');
    }
    if (newQty < 0 && !(ctx.session?.can(Perm.inventoryAllowNegative) ?? false)) {
      throw PermissionDenied(Perm.inventoryAllowNegative);
    }
    final cost = unitCost ?? oldAvg;
    var newAvg = oldAvg;
    if (inbound && newQty > 0) {
      if (oldQty <= 0) {
        newAvg = cost;
      } else {
        // Weighted average, rounded to the nearest paisa.
        final num = oldQty * oldAvg + qtyMilli * cost;
        newAvg = (num + newQty ~/ 2) ~/ newQty;
      }
    }
    final mid = newId();
    await ex.insert('stock_movements', {
      'id': mid, 'item_id': itemId, 'date': date ?? clock.today(), 'type': type, 'qty_milli': signed,
      'unit_cost_minor': cost, 'balance_after_milli': newQty, 'ref_type': refType, 'ref_id': refId,
      'reverses_id': reversesId, 'note': note, 'created_by': userId, 'created_at': now,
    });
    await ex.update('items', {'qty_milli': newQty, 'avg_cost_minor': newAvg, 'updated_at': now},
        where: 'id = ?', whereArgs: [itemId]);
    return (mid, cost);
  }

  /// Manual stock adjustment / damage write-off, posted to the ledger at
  /// average cost.
  Future<void> adjust(String itemId, String type, int qtyMilli, {String? note, bool allowNegative = false}) async {
    requireWritable(Perm.inventoryAdjust);
    if (![MoveType.adjustIn, MoveType.adjustOut, MoveType.damaged].contains(type)) {
      throw ValidationException('Invalid adjustment type');
    }
    if (note == null || note.trim().isEmpty) throw ValidationException('Please write a reason for the adjustment');
    await db.transaction((t) async {
      final it = await item(t, itemId);
      final (mid, cost) = await move(t, itemId, type, qtyMilli, note: note, allowNegative: allowNegative,
          unitCost: type == MoveType.adjustIn ? it['avg_cost_minor'] as int : null);
      final value = Qty.lineTotal(qtyMilli, cost);
      if (value > 0) {
        await ledger.post(t, date: clock.today(), sourceType: 'stock_adjustment', sourceId: mid,
            memo: '${type == MoveType.damaged ? 'Damaged' : 'Adjustment'}: ${it['name']} - $note',
            lines: type == MoveType.adjustIn
                ? [JLine.dr('1200', value), JLine.cr('5280', value)]
                : [JLine.dr('5280', value), JLine.cr('1200', value)]);
      }
      await audit(t, 'stock.$type', 'item', itemId, {'qty': Qty.format(qtyMilli), 'note': note});
    });
  }

  Future<List<Map<String, Object?>>> list({String query = '', bool lowOnly = false, bool includeInactive = false}) async {
    require(Perm.inventoryView);
    final q = query.trim();
    final rows = await db.rawQuery(
        'SELECT i.*, s.name AS supplier_name FROM items i LEFT JOIN suppliers s ON s.id = i.supplier_id '
        'WHERE (? = 1 OR i.active = 1) AND (i.name LIKE ? OR COALESCE(i.sku,\'\') LIKE ? OR COALESCE(i.barcode,\'\') = ?) '
        '${lowOnly ? 'AND i.qty_milli <= i.min_qty_milli AND i.min_qty_milli > 0' : ''} ORDER BY i.name',
        [includeInactive ? 1 : 0, '%$q%', '%$q%', q]);
    if (session.can(Perm.viewCostPrices)) return rows;
    return rows.map((r) => {...r, 'purchase_price_minor': null, 'avg_cost_minor': null}).toList();
  }

  Future<Map<String, Object?>?> byBarcode(String code) async {
    final r = await db.query('items', where: '(barcode = ? OR sku = ?) AND active = 1', whereArgs: [code, code]);
    return r.isEmpty ? null : r.first;
  }

  Future<List<Map<String, Object?>>> movements(String itemId) =>
      db.query('stock_movements', where: 'item_id = ?', whereArgs: [itemId], orderBy: 'created_at DESC');

  Future<int> valuation() async {
    final r = await db.rawQuery('SELECT COALESCE(SUM(qty_milli * avg_cost_minor),0) v FROM items WHERE qty_milli > 0');
    return ((r.first['v'] as num).toInt() + 500) ~/ 1000;
  }

  Future<int> lowStockCount() async {
    final r = await db.rawQuery('SELECT COUNT(*) c FROM items WHERE active = 1 AND min_qty_milli > 0 AND qty_milli <= min_qty_milli');
    return r.first['c'] as int;
  }
}
