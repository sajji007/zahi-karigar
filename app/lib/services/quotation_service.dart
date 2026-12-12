import '../core/clock.dart';
import '../core/errors.dart';
import '../core/ids.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'invoice_service.dart';
import 'job_service.dart';

class QuoteStatus {
  static const draft = 'draft', sent = 'sent', approved = 'approved', rejected = 'rejected', expired = 'expired';
  static const all = [draft, sent, approved, rejected, expired];
}

class QuotationService extends Service {
  final InvoiceService invoices;
  final JobService jobs;
  QuotationService(super.ctx, this.invoices, this.jobs);

  Future<String> save({
    String? id,
    required String customerId,
    required List<LineInput> lines,
    int discountMinor = 0,
    int taxBp = 0,
    String? serviceDetails,
    String? categoryId,
    String? jobId,
    String? date,
    int validDays = 15,
    String? terms,
  }) async {
    requireWritable(Perm.quotationsManage);
    if (lines.isEmpty) throw ValidationException('Add at least one line');
    for (final l in lines) {
      if (l.description.trim().isEmpty || l.qtyMilli <= 0 || l.unitPriceMinor < 0) {
        throw ValidationException('Check the quotation lines');
      }
    }
    final totals = Totals.of(lines, discountMinor, taxBp);
    final qid = id ?? newId();
    await db.transaction((t) async {
      final d = date ?? clock.today();
      final data = {
        'customer_id': customerId, 'job_id': jobId, 'category_id': categoryId, 'service_details': Service.str(serviceDetails),
        'date': d, 'valid_until': addDays(d, validDays), 'subtotal_minor': totals.subtotal, 'discount_minor': totals.discount,
        'tax_bp': taxBp, 'tax_minor': totals.tax, 'total_minor': totals.total, 'terms': Service.str(terms), 'updated_at': now,
      };
      if (id == null) {
        await t.insert('quotations', {...data, 'id': qid, 'quote_no': await nextNumber(t, 'quotation'), 'status': QuoteStatus.draft,
            'created_by': userId, 'created_at': now});
      } else {
        final q = (await t.query('quotations', where: 'id = ?', whereArgs: [id])).first;
        if (q['status'] != QuoteStatus.draft && q['status'] != QuoteStatus.sent) {
          throw BusinessException('Only draft or sent quotations can be edited. Duplicate it instead.');
        }
        await t.update('quotations', data, where: 'id = ?', whereArgs: [id]);
        await t.delete('quotation_items', where: 'quotation_id = ?', whereArgs: [id]);
      }
      var order = 0;
      for (final l in lines) {
        await t.insert('quotation_items', {
          'id': newId(), 'quotation_id': qid, 'kind': l.kind, 'item_id': l.itemId, 'description': l.description.trim(),
          'qty_milli': l.qtyMilli, 'unit_price_minor': l.unitPriceMinor, 'total_minor': l.total, 'sort_order': order++,
        });
      }
      if (jobId != null) {
        await t.update('jobs', {'quotation_id': qid, 'updated_at': now}, where: 'id = ?', whereArgs: [jobId]);
      }
      await audit(t, id == null ? 'quotation.create' : 'quotation.update', 'quotation', qid, {'total': totals.total});
    });
    return qid;
  }

  Future<List<LineInput>> lines(String quotationId) async => [
        for (final r in await db.query('quotation_items', where: 'quotation_id = ?', whereArgs: [quotationId], orderBy: 'sort_order'))
          LineInput(kind: r['kind'] as String, description: r['description'] as String, qtyMilli: r['qty_milli'] as int,
              unitPriceMinor: r['unit_price_minor'] as int, itemId: r['item_id'] as String?)
      ];

  Future<Map<String, Object?>> get(String id) async {
    require(Perm.quotationsView);
    await expireOld();
    final r = await db.rawQuery(
        'SELECT q.*, c.name AS customer_name, c.phone AS customer_phone, c.whatsapp AS customer_whatsapp, '
        'u.display_name AS approved_by_name FROM quotations q JOIN customers c ON c.id = q.customer_id '
        'LEFT JOIN users u ON u.id = q.approved_by WHERE q.id = ?',
        [id]);
    if (r.isEmpty) throw BusinessException('Quotation not found');
    return r.first;
  }

  Future<String> duplicate(String id) async {
    final q = await get(id);
    return save(customerId: q['customer_id'] as String, lines: await lines(id), discountMinor: q['discount_minor'] as int,
        taxBp: q['tax_bp'] as int, serviceDetails: q['service_details'] as String?, categoryId: q['category_id'] as String?,
        terms: q['terms'] as String?);
  }

  Future<void> markSent(String id) => _setStatus(id, QuoteStatus.sent, Perm.quotationsManage);

  /// Offline approval: an authorised user records that the customer agreed
  /// (in person or by phone), with a note of how.
  Future<void> recordDecision(String id, {required bool approved, required String note}) async {
    if (note.trim().isEmpty) throw ValidationException('Write how the customer confirmed (e.g. "approved on phone")');
    await _setStatus(id, approved ? QuoteStatus.approved : QuoteStatus.rejected, Perm.quotationsApprove, note: note);
  }

  Future<void> _setStatus(String id, String status, String perm, {String? note}) async {
    requireWritable(perm);
    await expireOld();
    await db.transaction((t) async {
      final q = (await t.query('quotations', where: 'id = ?', whereArgs: [id])).first;
      final from = q['status'] as String;
      final ok = switch (status) {
        QuoteStatus.sent => from == QuoteStatus.draft || from == QuoteStatus.sent,
        QuoteStatus.approved || QuoteStatus.rejected => from == QuoteStatus.draft || from == QuoteStatus.sent,
        _ => false,
      };
      if (!ok) throw BusinessException('Quotation is $from and cannot become $status');
      await t.update('quotations', {
        'status': status, 'updated_at': now,
        if (status == QuoteStatus.approved || status == QuoteStatus.rejected) ...{
          'approved_by': userId, 'approved_at': now, 'approval_note': note,
        },
      }, where: 'id = ?', whereArgs: [id]);
      if (q['job_id'] != null && status == QuoteStatus.approved) {
        final j = (await t.query('jobs', where: 'id = ?', whereArgs: [q['job_id']])).first;
        if (j['status'] == JobStatus.quotationPending || j['status'] == JobStatus.approvalPending) {
          await t.update('jobs', {'status': JobStatus.inProgress, 'updated_at': now}, where: 'id = ?', whereArgs: [q['job_id']]);
          await t.insert('job_status_history', {'job_id': q['job_id'], 'from_status': j['status'], 'to_status': JobStatus.inProgress,
              'at': now, 'user_id': userId, 'note': 'Quotation ${q['quote_no']} approved'});
        }
      }
      await audit(t, 'quotation.$status', 'quotation', id, {'note': note});
    });
  }

  /// Marks draft/sent quotations past their validity date as expired.
  Future<int> expireOld() => db.rawUpdate(
      "UPDATE quotations SET status = 'expired', updated_at = ? WHERE status IN ('draft','sent') AND valid_until < ?",
      [now, clock.today()]);

  /// Creates a job card from an approved quotation (labour/transport/discount carried over).
  Future<String> convertToJob(String id) async {
    final q = await get(id);
    if (q['status'] != QuoteStatus.approved) throw BusinessException('Only approved quotations can be converted');
    if (q['converted_job_id'] != null) throw BusinessException('Already converted to a job');
    final ls = await lines(id);
    int sum(String k) => ls.where((l) => l.kind == k).fold(0, (s, l) => s + l.total);
    return db.transaction((t) async {
      final jid = await jobs.create(
          JobInput(customerId: q['customer_id'] as String, categoryId: q['category_id'] as String?,
              serviceType: q['service_details'] as String?, requiredWork: ls.map((l) => l.description).join(', '),
              estimatedMinor: q['total_minor'] as int, labourMinor: sum('service') + sum('other'),
              transportMinor: sum('transport'), discountMinor: q['discount_minor'] as int, quotationId: id),
          ex: t);
      await t.update('quotations', {'converted_job_id': jid, 'job_id': jid, 'updated_at': now}, where: 'id = ?', whereArgs: [id]);
      await audit(t, 'quotation.to_job', 'quotation', id, {'job': jid});
      return jid;
    });
  }

  Future<String> convertToInvoice(String id) async {
    final q = await get(id);
    if (q['status'] != QuoteStatus.approved) throw BusinessException('Only approved quotations can be invoiced');
    if (q['converted_invoice_id'] != null) throw BusinessException('Already invoiced');
    return invoices.create(customerId: q['customer_id'] as String, lines: await lines(id), discountMinor: q['discount_minor'] as int,
        taxBp: q['tax_bp'] as int, quotationId: id, jobId: q['converted_job_id'] as String?);
  }

  Future<List<Map<String, Object?>>> list({String? status, String query = ''}) async {
    require(Perm.quotationsView);
    await expireOld();
    final q = '%${query.trim()}%';
    return db.rawQuery(
        'SELECT q.*, c.name AS customer_name FROM quotations q JOIN customers c ON c.id = q.customer_id '
        'WHERE (? IS NULL OR q.status = ?) AND (q.quote_no LIKE ? OR c.name LIKE ?) ORDER BY q.date DESC, q.created_at DESC LIMIT 500',
        [status, status, q, q]);
  }
}
