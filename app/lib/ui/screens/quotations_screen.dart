import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/invoice_service.dart';
import '../../services/quotation_service.dart';
import '../app_state.dart';
import '../common.dart';
import '../doc_actions.dart';
import '../line_editor.dart';
import 'customers_screen.dart';
import 'invoices_screen.dart';
import 'jobs_screen.dart';

class QuotationsScreen extends StatefulWidget {
  const QuotationsScreen({super.key});
  @override
  State<QuotationsScreen> createState() => _QuotationsScreenState();
}

class _QuotationsScreenState extends State<QuotationsScreen> {
  String? status;
  String q = '';
  int token = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Quotations'))),
      floatingActionButton: app.can(Perm.quotationsManage) && !app.readOnly
          ? FloatingActionButton.extended(
              onPressed: () async {
                await openQuotationForm(context);
                setState(() => token++);
              },
              icon: const Icon(Icons.request_quote),
              label: Text(tr('New quotation')))
          : null,
      body: Column(children: [
        SearchBox(hint: tr('Search quotation no or customer'), onChanged: (v) => setState(() => q = v)),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: Text(tr('All')), selected: status == null, onSelected: (_) => setState(() => status = null)),
          for (final st in QuoteStatus.all)
            ChoiceChip(label: Text(label(quoteStatusLabels, st)), selected: status == st, onSelected: (_) => setState(() => status = st)),
        ]),
        Expanded(
          child: AsyncView<List<Map<String, Object?>>>(
            reloadToken: '$status|$q|$token',
            load: () => app.s.quotations.list(status: status, query: q),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No quotations'), icon: Icons.request_quote_outlined)
                : ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (c, i) {
                      final r = rows[i];
                      return ListTile(
                        title: Text('${r['quote_no']} · ${r['customer_name']}'),
                        subtitle: Text('${r['date']} · ${tr('Valid until')} ${r['valid_until']}'),
                        trailing: TrailingInfo([
                          Text(money(r['total_minor'] as int), style: const TextStyle(fontWeight: FontWeight.bold)),
                          StatusChip(label(quoteStatusLabels, r['status']), color: statusColor(r['status'] as String?)),
                        ]),
                        onTap: () async {
                          await openPage(context, QuotationDetail(id: r['id'] as String));
                          setState(() => token++);
                        },
                      );
                    },
                  ),
          ),
        ),
      ]),
    );
  }
}

/// New or edit quotation. Returns the quotation id.
Future<String?> openQuotationForm(BuildContext context, {String? id, Map<String, Object?>? customer}) async {
  final s = svc(context);
  Map<String, Object?>? existing;
  List<LineInput> lines = [];
  var cust = customer;
  if (id != null) {
    existing = await s.quotations.get(id);
    lines = await s.quotations.lines(id);
    cust = {'id': existing['customer_id'], 'name': existing['customer_name']};
  }
  if (!context.mounted) return null;
  cust ??= await pickCustomer(context);
  if (cust == null || !context.mounted) return null;
  final cats = await s.categories.list(activeOnly: true, all: true);
  final biz = await s.settings.all();
  if (!context.mounted) return null;
  final newId = await openPage<String>(
      context,
      _QuotationForm(
        customer: cust,
        existing: existing,
        lines: lines,
        categories: cats,
        defaultTerms: biz['invoice_terms'] ?? '',
        taxPercent: (int.tryParse(biz['default_tax_bp'] ?? '') ?? 0) / 100,
        validDays: int.tryParse(biz['quotation_validity_days'] ?? '') ?? 15,
      ));
  if (newId != null && id == null && context.mounted) await openPage(context, QuotationDetail(id: newId));
  return newId;
}

class _QuotationForm extends StatefulWidget {
  final Map<String, Object?> customer;
  final Map<String, Object?>? existing;
  final List<LineInput> lines;
  final List<Map<String, Object?>> categories;
  final String defaultTerms;
  final double taxPercent;
  final int validDays;
  const _QuotationForm({required this.customer, this.existing, required this.lines, required this.categories, required this.defaultTerms, required this.taxPercent, required this.validDays});
  @override
  State<_QuotationForm> createState() => _QuotationFormState();
}

class _QuotationFormState extends State<_QuotationForm> {
  late final lines = [...widget.lines];
  late final e = widget.existing;
  late final discount = TextEditingController(text: e == null || e!['discount_minor'] == 0 ? '' : Money.toInput(e!['discount_minor'] as int));
  late final tax = TextEditingController(
      text: e != null ? ((e!['tax_bp'] as int) == 0 ? '' : '${(e!['tax_bp'] as int) / 100}') : (widget.taxPercent == 0 ? '' : '${widget.taxPercent}'));
  late final details = TextEditingController(text: e?['service_details'] as String?);
  late final terms = TextEditingController(text: (e?['terms'] as String?) ?? widget.defaultTerms);
  late final valid = TextEditingController(text: '${widget.validDays}');
  late String? categoryId = e?['category_id'] as String?;
  bool saving = false;

  int get taxBp => ((double.tryParse(tax.text) ?? 0) * 100).round();

  @override
  Widget build(BuildContext context) {
    Totals? totals;
    String? err;
    try {
      totals = Totals.of(lines, moneyOf(discount), taxBp);
    } catch (x) {
      err = errorText(x);
    }
    return Scaffold(
      appBar: AppBar(title: Text('${e == null ? tr('New quotation') : e!['quote_no']} · ${widget.customer['name']}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(12), children: [
            SectionCard(children: [
              dropdown<String>(
                  label: tr('Service category'),
                  value: categoryId,
                  items: {for (final k in widget.categories) k['id'] as String: trName(k, en: 'name_en', ur: 'name_ur')},
                  onChanged: (v) => categoryId = v),
              const Gap(),
              textField(details, tr('Work details'), maxLines: 3),
            ]),
            LinesEditor(lines: lines, onChanged: () => setState(() {})),
            SectionCard(children: [
              MoneyField(controller: discount, label: tr('Discount'), onChanged: (_) => setState(() {})),
              const Gap(),
              TextField(controller: tax, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Tax % (leave empty if no tax)')), onChanged: (_) => setState(() {})),
              const Gap(),
              textField(valid, tr('Valid for (days)'), keyboard: TextInputType.number),
              const Gap(),
              textField(terms, tr('Terms'), maxLines: 3),
            ]),
            if (totals != null) TotalsView(totals),
            if (err != null) Text(err, style: const TextStyle(color: Colors.red)),
            const Gap(),
            FilledButton.icon(
              icon: const Icon(Icons.check),
              label: Text(tr('Save quotation')),
              onPressed: saving || lines.isEmpty || totals == null
                  ? null
                  : () async {
                      setState(() => saving = true);
                      final id = await guard(context, () => svc(context).quotations.save(
                          id: e?['id'] as String?, customerId: widget.customer['id'] as String, lines: lines,
                          discountMinor: moneyOf(discount), taxBp: taxBp, serviceDetails: details.text, categoryId: categoryId,
                          validDays: int.tryParse(valid.text) ?? 15, terms: terms.text));
                      if (!context.mounted) return;
                      setState(() => saving = false);
                      if (id != null) Navigator.pop(context, id);
                    },
            ),
          ]),
        ),
      ),
    );
  }
}

class QuotationDetail extends StatefulWidget {
  final String id;
  const QuotationDetail({super.key, required this.id});
  @override
  State<QuotationDetail> createState() => _QuotationDetailState();
}

class _QuotationDetailState extends State<QuotationDetail> {
  int token = 0;
  void refresh() => setState(() => token++);

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return AsyncView<(Map<String, Object?>, List<LineInput>)>(
      reloadToken: token,
      load: () async => (await s.quotations.get(widget.id), await s.quotations.lines(widget.id)),
      builder: (c, data) {
        final (q, lines) = data;
        final st = q['status'] as String;
        final editable = (st == QuoteStatus.draft || st == QuoteStatus.sent) && app.can(Perm.quotationsManage) && !app.readOnly;
        return Scaffold(
          appBar: AppBar(title: Text(q['quote_no'] as String), actions: [
            IconButton(tooltip: tr('Print / PDF / WhatsApp'), icon: const Icon(Icons.print), onPressed: () => _share(q)),
            if (app.can(Perm.quotationsManage) && !app.readOnly)
              IconButton(
                tooltip: tr('Duplicate'),
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  final id = await guard(context, () => s.quotations.duplicate(widget.id), success: tr('Copy made'));
                  if (id != null && context.mounted) await Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => QuotationDetail(id: id)));
                },
              ),
          ]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            SectionCard(
              title: q['customer_name'] as String,
              trailing: StatusChip(label(quoteStatusLabels, st), color: statusColor(st)),
              children: [
                KV(tr('Date'), q['date'] as String),
                KV(tr('Valid until'), q['valid_until'] as String),
                KV(tr('Work details'), q['service_details'] as String?),
                if (q['approval_note'] != null) KV(tr('Customer decision'), '${q['approval_note']} (${q['approved_by_name'] ?? ''})'),
                KV(tr('Terms'), q['terms'] as String?),
              ],
            ),
            SectionCard(title: tr('Items'), children: [
              for (final l in lines)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.description),
                  subtitle: Text('${Qty.format(l.qtyMilli)} × ${money(l.unitPriceMinor)}'),
                  trailing: Text(money(l.total)),
                ),
              const Divider(),
              KV(tr('Subtotal'), money(q['subtotal_minor'] as int)),
              if ((q['discount_minor'] as int) > 0) KV(tr('Discount'), '- ${money(q['discount_minor'] as int)}'),
              if ((q['tax_minor'] as int) > 0) KV(tr('Tax'), money(q['tax_minor'] as int)),
              KV(tr('Total'), money(q['total_minor'] as int), bold: true),
            ]),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (editable)
                OutlinedButton.icon(icon: const Icon(Icons.edit), label: Text(tr('Edit')), onPressed: () async {
                  await openQuotationForm(context, id: widget.id);
                  refresh();
                }),
              if (st == QuoteStatus.draft && app.can(Perm.quotationsManage) && !app.readOnly)
                OutlinedButton.icon(icon: const Icon(Icons.send), label: Text(tr('Mark as sent')), onPressed: () async {
                  await guard(context, () => s.quotations.markSent(widget.id));
                  refresh();
                }),
              if ((st == QuoteStatus.draft || st == QuoteStatus.sent) && app.can(Perm.quotationsApprove) && !app.readOnly) ...[
                FilledButton.icon(icon: const Icon(Icons.thumb_up), label: Text(tr('Customer approved')), onPressed: () => _decide(true)),
                OutlinedButton.icon(icon: const Icon(Icons.thumb_down), label: Text(tr('Customer rejected')), onPressed: () => _decide(false)),
              ],
              if (st == QuoteStatus.approved && q['converted_job_id'] == null && app.can(Perm.jobsCreate) && !app.readOnly)
                FilledButton.icon(icon: const Icon(Icons.build), label: Text(tr('Make job card')), onPressed: () async {
                  final id = await guard(context, () => s.quotations.convertToJob(widget.id));
                  if (id != null && context.mounted) await openPage(context, JobDetail(id: id));
                  refresh();
                }),
              if (q['converted_job_id'] != null)
                OutlinedButton.icon(icon: const Icon(Icons.build), label: Text(tr('Open job')),
                    onPressed: () => openPage(context, JobDetail(id: q['converted_job_id'] as String))),
              if (st == QuoteStatus.approved && q['converted_invoice_id'] == null && app.can(Perm.invoicesCreate) && !app.readOnly)
                FilledButton.icon(icon: const Icon(Icons.receipt_long), label: Text(tr('Make invoice')), onPressed: () async {
                  if (!await confirm(context, tr('Make an invoice for the full quotation amount?'))) return;
                  if (!context.mounted) return;
                  final id = await guard(context, () => s.quotations.convertToInvoice(widget.id));
                  if (id != null && context.mounted) await openPage(context, InvoiceDetail(id: id));
                  refresh();
                }),
              if (q['converted_invoice_id'] != null)
                OutlinedButton.icon(icon: const Icon(Icons.receipt), label: Text(tr('Open invoice')),
                    onPressed: () => openPage(context, InvoiceDetail(id: q['converted_invoice_id'] as String))),
            ]),
          ]),
        );
      },
    );
  }

  Future<void> _decide(bool approved) async {
    final note = await askText(context, approved ? tr('How did the customer approve? (e.g. "on phone", "signed copy")') : tr('Reason for rejection'));
    if (note == null || !mounted) return;
    await guard(context, () => svc(context).quotations.recordDecision(widget.id, approved: approved, note: note), success: tr('Saved'));
    refresh();
  }

  Future<void> _share(Map<String, Object?> q) async {
    final s = svc(context);
    final biz = await s.settings.all();
    final text = await s.messages.build('quotation', L10n.lang, {
      'business': biz['business_name'], 'customer': q['customer_name'] as String, 'quote_no': q['quote_no'] as String,
      'amount': Money.format(q['total_minor'] as int, symbol: false), 'valid_until': q['valid_until'] as String,
    });
    if (!mounted) return;
    await showDocActions(context,
        fileName: 'Quotation_${q['quote_no']}',
        make: (d) => d.quotation(widget.id),
        whatsappPhone: (q['customer_whatsapp'] ?? q['customer_phone']) as String?,
        whatsappText: () async => text,
        templateKey: 'quotation',
        customerId: q['customer_id'] as String);
  }
}
