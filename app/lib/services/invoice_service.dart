import 'package:sqflite_common/sqlite_api.dart';

import '../core/clock.dart';
import '../core/errors.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'inventory_service.dart';
import 'ledger_service.dart';
import 'payment_service.dart';
import 'warranty_service.dart';

/// One invoice / quotation line. kind: service, part, transport, other.
class LineInput {
  final String kind;
  final String description;
  final int qtyMilli;
  final int unitPriceMinor;
  final String? itemId;
  final String? jobPartId;
  final int unitCostMinor;
  final int warrantyDays;
  LineInput({required this.kind, required this.description, this.qtyMilli = 1000, required this.unitPriceMinor,
      this.itemId, this.jobPartId, this.unitCostMinor = 0, this.warrantyDays = 0});

  int get total => Qty.lineTotal(qtyMilli, unitPriceMinor);

  static const kinds = ['service', 'part', 'transport', 'other'];
  static const revenueAccount = {'service': '4000', 'part': '4010', 'transport': '4020', 'other': '4090'};
}

class Totals {
  final int subtotal, discount, tax, total;
  Totals(this.subtotal, this.discount, this.tax, this.total);

  static Totals of(List<LineInput> lines, int discount, int taxBp) {
    final sub = lines.fold<int>(0, (s, l) => s + l.total);
    if (discount < 0) throw ValidationException('Discount cannot be negative');
    if (discount > sub) throw ValidationException('Discount cannot be more than the total');
    if (taxBp < 0 || taxBp > 10000) throw ValidationException('Tax rate must be between 0% and 100%');
    final tax = Money.percentBp(sub - discount, taxBp);
    return Totals(sub, discount, tax, sub - discount + tax);
  }
}

class InvoiceService extends Service {
  final LedgerService ledger;
  final InventoryService inventory;
  final PaymentService payments;
  final WarrantyService warranty;
  InvoiceService(super.ctx, this.ledger, this.inventory, this.payments, this.warranty);

  void _validate(List<LineInput> lines) {
    if (lines.isEmpty) throw ValidationException('Add at least one line');
    for (final l in lines) {
      if (!LineInput.kinds.contains(l.kind)) throw ValidationException('Invalid line type');
      if (l.description.trim().isEmpty) throw ValidationException('Each line needs a description');
      if (l.qtyMilli <= 0) throw ValidationException('Quantity must be more than zero');
      if (l.unitPriceMinor < 0) throw ValidationException('Price cannot be negative');
    }
  }

  /// Issues an invoice and posts revenue (earned, not cash) to the ledger.
  /// Part lines with an [LineInput.itemId] and no job part are taken out of
  /// stock now (counter sale). Job parts were already issued from stock.
  Future<String> create({
    required String customerId,
    required List<LineInput> lines,
    int discountMinor = 0,
    int taxBp = 0,
    String? date,
    String? dueDate,
    String? jobId,
    String? quotationId,
    String? notes,
    DatabaseExecutor? ex,
  }) async {
    requireWritable(Perm.invoicesCreate);
    _validate(lines);
    final totals = Totals.of(lines, discountMinor, taxBp);
    Future<String> run(DatabaseExecutor t) async {
      final cust = await t.query('customers', where: 'id = ?', whereArgs: [customerId]);
      if (cust.isEmpty) throw BusinessException('Customer not found');
      if (jobId != null) {
        final j = (await t.query('jobs', where: 'id = ?', whereArgs: [jobId])).first;
        if (j['invoice_id'] != null) {
          final prev = await t.query('invoices', where: 'id = ? AND status <> ?', whereArgs: [j['invoice_id'], 'void']);
          if (prev.isNotEmpty) throw BusinessException('This job already has invoice ${prev.first['invoice_no']}');
        }
        if (j['status'] == 'cancelled') throw BusinessException('Cannot invoice a cancelled job');
      }
      final d = date ?? clock.today();
      final id = newId();
      final no = await nextNumber(t, 'invoice');
      await t.insert('invoices', {
        'id': id, 'invoice_no': no, 'doc_type': 'invoice', 'customer_id': customerId, 'job_id': jobId,
        'quotation_id': quotationId, 'date': d, 'due_date': dueDate, 'subtotal_minor': totals.subtotal,
        'discount_minor': totals.discount, 'tax_bp': taxBp, 'tax_minor': totals.tax, 'total_minor': totals.total,
        'paid_minor': 0, 'credited_minor': 0, 'status': 'issued', 'notes': Service.str(notes),
        'created_by': userId, 'created_at': now, 'updated_at': now,
      });
      // Revenue lines grouped by account.
      final byAcc = <String, int>{};
      var cogs = 0;
      var order = 0;
      for (final l in lines) {
        var unitCost = l.unitCostMinor;
        var returnsStock = 0;
        if (l.kind == 'part' && l.itemId != null && l.jobPartId == null) {
          final (_, cost) = await inventory.move(t, l.itemId!, MoveType.sale, l.qtyMilli, refType: 'invoice', refId: id,
              note: no, date: d);
          unitCost = cost;
          returnsStock = 1;
          cogs += Qty.lineTotal(l.qtyMilli, cost);
        }
        final acc = LineInput.revenueAccount[l.kind]!;
        byAcc[acc] = (byAcc[acc] ?? 0) + l.total;
        await t.insert('invoice_items', {
          'id': newId(), 'invoice_id': id, 'kind': l.kind, 'item_id': l.itemId, 'job_part_id': l.jobPartId,
          'description': l.description.trim(), 'qty_milli': l.qtyMilli, 'unit_price_minor': l.unitPriceMinor,
          'unit_cost_minor': unitCost, 'total_minor': l.total, 'returns_stock': returnsStock,
          'warranty_days': l.warrantyDays, 'sort_order': order++,
        });
      }
      final jl = <JLine>[
        JLine.dr('1100', totals.total, partyType: 'customer', partyId: customerId),
        if (totals.discount > 0) JLine.dr('4900', totals.discount),
        for (final e in byAcc.entries) JLine.cr(e.key, e.value),
        if (totals.tax > 0) JLine.cr('2100', totals.tax),
      ];
      final jid = await ledger.post(t, date: d, sourceType: 'invoice', sourceId: id, memo: 'Invoice $no', lines: jl);
      String? cogsId;
      if (cogs > 0) {
        cogsId = await ledger.post(t, date: d, sourceType: 'invoice_cogs', sourceId: id, memo: 'Parts cost $no',
            lines: [JLine.dr('5000', cogs), JLine.cr('1200', cogs)]);
      }
      await t.update('invoices', {'journal_id': jid, 'cogs_journal_id': cogsId}, where: 'id = ?', whereArgs: [id]);
      if (jobId != null) {
        await t.update('jobs', {'invoice_id': id, 'updated_at': now}, where: 'id = ?', whereArgs: [jobId]);
        // Apply job advances to this invoice.
        final adv = await t.query('payments',
            where: "job_id = ? AND invoice_id IS NULL AND voided = 0 AND direction = 'in'", whereArgs: [jobId], orderBy: 'created_at');
        for (final p in adv) {
          await payments.allocateToInvoice(t, p['id'] as String, id);
        }
      }
      if (quotationId != null) {
        await t.update('quotations', {'converted_invoice_id': id, 'updated_at': now}, where: 'id = ?', whereArgs: [quotationId]);
      }
      await warranty.createForInvoice(t, id);
      await audit(t, 'invoice.create', 'invoice', id, {'no': no, 'total': totals.total, 'job': jobId});
      return id;
    }

    return ex != null ? run(ex) : db.transaction(run);
  }

  /// Builds invoice lines from a job card (labour, issued parts, transport).
  Future<List<LineInput>> linesFromJob(String jobId) async {
    final j = (await db.query('jobs', where: 'id = ?', whereArgs: [jobId])).first;
    final parts = await db.query('job_parts', where: "job_id = ? AND status = 'issued'", whereArgs: [jobId]);
    final desc = [j['service_type'], j['equipment_name']].where((e) => e != null && '$e'.isNotEmpty).join(' - ');
    return [
      if ((j['labour_minor'] as int) > 0)
        LineInput(kind: 'service', description: desc.isEmpty ? 'Service charges' : 'Labour: $desc',
            unitPriceMinor: j['labour_minor'] as int, warrantyDays: j['warranty_days'] as int),
      for (final p in parts)
        LineInput(kind: 'part', description: p['description'] as String, qtyMilli: p['qty_milli'] as int,
            unitPriceMinor: p['unit_price_minor'] as int, itemId: p['item_id'] as String?, jobPartId: p['id'] as String,
            unitCostMinor: p['unit_cost_minor'] as int, warrantyDays: p['warranty_days'] as int),
      if ((j['transport_minor'] as int) > 0)
        LineInput(kind: 'transport', description: 'Transport / visit charges', unitPriceMinor: j['transport_minor'] as int),
    ];
  }

  Future<String> createFromJob(String jobId, {int taxBp = 0, String? date, String? dueDate, String? notes}) async {
    final j = (await db.query('jobs', where: 'id = ?', whereArgs: [jobId])).first;
    final lines = await linesFromJob(jobId);
    if (lines.isEmpty) throw BusinessException('Job has no labour, parts or transport charges to invoice');
    return create(customerId: j['customer_id'] as String, lines: lines, discountMinor: j['discount_minor'] as int,
        taxBp: taxBp, date: date, dueDate: dueDate, jobId: jobId, quotationId: j['quotation_id'] as String?, notes: notes);
  }

  /// Voids an invoice with no payments: reverses revenue, returns counter-sale
  /// stock, removes warranties. Paid invoices need a credit note instead.
  Future<void> voidInvoice(String invoiceId, String reason) async {
    requireWritable(Perm.invoicesVoid);
    if (reason.trim().isEmpty) throw ValidationException('Reason is required');
    await db.transaction((t) async {
      final inv = (await t.query('invoices', where: 'id = ?', whereArgs: [invoiceId])).first;
      if (inv['status'] == 'void') throw BusinessException('Invoice is already void');
      if ((inv['credited_minor'] as int) > 0) throw BusinessException('Invoice has credit notes; it cannot be voided');
      final paid = await t.query('payments', where: 'invoice_id = ? AND voided = 0', whereArgs: [invoiceId]);
      final d = clock.today();
      // Payments that were job advances go back to being unallocated customer credit.
      for (final p in paid) {
        if (p['kind'] != 'advance' && p['kind'] != 'on_account') {
          throw BusinessException('Invoice has payments. Void the payments or issue a credit note.');
        }
      }
      for (final p in paid) {
        await t.update('payments', {'invoice_id': null}, where: 'id = ?', whereArgs: [p['id']]);
      }
      await ledger.reverse(t, inv['journal_id'] as String, date: d, memo: 'Void ${inv['invoice_no']}: $reason');
      if (inv['cogs_journal_id'] != null) {
        await ledger.reverse(t, inv['cogs_journal_id'] as String, date: d);
      }
      final items = await t.query('invoice_items', where: 'invoice_id = ? AND returns_stock = 1', whereArgs: [invoiceId]);
      for (final it in items) {
        await inventory.move(t, it['item_id'] as String, MoveType.customerReturn, it['qty_milli'] as int,
            unitCost: it['unit_cost_minor'] as int, refType: 'invoice_void', refId: invoiceId, note: 'Void ${inv['invoice_no']}');
      }
      await t.update('invoices', {'status': 'void', 'paid_minor': 0, 'void_reason': reason, 'updated_at': now},
          where: 'id = ?', whereArgs: [invoiceId]);
      if (inv['job_id'] != null) {
        await t.update('jobs', {'invoice_id': null, 'updated_at': now}, where: 'id = ?', whereArgs: [inv['job_id']]);
      }
      await t.update('warranties', {'status': 'void'}, where: 'invoice_id = ?', whereArgs: [invoiceId]);
      await audit(t, 'invoice.void', 'invoice', invoiceId, {'reason': reason});
    });
  }

  /// Credit note against an invoice (full or partial). Returned parts go back
  /// into stock and their cost is taken out of cost-of-parts.
  /// [lines] entries: invoiceItemId -> qtyMilli to credit.
  Future<String> creditNote(String invoiceId, {required Map<String, int> lines, required String reason, String? date}) async {
    requireWritable(Perm.paymentsRefund);
    if (reason.trim().isEmpty) throw ValidationException('Reason is required');
    if (lines.isEmpty) throw ValidationException('Choose what to credit');
    return db.transaction((t) async {
      final inv = (await t.query('invoices', where: 'id = ?', whereArgs: [invoiceId])).first;
      if (inv['status'] == 'void' || inv['doc_type'] != 'invoice') throw BusinessException('Invoice cannot be credited');
      final d = date ?? clock.today();
      final id = newId();
      final no = await nextNumber(t, 'credit_note');
      final invSub = inv['subtotal_minor'] as int;
      var sub = 0;
      var cogsBack = 0;
      final rows = <Map<String, Object?>>[];
      for (final e in lines.entries) {
        final it = (await t.query('invoice_items', where: 'id = ? AND invoice_id = ?', whereArgs: [e.key, invoiceId]));
        if (it.isEmpty) throw ValidationException('Line not on this invoice');
        final row = it.first;
        final already = (await t.rawQuery(
                'SELECT COALESCE(SUM(ii.qty_milli),0) q FROM invoice_items ii JOIN invoices c ON c.id = ii.invoice_id '
                "WHERE c.original_invoice_id = ? AND c.doc_type = 'credit_note' AND c.status <> 'void' AND ii.job_part_id = ?",
                [invoiceId, e.key]))
            .first['q'] as int;
        final maxQty = (row['qty_milli'] as int) - already;
        if (e.value <= 0 || e.value > maxQty) {
          throw ValidationException('Credit quantity for "${row['description']}" must be between 0 and ${Qty.format(maxQty)}');
        }
        final amt = Qty.lineTotal(e.value, row['unit_price_minor'] as int);
        sub += amt;
        final stockable = row['kind'] == 'part' && row['item_id'] != null;
        if (stockable) cogsBack += Qty.lineTotal(e.value, row['unit_cost_minor'] as int);
        rows.add({'row': row, 'qty': e.value, 'amt': amt, 'stock': stockable});
      }
      // Discount and tax are credited in proportion to the lines credited.
      final disc = invSub == 0 ? 0 : (inv['discount_minor'] as int) * sub ~/ invSub;
      final tax = Money.percentBp(sub - disc, inv['tax_bp'] as int);
      final total = sub - disc + tax;
      final remaining = (inv['total_minor'] as int) - (inv['credited_minor'] as int);
      if (total > remaining) throw ValidationException('Credit is more than what remains on the invoice');
      await t.insert('invoices', {
        'id': id, 'invoice_no': no, 'doc_type': 'credit_note', 'customer_id': inv['customer_id'], 'job_id': inv['job_id'],
        'original_invoice_id': invoiceId, 'date': d, 'subtotal_minor': sub, 'discount_minor': disc, 'tax_bp': inv['tax_bp'],
        'tax_minor': tax, 'total_minor': total, 'paid_minor': 0, 'credited_minor': 0, 'status': 'issued',
        'notes': reason, 'created_by': userId, 'created_at': now, 'updated_at': now,
      });
      var order = 0;
      for (final r in rows) {
        final row = r['row'] as Map<String, Object?>;
        await t.insert('invoice_items', {
          'id': newId(), 'invoice_id': id, 'kind': row['kind'], 'item_id': row['item_id'], 'job_part_id': row['id'],
          'description': row['description'], 'qty_milli': r['qty'], 'unit_price_minor': row['unit_price_minor'],
          'unit_cost_minor': row['unit_cost_minor'], 'total_minor': r['amt'], 'returns_stock': r['stock'] == true ? 1 : 0,
          'sort_order': order++,
        });
        if (r['stock'] == true) {
          await inventory.move(t, row['item_id'] as String, MoveType.customerReturn, r['qty'] as int,
              unitCost: row['unit_cost_minor'] as int, refType: 'credit_note', refId: id, note: no, date: d);
          if (row['job_part_id'] != null) {
            await t.update('job_parts', {'status': 'returned', 'returned_at': now}, where: 'id = ? AND qty_milli = ?',
                whereArgs: [row['job_part_id'], r['qty']]);
          }
        }
      }
      final jid = await ledger.post(t, date: d, sourceType: 'credit_note', sourceId: id, memo: 'Credit note $no for ${inv['invoice_no']}',
          lines: [
            JLine.dr('4910', sub - disc),
            if (tax > 0) JLine.dr('2100', tax),
            JLine.cr('1100', total, partyType: 'customer', partyId: inv['customer_id'] as String),
          ]);
      String? cj;
      if (cogsBack > 0) {
        cj = await ledger.post(t, date: d, sourceType: 'credit_note_cogs', sourceId: id, memo: 'Parts returned $no',
            lines: [JLine.dr('1200', cogsBack), JLine.cr('5000', cogsBack)]);
      }
      await t.update('invoices', {'journal_id': jid, 'cogs_journal_id': cj}, where: 'id = ?', whereArgs: [id]);
      await t.rawUpdate('UPDATE invoices SET credited_minor = credited_minor + ? WHERE id = ?', [total, invoiceId]);
      await payments.refreshInvoiceStatus(t, invoiceId);
      await audit(t, 'invoice.credit_note', 'invoice', id, {'invoice': invoiceId, 'total': total, 'reason': reason});
      return id;
    });
  }

  Future<Map<String, Object?>> get(String id) async {
    require(Perm.invoicesView);
    final r = await db.rawQuery(
        'SELECT i.*, c.name AS customer_name, c.phone AS customer_phone, c.whatsapp AS customer_whatsapp, c.code AS customer_code, '
        'j.job_no FROM invoices i JOIN customers c ON c.id = i.customer_id LEFT JOIN jobs j ON j.id = i.job_id WHERE i.id = ?',
        [id]);
    if (r.isEmpty) throw BusinessException('Invoice not found');
    return r.first;
  }

  Future<List<Map<String, Object?>>> items(String invoiceId) =>
      db.query('invoice_items', where: 'invoice_id = ?', whereArgs: [invoiceId], orderBy: 'sort_order');

  Future<List<Map<String, Object?>>> list({String query = '', String? status, String? from, String? to, String? customerId, String docType = 'invoice'}) {
    require(Perm.invoicesView);
    final w = <String>['i.doc_type = ?'];
    final a = <Object?>[docType];
    if (query.trim().isNotEmpty) {
      w.add('(i.invoice_no LIKE ? OR c.name LIKE ? OR c.phone LIKE ?)');
      a.addAll(['%${query.trim()}%', '%${query.trim()}%', '%${query.trim()}%']);
    }
    if (status == 'unpaid') {
      w.add("i.status IN ('issued','partially_paid')");
    } else if (status != null) {
      w.add('i.status = ?');
      a.add(status);
    }
    if (from != null) {
      w.add('i.date >= ?');
      a.add(from);
    }
    if (to != null) {
      w.add('i.date <= ?');
      a.add(to);
    }
    if (customerId != null) {
      w.add('i.customer_id = ?');
      a.add(customerId);
    }
    return db.rawQuery(
        'SELECT i.*, c.name AS customer_name, c.phone AS customer_phone, '
        '(i.total_minor - i.paid_minor - i.credited_minor) AS balance_minor FROM invoices i '
        'JOIN customers c ON c.id = i.customer_id WHERE ${w.join(' AND ')} ORDER BY i.date DESC, i.created_at DESC LIMIT 500',
        a);
  }

  Future<List<Map<String, Object?>>> overdue() async => db.rawQuery(
      "SELECT i.*, c.name AS customer_name FROM invoices i JOIN customers c ON c.id = i.customer_id WHERE i.doc_type = 'invoice' "
      "AND i.status IN ('issued','partially_paid') AND i.due_date IS NOT NULL AND i.due_date < ? ORDER BY i.due_date",
      [clock.today()]);

  static String dueIn(Clock c, int days) => addDays(c.today(), days);
}
