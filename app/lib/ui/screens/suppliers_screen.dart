import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/ids.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/payment_service.dart';
import '../../services/purchase_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';
import '../doc_actions.dart';
import '../line_editor.dart';

class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key});
  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  String q = '';
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Suppliers'))),
      floatingActionButton: app.can(Perm.suppliersManage) && !app.readOnly
          ? FloatingActionButton.extended(
              onPressed: () async {
                await supplierForm(context);
                if (mounted) setState(() => token++);
              },
              icon: const Icon(Icons.add_business),
              label: Text(tr('New supplier')))
          : null,
      body: Column(children: [
        SearchBox(hint: tr('Search supplier'), onChanged: (v) => setState(() => q = v)),
        Expanded(
          child: AsyncView<List<Map<String, Object?>>>(
            reloadToken: '$q|$token',
            load: () => app.s.suppliers.list(query: q),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No suppliers yet'), icon: Icons.local_shipping_outlined)
                : ListView(padding: kListPad, children: [
                    for (final r in rows)
                      RowCard(
                        leading: Initials(r['name'] as String, size: 46),
                        title: Text(r['name'] as String),
                        subtitle: Text('${r['code']} · ${r['phone'] ?? ''}'),
                        trailing: (r['balance_minor'] as int) == 0
                            ? null
                            : Text('${tr('We owe')} ${money(r['balance_minor'] as int)}', style: const TextStyle(color: ZkColors.red)),
                        onTap: () async {
                          await openPage(context, SupplierDetail(id: r['id'] as String));
                          if (mounted) setState(() => token++);
                        },
                      ),
                  ]),
          ),
        ),
      ]),
    );
  }
}

Future<void> supplierForm(BuildContext context, {Map<String, Object?>? existing}) async {
  final s = svc(context);
  String? v(String k) => existing?[k] as String?;
  final c = {for (final k in ['name', 'contact_person', 'phone', 'whatsapp', 'address', 'city', 'notes']) k: TextEditingController(text: v(k))};
  final opening = TextEditingController();
  await openPage<bool>(
    context,
    FormPage(
      title: existing == null ? tr('New supplier') : tr('Edit supplier'),
      onSave: () async => await guard(context, () => s.suppliers.save(
              id: existing?['id'] as String?, name: c['name']!.text, contactPerson: c['contact_person']!.text, phone: c['phone']!.text,
              whatsapp: c['whatsapp']!.text, address: c['address']!.text, city: c['city']!.text, notes: c['notes']!.text,
              openingBalanceMinor: moneyOf(opening))) != null,
      fields: (x) => [
        textField(c['name']!, tr('Supplier name'), required: true),
        textField(c['contact_person']!, tr('Contact person')),
        textField(c['phone']!, tr('Mobile number'), keyboard: TextInputType.phone),
        textField(c['whatsapp']!, tr('WhatsApp number'), keyboard: TextInputType.phone),
        textField(c['address']!, tr('Address')),
        textField(c['city']!, tr('City')),
        textField(c['notes']!, tr('Notes'), maxLines: 2),
        if (existing == null) MoneyField(controller: opening, label: tr('Old balance we owe (optional)')),
      ],
    ),
  );
}

class SupplierDetail extends StatefulWidget {
  final String id;
  const SupplierDetail({super.key, required this.id});
  @override
  State<SupplierDetail> createState() => _SupplierDetailState();
}

class _SupplierDetailState extends State<SupplierDetail> {
  int token = 0;
  void refresh() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    final canManage = app.can(Perm.suppliersManage) && !app.readOnly;
    return AsyncView<(Map<String, Object?>?, List<Map<String, Object?>>, List<Map<String, Object?>>)>(
      reloadToken: token,
      load: () async => (await s.suppliers.get(widget.id), await s.purchases.list(supplierId: widget.id), await s.suppliers.statement(widget.id)),
      builder: (c, d) {
        final (sup, purchases, statement) = d;
        if (sup == null) return Scaffold(appBar: ZkAppBar(), body: EmptyState(tr('Not found')));
        final bal = statement.isEmpty ? 0 : statement.last['balance_minor'] as int;
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: ZkAppBar(
              title: Text(sup['name'] as String),
              bottom: TabBar(tabs: [Tab(text: tr('Purchases')), Tab(text: tr('Ledger'))]),
              actions: [
                if (canManage)
                  IconButton(icon: const Icon(Icons.edit), tooltip: tr('Edit'), onPressed: () async {
                    await supplierForm(context, existing: sup);
                    refresh();
                  }),
                IconButton(
                    icon: const Icon(Icons.picture_as_pdf),
                    tooltip: tr('Statement'),
                    onPressed: () => showDocActions(context, fileName: 'Supplier_${sup['code']}', make: (d) => d.statement('supplier', widget.id))),
                if (canManage)
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'archive') await guard(context, () => s.suppliers.setArchived(widget.id, sup['archived'] != 1));
                      refresh();
                    },
                    itemBuilder: (_) => [PopupMenuItem(value: 'archive', child: Text(sup['archived'] == 1 ? tr('Restore from archive') : tr('Archive')))],
                  ),
              ],
            ),
            body: Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  TotalBanner(label: tr('We owe'), value: money(bal), icon: Icons.account_balance_wallet_rounded),
                  if (canManage)
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(icon: const Icon(Icons.shopping_cart), label: Text(tr('New purchase')), onPressed: () async {
                        await openPage(context, PurchaseForm(supplier: sup));
                        refresh();
                      }),
                      OutlinedButton.icon(icon: const Icon(Icons.payments), label: Text(tr('Pay supplier')), onPressed: () async {
                        await _pay(sup, bal);
                        refresh();
                      }),
                      OutlinedButton.icon(icon: const Icon(Icons.undo), label: Text(tr('Return to supplier')), onPressed: () async {
                        await openPage(context, PurchaseForm(supplier: sup, isReturn: true));
                        refresh();
                      }),
                    ]),
                ]),
              ),
              Expanded(
                child: TabBarView(children: [
                  purchases.isEmpty
                      ? EmptyState(tr('No purchases yet'))
                      : ListView(padding: kListPad, children: [
                          for (final p in purchases)
                            RowCard(
                              title: Text('${p['purchase_no']}${p['kind'] == 'return' ? ' (${tr('return')})' : ''}${p['status'] == 'cancelled' ? ' (${tr('cancelled')})' : ''}'),
                              subtitle: Text('${niceDate(p['date'])}${p['supplier_invoice_no'] == null ? '' : ' · ${tr('Bill')} ${p['supplier_invoice_no']}'}'),
                              trailing: Text(money(p['total_minor'] as int)),
                              onTap: () => _purchase(p),
                            ),
                        ]),
                  statement.isEmpty
                      ? EmptyState(tr('No transactions yet'))
                      : ListView(padding: kListPad, children: [
                          for (final r in statement.reversed)
                            RowCard(
                              dense: true,
                              title: Text(tr((r['memo'] ?? '') as String)),
                              subtitle: Text('${niceDate(r['date'])} · ${r['entry_no'] ?? ''}'),
                              trailing: Text(money(r['balance_minor'] as int)),
                            ),
                        ]),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _purchase(Map<String, Object?> p) async {
    final s = svc(context);
    final items = await s.purchases.items(p['id'] as String);
    if (!mounted) return;
    final cancel = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(p['purchase_no'] as String),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final i in items)
              ListTile(dense: true, title: Text(i['name'] as String), subtitle: Text('${Qty.format(i['qty_milli'] as int)} ${i['unit']} × ${money(i['unit_cost_minor'] as int)}')),
            KV(tr('Total'), money(p['total_minor'] as int), bold: true),
          ]),
        ),
        actions: [
          if (p['status'] != 'cancelled' && s.ctx.session!.can(Perm.purchasesManage))
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Cancel this purchase'))),
          FilledButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Close'))),
        ],
      ),
    );
    if (cancel == true && mounted) {
      final reason = await askText(context, tr('Why cancel? Stock and supplier balance will be reversed.'));
      if (reason != null && mounted) await guard(context, () => s.purchases.cancel(p['id'] as String, reason), success: tr('Purchase cancelled'));
      refresh();
    }
  }

  Future<void> _pay(Map<String, Object?> sup, int bal) async {
    final s = svc(context);
    final amount = TextEditingController(text: bal > 0 ? Money.toInput(bal) : '');
    final ref = TextEditingController();
    var method = PayMethod.cash;
    final idem = newId();
    await openPage<bool>(
      context,
      FormPage(
        title: '${tr('Pay supplier')} · ${sup['name']}',
        onSave: () async => await guard(context, () => s.payments.payToSupplier(
                supplierId: widget.id, amountMinor: Money.parse(amount.text), method: method, reference: ref.text, idempotencyKey: idem, confirmDuplicate: true),
            success: tr('Payment saved')) != null,
        fields: (c) => [
          MoneyField(controller: amount, label: tr('Amount'), required: true, allowZero: false),
          dropdown<String>(label: tr('Paid by'), value: method,
              items: {for (final m in PayMethod.all.where((m) => m != PayMethod.credit)) m: label(payMethodLabels, m)}, onChanged: (v) => method = v!),
          textField(ref, tr('Transaction ID / reference')),
        ],
      ),
    );
  }
}

class _PLine {
  final Map<String, Object?> item;
  int qty;
  int cost;
  _PLine(this.item, this.qty, this.cost);
}

class PurchaseForm extends StatefulWidget {
  final Map<String, Object?> supplier;
  final bool isReturn;
  const PurchaseForm({super.key, required this.supplier, this.isReturn = false});
  @override
  State<PurchaseForm> createState() => _PurchaseFormState();
}

class _PurchaseFormState extends State<PurchaseForm> {
  final lines = <_PLine>[];
  final billNo = TextEditingController();
  final note = TextEditingController();
  final paidNow = TextEditingController();
  var method = PayMethod.cash;
  final idem = newId();
  bool saving = false;

  int get total => lines.fold(0, (s, l) => s + Qty.lineTotal(l.qty, l.cost));

  Future<void> _add() async {
    final it = await pickItem(context);
    if (it == null || !mounted) return;
    final qty = TextEditingController(text: '1');
    final cost = TextEditingController(text: Money.toInput((it['purchase_price_minor'] as int?) ?? (it['avg_cost_minor'] as int?) ?? 0));
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(it['name'] as String),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            QtyField(controller: qty, label: tr('Quantity')),
            MoneyField(controller: cost, label: tr('Cost per unit'), required: true),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null, child: Text(tr('Add'))),
        ],
      ),
    );
    if (ok == true) setState(() => lines.add(_PLine(it, Qty.parse(qty.text), Money.parse(cost.text))));
  }

  @override
  Widget build(BuildContext context) {
    final s = svc(context);
    return Scaffold(
      appBar: ZkAppBar(title: Text('${widget.isReturn ? tr('Return to supplier') : tr('New purchase')} · ${widget.supplier['name']}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: PageList(children: [
            SectionCard(
              title: tr('Items'),
              trailing: FilledButton.tonalIcon(onPressed: _add, icon: const Icon(Icons.add), label: Text(tr('Add item'))),
              children: [
                if (lines.isEmpty) Text(tr('Add the items you bought. New items can be created in Stock first.')),
                for (var i = 0; i < lines.length; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(lines[i].item['name'] as String),
                    subtitle: Text('${Qty.format(lines[i].qty)} × ${money(lines[i].cost)}'),
                    trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => lines.removeAt(i))),
                  ),
                KV(tr('Total'), money(total), bold: true),
              ],
            ),
            if (!widget.isReturn)
              SectionCard(children: [
                textField(billNo, tr("Supplier's bill number")),
                const Gap(),
                MoneyField(controller: paidNow, label: tr('Paid now (leave empty if on credit)')),
                const Gap(),
                dropdown<String>(label: tr('Paid by'), value: method,
                    items: {for (final m in PayMethod.all.where((m) => m != PayMethod.credit)) m: label(payMethodLabels, m)},
                    onChanged: (v) => method = v!),
              ]),
            textField(note, tr('Note')),
            const Gap(),
            FilledButton.icon(
              icon: const Icon(Icons.check),
              label: Text(tr('Save')),
              onPressed: saving || lines.isEmpty
                  ? null
                  : () async {
                      setState(() => saving = true);
                      final pl = [for (final l in lines) PurchaseLine(l.item['id'] as String, l.qty, l.cost)];
                      final id = await guard(
                          context,
                          () => widget.isReturn
                              ? s.purchases.createReturn(supplierId: widget.supplier['id'] as String, lines: pl, note: note.text)
                              : s.purchases.create(
                                  supplierId: widget.supplier['id'] as String, lines: pl, supplierInvoiceNo: billNo.text, note: note.text,
                                  paidNowMinor: moneyOf(paidNow), paidMethod: method, idempotencyKey: idem),
                          success: tr('Saved'));
                      if (!context.mounted) return;
                      setState(() => saving = false);
                      if (id != null) Navigator.pop(context, true);
                    },
            ),
          ]),
        ),
      ),
    );
  }
}
