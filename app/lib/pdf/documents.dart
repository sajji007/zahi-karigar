import 'dart:io';

import '../core/money.dart';
import '../l10n/strings.dart';
import '../services/report_service.dart';
import '../services/services.dart';
import 'pdf_docs.dart';

/// Turns database records into printable [DocModel]s, in the app language.
class Documents {
  final Services s;
  Documents(this.s);

  bool get rtl => L10n.isUrdu;
  String m(int? v) => v == null ? '' : Money.format(v);

  Future<BusinessHeader> header() async {
    final g = await s.settings.all();
    final logoPath = g['logo_path'];
    final logo = (logoPath != null && logoPath.isNotEmpty && File(logoPath).existsSync()) ? File(logoPath).readAsBytesSync() : null;
    return BusinessHeader(
        name: g['business_name'] ?? 'Zahi Karigar', phone: g['mobile'], address: g['address'], city: g['city'],
        tagline: g['tagline'], logo: logo);
  }

  Future<String?> _footer() async {
    final g = await s.settings.all();
    final f = g['invoice_footer'];
    return (f == null || f.isEmpty) ? tr('Thank you for your business') : f;
  }

  Future<DocModel> invoice(String id) async {
    final i = await s.invoices.get(id);
    final items = await s.invoices.items(id);
    final credit = i['doc_type'] == 'credit_note';
    final balance = (i['total_minor'] as int) - (i['paid_minor'] as int) - (i['credited_minor'] as int);
    final terms = await s.settings.get('invoice_terms');
    return DocModel(
      title: credit ? tr('Credit Note') : tr('Invoice'),
      number: i['invoice_no'] as String,
      rtl: rtl,
      meta: [
        MapEntry(tr('Customer'), '${i['customer_name']} (${i['customer_code']})'),
        if (i['customer_phone'] != null) MapEntry(tr('Phone'), i['customer_phone'] as String),
        MapEntry(tr('Date'), i['date'] as String),
        if (i['due_date'] != null) MapEntry(tr('Due date'), i['due_date'] as String),
        if (i['job_no'] != null) MapEntry(tr('Job'), i['job_no'] as String),
        if (i['status'] == 'void') MapEntry(tr('Status'), tr('Cancelled')),
      ],
      columns: ['#', tr('Description'), tr('Qty'), tr('Rate'), tr('Amount')],
      numericColumns: const [2, 3, 4],
      rows: [
        for (var n = 0; n < items.length; n++)
          ['${n + 1}', items[n]['description'] as String, Qty.format(items[n]['qty_milli'] as int),
            Money.format(items[n]['unit_price_minor'] as int, symbol: false), Money.format(items[n]['total_minor'] as int, symbol: false)],
      ],
      totals: [
        MapEntry(tr('Subtotal'), m(i['subtotal_minor'] as int)),
        if ((i['discount_minor'] as int) > 0) MapEntry(tr('Discount'), '- ${m(i['discount_minor'] as int)}'),
        if ((i['tax_minor'] as int) > 0) MapEntry('${tr('Tax')} ${(i['tax_bp'] as int) / 100}%', m(i['tax_minor'] as int)),
        MapEntry(tr('Total'), m(i['total_minor'] as int)),
        if (!credit) ...[
          MapEntry(tr('Paid'), m(i['paid_minor'] as int)),
          if ((i['credited_minor'] as int) > 0) MapEntry(tr('Returned'), m(i['credited_minor'] as int)),
          MapEntry(tr('Balance due'), m(balance)),
        ],
      ],
      notes: [
        if (i['notes'] != null && (i['notes'] as String).isNotEmpty) i['notes'] as String,
        if (!credit && terms != null && terms.isNotEmpty) terms,
      ],
      footer: await _footer(),
    );
  }

  Future<DocModel> receipt(String paymentId) async {
    final p = (await s.ctx.db.rawQuery('''SELECT p.*, c.name AS customer_name, c.code AS customer_code, i.invoice_no,
        sp.name AS supplier_name FROM payments p LEFT JOIN customers c ON c.id = p.party_id AND p.party_type = 'customer'
        LEFT JOIN suppliers sp ON sp.id = p.party_id AND p.party_type = 'supplier'
        LEFT JOIN invoices i ON i.id = p.invoice_id WHERE p.id = ?''', [paymentId])).first;
    final isIn = p['direction'] == 'in';
    final party = (p['customer_name'] ?? p['supplier_name'] ?? '') as String;
    final balance = p['party_type'] == 'customer'
        ? await s.ledger.customerBalance(p['party_id'] as String)
        : await s.ledger.supplierBalance(p['party_id'] as String);
    return DocModel(
      title: isIn ? tr('Payment Receipt') : tr('Payment Voucher'),
      number: p['receipt_no'] as String,
      rtl: rtl,
      meta: [
        MapEntry(isIn ? tr('Received from') : tr('Paid to'), party),
        MapEntry(tr('Date'), p['date'] as String),
        MapEntry(tr('Method'), label(payMethodLabels, p['method'])),
        if (p['reference'] != null) MapEntry(tr('Reference'), p['reference'] as String),
        if (p['invoice_no'] != null) MapEntry(tr('Invoice'), p['invoice_no'] as String),
        if (p['voided'] == 1) MapEntry(tr('Status'), tr('Cancelled')),
      ],
      totals: [MapEntry(tr('Amount'), m(p['amount_minor'] as int)), MapEntry(tr('Balance now'), m(balance))],
      notes: [if (p['note'] != null) p['note'] as String],
      footer: await _footer(),
    );
  }

  Future<DocModel> quotation(String id) async {
    final q = await s.quotations.get(id);
    final lines = await s.quotations.lines(id);
    return DocModel(
      title: tr('Quotation'),
      number: q['quote_no'] as String,
      rtl: rtl,
      meta: [
        MapEntry(tr('Customer'), q['customer_name'] as String),
        if (q['customer_phone'] != null) MapEntry(tr('Phone'), q['customer_phone'] as String),
        MapEntry(tr('Date'), q['date'] as String),
        MapEntry(tr('Valid until'), q['valid_until'] as String),
        if (q['service_details'] != null) MapEntry(tr('Work'), q['service_details'] as String),
      ],
      columns: ['#', tr('Description'), tr('Qty'), tr('Rate'), tr('Amount')],
      numericColumns: const [2, 3, 4],
      rows: [
        for (var n = 0; n < lines.length; n++)
          ['${n + 1}', lines[n].description, Qty.format(lines[n].qtyMilli), Money.format(lines[n].unitPriceMinor, symbol: false),
            Money.format(lines[n].total, symbol: false)],
      ],
      totals: [
        MapEntry(tr('Subtotal'), m(q['subtotal_minor'] as int)),
        if ((q['discount_minor'] as int) > 0) MapEntry(tr('Discount'), '- ${m(q['discount_minor'] as int)}'),
        if ((q['tax_minor'] as int) > 0) MapEntry(tr('Tax'), m(q['tax_minor'] as int)),
        MapEntry(tr('Total'), m(q['total_minor'] as int)),
      ],
      notes: [if (q['terms'] != null && (q['terms'] as String).isNotEmpty) q['terms'] as String],
      footer: await _footer(),
    );
  }

  Future<DocModel> jobCard(String id) async {
    final j = await s.jobs.get(id);
    final parts = (await s.jobs.parts(id)).where((p) => p['status'] == 'issued').toList();
    final t = await s.jobs.totals(id);
    String? v(String k) => j[k] as String?;
    return DocModel(
      title: tr('Job Card'),
      number: v('job_no'),
      rtl: rtl,
      meta: [
        MapEntry(tr('Customer'), '${v('customer_name')} ${v('customer_phone') ?? ''}'),
        MapEntry(tr('Job type'), label(jobTypeLabels, j['job_type'])),
        MapEntry(tr('Status'), label(jobStatusLabels, j['status'])),
        MapEntry(tr('Booked on'), v('booking_date') ?? ''),
        if (v('scheduled_at') != null) MapEntry(tr('Visit time'), v('scheduled_at')!.replaceFirst('T', ' ')),
        if (v('address_text') != null || v('location_text') != null) MapEntry(tr('Address'), v('address_text') ?? v('location_text')!),
        if (v('category_name') != null) MapEntry(tr('Category'), L10n.isUrdu ? (v('category_name_ur') ?? v('category_name')!) : v('category_name')!),
        MapEntry(tr('Equipment'), [v('equipment_name'), v('brand'), v('model'), v('serial_no')].whereType<String>().join(' / ')),
        MapEntry(tr('Fault reported'), v('reported_fault') ?? ''),
        if (v('inspection_notes') != null) MapEntry(tr('Inspection'), v('inspection_notes')!),
        if (v('required_work') != null) MapEntry(tr('Work required'), v('required_work')!),
        if (v('customer_instructions') != null) MapEntry(tr('Instructions'), v('customer_instructions')!),
        MapEntry(tr('Technician'), v('technician_name') ?? tr('Not assigned')),
        if ((j['warranty_days'] as int) > 0) MapEntry(tr('Warranty'), '${j['warranty_days']} ${tr('days')}'),
      ],
      columns: [tr('Part'), tr('Qty'), tr('Rate'), tr('Amount')],
      numericColumns: const [1, 2, 3],
      rows: [
        for (final p in parts)
          [p['description'] as String, Qty.format(p['qty_milli'] as int), Money.format(p['unit_price_minor'] as int, symbol: false),
            Money.format(Qty.lineTotal(p['qty_milli'] as int, p['unit_price_minor'] as int), symbol: false)],
      ],
      totals: [
        MapEntry(tr('Labour'), m(t.labour)),
        MapEntry(tr('Parts'), m(t.parts)),
        if (t.transport > 0) MapEntry(tr('Transport'), m(t.transport)),
        if (t.discount > 0) MapEntry(tr('Discount'), '- ${m(t.discount)}'),
        MapEntry(tr('Total'), m(t.total)),
        if (t.advance > 0) MapEntry(tr('Advance received'), m(t.advance)),
      ],
      notes: ['${tr('Customer signature')}: ____________________      ${tr('Technician signature')}: ____________________'],
      footer: await _footer(),
    );
  }

  Future<DocModel> statement(String partyType, String id, {String? from, String? to}) async {
    final isCustomer = partyType == 'customer';
    final p = isCustomer ? await s.customers.get(id) : await s.suppliers.get(id);
    final rows = isCustomer ? await s.customers.statement(id, from: from, to: to) : await s.suppliers.statement(id, from: from, to: to);
    final last = rows.isEmpty ? 0 : rows.last['balance_minor'] as int;
    final bal = isCustomer ? last : -last;
    return DocModel(
      title: tr('Account Statement'),
      rtl: rtl,
      meta: [
        MapEntry(isCustomer ? tr('Customer') : tr('Supplier'), '${p?['name']} (${p?['code']})'),
        if (p?['phone'] != null) MapEntry(tr('Phone'), p!['phone'] as String),
        MapEntry(tr('Period'), '${from ?? tr('Start')} - ${to ?? tr('Today')}'),
      ],
      columns: [tr('Date'), tr('Details'), tr('Debit'), tr('Credit'), tr('Balance')],
      numericColumns: const [2, 3, 4],
      rows: [
        for (final r in rows)
          [r['date'] as String, tr((r['memo'] ?? r['entry_no'] ?? '') as String), Money.format(r['debit_minor'] as int, symbol: false),
            Money.format(r['credit_minor'] as int, symbol: false), Money.format(isCustomer ? r['balance_minor'] as int : -(r['balance_minor'] as int), symbol: false)],
      ],
      totals: [MapEntry(isCustomer ? tr('Customer owes') : tr('We owe supplier'), m(bal))],
      footer: await _footer(),
    );
  }

  Future<DocModel> warrantyCertificate(String warrantyId) async {
    final w = (await s.ctx.db.rawQuery('''SELECT w.*, c.name AS customer_name, c.phone AS customer_phone, j.job_no, i.invoice_no
        FROM warranties w JOIN customers c ON c.id = w.customer_id LEFT JOIN jobs j ON j.id = w.job_id
        LEFT JOIN invoices i ON i.id = w.invoice_id WHERE w.id = ?''', [warrantyId])).first;
    return DocModel(
      title: tr('Warranty Certificate'),
      number: w['certificate_no'] as String?,
      rtl: rtl,
      meta: [
        MapEntry(tr('Customer'), '${w['customer_name']} ${w['customer_phone'] ?? ''}'),
        MapEntry(tr('Covers'), w['description'] as String),
        MapEntry(tr('Type'), w['kind'] == 'part' ? tr('Part warranty') : tr('Service warranty')),
        MapEntry(tr('Valid from'), w['start_date'] as String),
        MapEntry(tr('Valid until'), w['end_date'] as String),
        if (w['invoice_no'] != null) MapEntry(tr('Invoice'), w['invoice_no'] as String),
        if (w['job_no'] != null) MapEntry(tr('Job'), w['job_no'] as String),
      ],
      notes: [tr('Warranty does not cover physical damage, misuse, water damage or repairs by others. Keep this certificate safe.')],
      footer: await _footer(),
    );
  }

  DocModel report(Report r) => DocModel(
        title: tr(r.title),
        rtl: rtl,
        meta: [MapEntry(tr('Period'), '${r.from} - ${r.to}')],
        columns: [for (final c in r.columns) tr(c.title)],
        numericColumns: [for (var i = 0; i < r.columns.length; i++) if (r.columns[i].type != ColType.text) i],
        rows: [for (final row in r.rows) [for (var i = 0; i < r.columns.length; i++) tr(Report.cell(row[i], r.columns[i].type))]],
        totals: [
          if (r.totals != null && r.totals!.isNotEmpty)
            for (var i = 1; i < r.columns.length; i++)
              if (r.totals![i] != null) MapEntry('${tr('Total')} ${tr(r.columns[i].title)}', Report.cell(r.totals![i], r.columns[i].type)),
          for (final e in r.summary) MapEntry(tr(e.key), m(e.value)),
        ],
        notes: [for (final n in r.notes) tr(n)],
      );
}
