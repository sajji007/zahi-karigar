import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/ids.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/invoice_service.dart';
import '../../services/payment_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';
import '../doc_actions.dart';
import '../line_editor.dart';
import 'customers_screen.dart';
import 'jobs_screen.dart';

const invoiceFilters = {'unpaid': 'Unpaid', 'paid': 'Paid', 'void': 'Void', 'all': 'All'};

class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});
  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  String filter = 'unpaid';
  String q = '';
  int token = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: ZkAppBar(
          title: Text(tr('Invoices & payments')),
          bottom: TabBar(tabs: [Tab(text: tr('Invoices')), Tab(text: tr('Payments')), Tab(text: tr('Credit notes'))]),
        ),
        floatingActionButton: !app.readOnly
            ? PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'inv') {
                    final id = await openInvoiceForm(context);
                    if (id != null && context.mounted) await openPage(context, InvoiceDetail(id: id));
                  } else {
                    await receivePaymentDialog(context);
                  }
                  if (mounted) setState(() => token++);
                },
                itemBuilder: (_) => [
                  if (app.can(Perm.invoicesCreate)) PopupMenuItem(value: 'inv', child: Text(tr('New invoice (counter sale)'))),
                  if (app.can(Perm.paymentsReceive)) PopupMenuItem(value: 'pay', child: Text(tr('Payment received'))),
                ],
                child: FloatingActionButton.extended(onPressed: null, icon: const Icon(Icons.add), label: Text(tr('New'))),
              )
            : null,
        body: TabBarView(children: [
          Column(children: [
            SearchBox(hint: tr('Search invoice no, customer or phone'), onChanged: (v) => setState(() => q = v)),
            FilterRow<String>(
              options: {for (final f in invoiceFilters.entries) f.key: tr(f.value)},
              selected: filter,
              onPick: (f) => setState(() => filter = f),
            ),
            Expanded(
              child: AsyncView<List<Map<String, Object?>>>(
                reloadToken: '$filter|$q|$token',
                load: () => app.s.invoices.list(query: q, status: filter == 'all' ? null : filter),
                builder: (c, rows) => _invoiceList(rows),
              ),
            ),
          ]),
          AsyncView<List<Map<String, Object?>>>(
            reloadToken: token,
            load: () => app.s.payments.list(limit: 300),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No payments yet'), icon: Icons.payments_rounded)
                : ListView(padding: kListPad, children: [
                    for (final p in rows)
                      RowCard(
                        leading: SoftIcon(p['direction'] == 'in' ? Icons.south_west_rounded : Icons.north_east_rounded,
                            color: p['direction'] == 'in' ? ZkColors.green2 : ZkColors.red),
                        title: Text('${p['receipt_no']} · ${p['party_name'] ?? ''}${p['voided'] == 1 ? ' (${tr('void')})' : ''}'),
                        subtitle: Text('${niceDate(p['date'])} · ${label(payMethodLabels, p['method'])}${p['invoice_no'] == null ? '' : ' · ${p['invoice_no']}'}'),
                        trailing: Text(money(p['amount_minor'] as int), style: const TextStyle(fontWeight: FontWeight.bold)),
                        onTap: () async {
                          await paymentActions(context, p);
                          if (mounted) setState(() => token++);
                        },
                      ),
                  ]),
          ),
          AsyncView<List<Map<String, Object?>>>(
            reloadToken: token,
            load: () => app.s.invoices.list(docType: 'credit_note'),
            builder: (c, rows) => _invoiceList(rows),
          ),
        ]),
      ),
    );
  }

  Widget _invoiceList(List<Map<String, Object?>> rows) => rows.isEmpty
      ? EmptyState(tr('Nothing here'), icon: Icons.receipt_long_rounded)
      : CardList(count: rows.length, builder: (c, i) {
            final r = rows[i];
            final bal = r['balance_minor'] as int;
            final total = r['total_minor'] as int;
            final status = r['status'] as String?;
            final owed = bal > 0 && r['doc_type'] == 'invoice' && status != 'void';
            return RowCard(
              leading: SoftIcon(Icons.receipt_long_rounded, color: statusColor(status)),
              title: Text('${r['customer_name']}', maxLines: 1),
              subtitle: Text('${r['invoice_no']} · ${niceDate(r['date'])}${r['due_date'] == null ? '' : '\n${tr('Due')} ${niceDate(r['due_date'])}'}'),
              trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(money(total), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const Gap(4),
                Pill(label(invoiceStatusLabels, status), statusColor(status)),
              ]),
              footer: !owed || total <= 0
                  ? null
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                            value: ((total - bal) / total).clamp(0, 1).toDouble(), minHeight: 6,
                            color: ZkColors.green, backgroundColor: ZkColors.of(context).fieldLine),
                      ),
                      const Gap(6),
                      Text('${tr('Balance')} ${money(bal)}', style: const TextStyle(color: ZkColors.red, fontSize: 13.5, fontWeight: FontWeight.w800)),
                    ]),
              onTap: () async {
                await openPage(context, InvoiceDetail(id: r['id'] as String));
                if (mounted) setState(() => token++);
              },
            );
          },
        );
}

/// Opens the invoice form. With [jobId] the lines come from the job.
Future<String?> openInvoiceForm(BuildContext context, {String? jobId, Map<String, Object?>? customer}) async {
  final s = svc(context);
  final biz = await s.settings.all();
  var cust = customer;
  List<LineInput> lines = [];
  var discount = 0;
  if (jobId != null) {
    final j = await s.jobs.get(jobId);
    cust = {'id': j['customer_id'], 'name': j['customer_name']};
    lines = await s.invoices.linesFromJob(jobId);
    discount = j['discount_minor'] as int;
  }
  if (!context.mounted) return null;
  cust ??= await pickCustomer(context);
  if (cust == null || !context.mounted) return null;
  final taxDefault = (int.tryParse(biz['default_tax_bp'] ?? '') ?? 0) / 100;
  return openPage<String>(context, _InvoiceForm(customer: cust, lines: lines, discount: discount, jobId: jobId,
      taxPercent: taxDefault, dueDays: int.tryParse(biz['invoice_due_days'] ?? '') ?? 0));
}

class _InvoiceForm extends StatefulWidget {
  final Map<String, Object?> customer;
  final List<LineInput> lines;
  final int discount;
  final String? jobId;
  final double taxPercent;
  final int dueDays;
  const _InvoiceForm({required this.customer, required this.lines, required this.discount, this.jobId, required this.taxPercent, required this.dueDays});
  @override
  State<_InvoiceForm> createState() => _InvoiceFormState();
}

class _InvoiceFormState extends State<_InvoiceForm> {
  late final lines = [...widget.lines];
  late final discount = TextEditingController(text: widget.discount == 0 ? '' : Money.toInput(widget.discount));
  late final tax = TextEditingController(text: widget.taxPercent == 0 ? '' : '${widget.taxPercent}');
  final notes = TextEditingController();
  bool saving = false;

  int get taxBp => ((double.tryParse(tax.text) ?? 0) * 100).round();

  @override
  Widget build(BuildContext context) {
    Totals? totals;
    String? err;
    try {
      totals = Totals.of(lines, moneyOf(discount), taxBp);
    } catch (e) {
      err = errorText(e);
    }
    return Scaffold(
      appBar: ZkAppBar(title: Text('${tr('Invoice')} · ${widget.customer['name']}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: PageList(children: [
            if (widget.jobId != null) Text(tr('Lines are taken from the job. Parts already used on the job are not taken from stock again.')),
            LinesEditor(lines: lines, onChanged: () => setState(() {})),
            SectionCard(children: [
              MoneyField(controller: discount, label: tr('Discount'), onChanged: (_) => setState(() {})),
              const Gap(),
              TextField(controller: tax, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Tax % (leave empty if no tax)')), onChanged: (_) => setState(() {})),
              const Gap(),
              textField(notes, tr('Notes on invoice'), maxLines: 2),
            ]),
            if (totals != null) TotalsView(totals),
            if (err != null) Text(err, style: const TextStyle(color: Colors.red)),
            const Gap(),
            FilledButton.icon(
              icon: const Icon(Icons.check),
              label: Text(tr('Save invoice')),
              onPressed: saving || lines.isEmpty || totals == null
                  ? null
                  : () async {
                      setState(() => saving = true);
                      final s = svc(context);
                      final id = await guard(context, () => s.invoices.create(
                          customerId: widget.customer['id'] as String, lines: lines, discountMinor: moneyOf(discount), taxBp: taxBp,
                          jobId: widget.jobId, notes: notes.text,
                          dueDate: widget.dueDays > 0 ? InvoiceService.dueIn(s.ctx.clock, widget.dueDays) : null));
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

class InvoiceDetail extends StatefulWidget {
  final String id;
  const InvoiceDetail({super.key, required this.id});
  @override
  State<InvoiceDetail> createState() => _InvoiceDetailState();
}

class _InvoiceDetailState extends State<InvoiceDetail> {
  int token = 0;
  void refresh() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return AsyncView<(Map<String, Object?>, List<Map<String, Object?>>, List<Map<String, Object?>>)>(
      reloadToken: token,
      load: () async {
        final inv = await s.invoices.get(widget.id);
        final items = await s.invoices.items(widget.id);
        final pays = (await s.payments.list(partyType: 'customer', partyId: inv['customer_id'] as String))
            .where((p) => p['invoice_id'] == widget.id)
            .toList();
        return (inv, items, pays);
      },
      builder: (c, data) {
        final (inv, items, pays) = data;
        final isCredit = inv['doc_type'] == 'credit_note';
        final balance = (inv['total_minor'] as int) - (inv['paid_minor'] as int) - (inv['credited_minor'] as int);
        final status = inv['status'] as String;
        final open = !isCredit && (status == 'issued' || status == 'partially_paid');
        return Scaffold(
          appBar: ZkAppBar(title: Text('${inv['invoice_no']}'), actions: [
            IconButton(
              tooltip: tr('Print / PDF / WhatsApp'),
              icon: const Icon(Icons.print),
              onPressed: () => _share(inv, balance),
            ),
            PopupMenuButton<String>(
              onSelected: (v) => _menu(v, inv, items),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'customer', child: Text(tr('Open customer'))),
                if (inv['job_id'] != null) PopupMenuItem(value: 'job', child: Text(tr('Open job'))),
                if (!isCredit && status != 'void' && app.can(Perm.paymentsRefund)) PopupMenuItem(value: 'credit', child: Text(tr('Credit note / return'))),
                if (!isCredit && status != 'void' && app.can(Perm.paymentsRefund)) PopupMenuItem(value: 'refund', child: Text(tr('Refund money to customer'))),
                if (!isCredit && status != 'void' && app.can(Perm.invoicesVoid)) PopupMenuItem(value: 'void', child: Text(tr('Void invoice'))),
              ],
            ),
          ]),
          body: PageList(children: [
            SectionCard(
              title: '${inv['customer_name']}',
              trailing: StatusChip(label(invoiceStatusLabels, status), color: statusColor(status)),
              children: [
                KV(isCredit ? tr('Credit note') : tr('Invoice'), inv['invoice_no'] as String),
                KV(tr('Date'), niceDate(inv['date'])),
                kvIf(tr('Due date'), niceDate(inv['due_date'])),
                kvIf(tr('Job'), inv['job_no'] as String?),
                kvIf(tr('Notes'), inv['notes'] as String?),
                if (inv['void_reason'] != null) KV(tr('Void reason'), inv['void_reason'] as String),
              ],
            ),
            SectionCard(title: tr('Items'), children: [
              for (final it in items)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(it['description'] as String),
                  subtitle: Text('${Qty.format(it['qty_milli'] as int)} × ${money(it['unit_price_minor'] as int)}'),
                  trailing: Text(money(it['total_minor'] as int)),
                ),
              const Divider(),
              KV(tr('Subtotal'), money(inv['subtotal_minor'] as int)),
              if ((inv['discount_minor'] as int) > 0) KV(tr('Discount'), '- ${money(inv['discount_minor'] as int)}'),
              if ((inv['tax_minor'] as int) > 0) KV('${tr('Tax')} ${(inv['tax_bp'] as int) / 100}%', money(inv['tax_minor'] as int)),
              KV(tr('Total'), money(inv['total_minor'] as int), bold: true),
              if (!isCredit) ...[
                KV(tr('Paid'), money(inv['paid_minor'] as int)),
                if ((inv['credited_minor'] as int) > 0) KV(tr('Credited'), money(inv['credited_minor'] as int)),
                KV(tr('Balance'), money(balance), bold: true),
              ],
            ]),
            if (open && app.can(Perm.paymentsReceive) && !app.readOnly)
              GradButton(
                tr('Receive payment'),
                icon: Icons.payments_rounded,
                onPressed: () async {
                  await receivePaymentDialog(context,
                      customer: {'id': inv['customer_id'], 'name': inv['customer_name']}, invoiceId: widget.id, suggested: balance);
                  refresh();
                },
              ),
            if (!isCredit)
              SectionCard(title: tr('Payments'), children: [
                if (pays.isEmpty) Text(tr('No payments yet')),
                for (final p in pays)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${p['receipt_no']} · ${label(payMethodLabels, p['method'])}${p['voided'] == 1 ? ' (${tr('void')})' : ''}'),
                    subtitle: Text(niceDate(p['date'])),
                    trailing: Text(money(p['amount_minor'] as int)),
                    onTap: () async {
                      await paymentActions(context, p);
                      refresh();
                    },
                  ),
              ]),
          ]),
        );
      },
    );
  }

  Future<void> _share(Map<String, Object?> inv, int balance) async {
    final s = svc(context);
    final biz = await s.settings.all();
    final text = await s.messages.build('invoice', L10n.lang, {
      'business': biz['business_name'], 'customer': inv['customer_name'] as String, 'invoice_no': inv['invoice_no'] as String,
      'date': inv['date'] as String, 'amount': Money.format(inv['total_minor'] as int, symbol: false),
      'paid': Money.format(inv['paid_minor'] as int, symbol: false), 'balance': Money.format(balance, symbol: false),
    });
    if (!mounted) return;
    await showDocActions(context,
        fileName: 'Invoice_${inv['invoice_no']}',
        make: (d) => d.invoice(widget.id),
        whatsappPhone: (inv['customer_whatsapp'] ?? inv['customer_phone']) as String?,
        whatsappText: () async => text,
        templateKey: 'invoice',
        customerId: inv['customer_id'] as String);
  }

  Future<void> _menu(String v, Map<String, Object?> inv, List<Map<String, Object?>> items) async {
    final s = svc(context);
    switch (v) {
      case 'customer':
        await openPage(context, CustomerDetail(id: inv['customer_id'] as String));
      case 'job':
        await openPage(context, JobDetail(id: inv['job_id'] as String));
      case 'void':
        final reason = await askText(context, tr('Why are you voiding this invoice?'));
        if (reason != null && mounted && await confirm(context, tr('Void this invoice? Its income and stock will be reversed.'), danger: true) && mounted) {
          await guard(context, () => s.invoices.voidInvoice(widget.id, reason), success: tr('Invoice voided'));
        }
      case 'refund':
        await refundDialog(context, customerId: inv['customer_id'] as String);
      case 'credit':
        await _creditNote(items);
    }
    refresh();
  }

  Future<void> _creditNote(List<Map<String, Object?>> items) async {
    final s = svc(context);
    final ctrls = {for (final it in items) it['id'] as String: TextEditingController(text: '0')};
    final reason = TextEditingController();
    final ok = await openPage<bool>(
      context,
      FormPage(
        title: tr('Credit note / return'),
        onSave: () async {
          final lines = <String, int>{};
          for (final e in ctrls.entries) {
            final q = Qty.parse(e.value.text.isEmpty ? '0' : e.value.text);
            if (q > 0) lines[e.key] = q;
          }
          return await guard(context, () => s.invoices.creditNote(widget.id, lines: lines, reason: reason.text), success: tr('Credit note saved')) != null;
        },
        fields: (c) => [
          Text(tr('Enter the quantity to credit for each line. Returned stock items go back into stock.')),
          for (final it in items)
            TextFormField(
              controller: ctrls[it['id']],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: '${it['description']} (${tr('max')} ${Qty.format(it['qty_milli'] as int)})'),
            ),
          textField(reason, tr('Reason'), required: true),
        ],
      ),
    );
    if (ok == true && mounted) toast(context, tr('If the customer already paid, use "Refund money to customer" to give money back.'));
  }
}

/// Payment received from a customer: against an invoice, as a job advance, or on account.
Future<void> receivePaymentDialog(BuildContext context,
    {Map<String, Object?>? customer, String? invoiceId, String? jobId, int? suggested}) async {
  final s = svc(context);
  final cust = customer ?? await pickCustomer(context);
  if (cust == null || !context.mounted) return;
  var targetInvoice = invoiceId;
  List<Map<String, Object?>> unpaid = [];
  if (invoiceId == null && jobId == null) {
    unpaid = await s.invoices.list(status: 'unpaid', customerId: cust['id'] as String);
  }
  final accounts = await s.payments.moneyAccounts();
  if (!context.mounted) return;
  final amount = TextEditingController(text: suggested == null || suggested <= 0 ? '' : Money.toInput(suggested));
  final ref = TextEditingController();
  final note = TextEditingController();
  var method = PayMethod.cash;
  String? accountId;
  String date = s.ctx.clock.today();
  final key = GlobalKey<FormState>();
  final idem = newId(); // one key per dialog: pressing Save twice records once
  final canBackdate = s.ctx.session!.can(Perm.backdatedEntry);

  Future<String?> save({bool confirmDuplicate = false}) async {
    try {
      return await s.payments.receiveFromCustomer(
          customerId: cust['id'] as String, amountMinor: Money.parse(amount.text), method: method, accountId: accountId,
          date: date, invoiceId: targetInvoice, jobId: jobId, reference: ref.text, note: note.text, idempotencyKey: idem,
          confirmDuplicate: confirmDuplicate);
    } on PossibleDuplicatePayment catch (e) {
      if (!context.mounted) return null;
      final go = await confirm(context,
          '${tr('A payment of the same amount was already recorded for this customer today')}: ${e.existing['receipt_no']}.\n\n${tr('Record this payment as well?')}');
      if (go) return save(confirmDuplicate: true);
      return null;
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
      return null;
    }
  }

  final id = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: Text('${tr('Payment received')} · ${cust['name']}'),
        content: SizedBox(
          width: 460,
          child: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (unpaid.isNotEmpty)
                  dropdown<String?>(
                    label: tr('Against invoice'),
                    value: targetInvoice,
                    items: {null: tr('No invoice (advance / on account)'),
                      for (final i in unpaid) i['id'] as String: '${i['invoice_no']} · ${tr('Balance')} ${money(i['balance_minor'] as int)}'},
                    onChanged: (v) => setS(() {
                      targetInvoice = v;
                      final i = unpaid.where((x) => x['id'] == v);
                      if (i.isNotEmpty) amount.text = Money.toInput(i.first['balance_minor'] as int);
                    }),
                  ),
                MoneyField(controller: amount, label: tr('Amount received'), required: true, allowZero: false),
                const Gap(),
                dropdown<String>(
                  label: tr('Payment method'),
                  value: method,
                  items: {for (final m in PayMethod.all.where((m) => m != PayMethod.credit)) m: label(payMethodLabels, m)},
                  onChanged: (v) => setS(() {
                    method = v!;
                    accountId = null;
                  }),
                ),
                if (accounts.length > 1) ...[
                  const Gap(),
                  dropdown<String?>(
                    label: tr('Received into'),
                    value: accountId,
                    items: {null: tr('Default for this method'), for (final a in accounts) a['id'] as String: a['name'] as String},
                    onChanged: (v) => setS(() => accountId = v),
                  ),
                ],
                if (method != PayMethod.cash) textField(ref, tr('Transaction ID / reference')),
                textField(note, tr('Note')),
                if (canBackdate)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Date')),
                    trailing: Text(date),
                    onTap: () async {
                      final d = await pickDateKey(c, initial: date);
                      if (d != null) setS(() => date = d);
                    },
                  ),
              ]),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () async {
              if (!key.currentState!.validate()) return;
              final id = await save();
              if (id != null && c.mounted) Navigator.pop(c, id);
            },
            child: Text(tr('Save')),
          ),
        ],
      ),
    ),
  );
  if (id == null || !context.mounted) return;
  toast(context, tr('Payment saved'));
  final p = (await s.payments.list(partyType: 'customer', partyId: cust['id'] as String)).firstWhere((x) => x['id'] == id);
  if (context.mounted) await paymentActions(context, p, justSaved: true);
}

/// Receipt print/share and void for one payment.
Future<void> paymentActions(BuildContext context, Map<String, Object?> p, {bool justSaved = false}) async {
  final s = svc(context);
  final isCustomer = p['party_type'] == 'customer';
  Map<String, Object?>? cust;
  if (isCustomer) cust = await s.customers.get(p['party_id'] as String);
  if (!context.mounted) return;
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text('${p['receipt_no']} · ${money(p['amount_minor'] as int)}'), subtitle: Text('${niceDate(p['date'])} · ${label(payMethodLabels, p['method'])}')),
        if (p['direction'] == 'in' && p['voided'] != 1)
          ListTile(leading: const Icon(Icons.receipt), title: Text(tr('Receipt: print / PDF / WhatsApp')), onTap: () => Navigator.pop(c, 'receipt')),
        if (p['voided'] != 1 && s.ctx.session!.can(Perm.paymentsVoid) && !justSaved)
          ListTile(leading: const Icon(Icons.block), title: Text(tr('Void this payment')), onTap: () => Navigator.pop(c, 'void')),
        ListTile(leading: const Icon(Icons.close), title: Text(tr('Close')), onTap: () => Navigator.pop(c)),
      ]),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'receipt') {
    String? text;
    if (cust != null) {
      final biz = await s.settings.all();
      final bal = await s.customers.balance(cust['id'] as String);
      text = await s.messages.build('payment_received', L10n.lang, {
        'business': biz['business_name'], 'customer': cust['name'] as String, 'receipt_no': p['receipt_no'] as String,
        'amount': Money.format(p['amount_minor'] as int, symbol: false), 'balance': Money.format(bal < 0 ? 0 : bal, symbol: false),
      });
    }
    if (!context.mounted) return;
    await showDocActions(context,
        fileName: 'Receipt_${p['receipt_no']}',
        make: (d) => d.receipt(p['id'] as String),
        whatsappPhone: cust == null ? null : (cust['whatsapp'] ?? cust['phone']) as String?,
        whatsappText: text == null ? null : () async => text!,
        templateKey: 'payment_received',
        customerId: cust?['id'] as String?);
  } else if (choice == 'void') {
    final reason = await askText(context, tr('Why are you voiding this payment?'));
    if (reason != null && context.mounted) {
      await guard(context, () => s.payments.voidPayment(p['id'] as String, reason), success: tr('Payment voided'));
    }
  }
}

Future<void> refundDialog(BuildContext context, {required String customerId}) async {
  final s = svc(context);
  final bal = await s.customers.balance(customerId);
  if (!context.mounted) return;
  if (bal >= 0) {
    toast(context, tr('This customer has no credit to refund. Make a credit note first.'), error: true);
    return;
  }
  final amount = TextEditingController(text: Money.toInput(-bal));
  final reason = TextEditingController();
  var method = PayMethod.cash;
  final idem = newId();
  await openPage<bool>(
    context,
    FormPage(
      title: tr('Refund money to customer'),
      onSave: () async => await guard(context, () => s.payments.refundToCustomer(
              customerId: customerId, amountMinor: Money.parse(amount.text), method: method, reason: reason.text, idempotencyKey: idem),
          success: tr('Refund saved')) != null,
      fields: (c) => [
        Text('${tr('Customer credit')}: ${money(-bal)}'),
        MoneyField(controller: amount, label: tr('Refund amount'), required: true, allowZero: false),
        dropdown<String>(label: tr('Paid from'), value: method,
            items: {for (final m in PayMethod.all.where((m) => m != PayMethod.credit)) m: label(payMethodLabels, m)}, onChanged: (v) => method = v!),
        textField(reason, tr('Reason'), required: true),
      ],
    ),
  );
}
