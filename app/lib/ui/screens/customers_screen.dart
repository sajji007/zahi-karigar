import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/customer_service.dart';
import '../app_state.dart';
import '../common.dart';
import '../doc_actions.dart';
import 'invoices_screen.dart';
import 'jobs_screen.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});
  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String q = '';
  bool archived = false;
  int token = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Customers')), actions: [
        FilterChip(label: Text(tr('Show archived')), selected: archived, onSelected: (v) => setState(() => archived = v)),
        const Gap(8),
      ]),
      floatingActionButton: app.can(Perm.customersCreate) && !app.readOnly
          ? FloatingActionButton.extended(
              onPressed: () async {
                final id = await openCustomerForm(context);
                if (id != null) setState(() => token++);
              },
              icon: const Icon(Icons.person_add),
              label: Text(tr('New customer')))
          : null,
      body: Column(children: [
        SearchBox(hint: tr('Search name, phone or customer ID'), onChanged: (v) => setState(() => q = v)),
        Expanded(
          child: AsyncView<List<Map<String, Object?>>>(
            reloadToken: '$q|$archived|$token',
            load: () => app.s.customers.search(q, includeArchived: archived),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(q.isEmpty ? tr('No customers yet. Add your first customer.') : tr('No customer found'), icon: Icons.people)
                : ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (c, i) {
                      final r = rows[i];
                      final bal = r['balance_minor'] as int;
                      return ListTile(
                        leading: CircleAvatar(child: Text((r['name'] as String).characters.first.toUpperCase())),
                        title: Text('${r['name']}${r['archived'] == 1 ? ' (${tr('archived')})' : ''}'),
                        subtitle: Text('${r['code']} · ${r['phone'] ?? '-'} · ${label(customerTypeLabels, r['customer_type'])}'),
                        trailing: app.canFinance && bal != 0
                            ? Text(bal > 0 ? '${tr('Owes')} ${money(bal)}' : '${tr('Advance')} ${money(-bal)}',
                                style: TextStyle(color: bal > 0 ? Colors.red : Colors.green, fontWeight: FontWeight.bold))
                            : null,
                        onTap: () async {
                          await openPage(context, CustomerDetail(id: r['id'] as String));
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

/// Returns the new/edited customer id.
Future<String?> openCustomerForm(BuildContext context, {Map<String, Object?>? existing}) async {
  final s = svc(context);
  final name = TextEditingController(text: existing?['name'] as String?);
  final phone = TextEditingController(text: existing?['phone'] as String?);
  final wa = TextEditingController(text: existing?['whatsapp'] as String?);
  final address = TextEditingController();
  final city = TextEditingController();
  final notes = TextEditingController(text: existing?['notes'] as String?);
  final opening = TextEditingController();
  String type = (existing?['customer_type'] as String?) ?? 'home';
  String? result;
  bool allowDup = false;

  Future<bool> save() async {
    try {
      if (existing == null) {
        result = await s.customers.create(
            name: name.text, phone: phone.text, whatsapp: wa.text, type: type, notes: notes.text, address: address.text,
            city: city.text, openingBalanceMinor: moneyOf(opening), allowDuplicate: allowDup);
      } else {
        await s.customers.update(existing['id'] as String,
            name: name.text, phone: phone.text, whatsapp: wa.text, type: type, notes: notes.text, allowDuplicate: allowDup);
        result = existing['id'] as String;
      }
      return true;
    } on DuplicateCustomerException catch (e) {
      if (!context.mounted) return false;
      final names = e.matches.map((m) => '${m['code']} ${m['name']} ${m['phone'] ?? ''}').join('\n');
      final go = await confirm(context, '${tr('A customer with this name or phone already exists')}:\n\n$names\n\n${tr('Save anyway?')}');
      if (!go) return false;
      allowDup = true;
      return save();
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
      return false;
    }
  }

  final ok = await openPage<bool>(
    context,
    FormPage(
      title: existing == null ? tr('New customer') : tr('Edit customer'),
      onSave: save,
      fields: (c) => [
        textField(name, tr('Customer name'), required: true),
        textField(phone, tr('Mobile number'), keyboard: TextInputType.phone, hint: '03xx-xxxxxxx'),
        textField(wa, tr('WhatsApp number (if different)'), keyboard: TextInputType.phone),
        StatefulBuilder(builder: (c, setS) => dropdown<String>(
            label: tr('Customer type'), value: type,
            items: {for (final t in CustomerService.types) t: label(customerTypeLabels, t)}, onChanged: (v) => setS(() => type = v!))),
        if (existing == null) ...[
          textField(address, tr('Address')),
          textField(city, tr('City')),
          if (svc(c).ctx.session!.can(Perm.financeManage))
            MoneyField(controller: opening, label: tr('Old balance the customer owes (optional)')),
        ],
        textField(notes, tr('Notes'), maxLines: 3),
      ],
    ),
  );
  return ok == true ? result : null;
}

/// Search-and-pick dialog used by jobs, invoices, quotations and payments.
Future<Map<String, Object?>?> pickCustomer(BuildContext context) async {
  final s = svc(context);
  return showDialog<Map<String, Object?>>(
    context: context,
    builder: (c) {
      var q = '';
      return StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: Text(tr('Choose customer')),
          content: SizedBox(
            width: 520,
            height: 480,
            child: Column(children: [
              TextField(autofocus: true, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('Name or phone')),
                  onChanged: (v) => setS(() => q = v)),
              Expanded(
                child: AsyncView<List<Map<String, Object?>>>(
                  reloadToken: q,
                  load: () => s.customers.search(q, limit: 50),
                  builder: (c2, rows) => ListView(children: [
                    for (final r in rows)
                      ListTile(title: Text(r['name'] as String), subtitle: Text('${r['code']} · ${r['phone'] ?? ''}'), onTap: () => Navigator.pop(c, r)),
                  ]),
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
            if (s.ctx.session!.can(Perm.customersCreate))
              FilledButton.icon(
                icon: const Icon(Icons.person_add),
                label: Text(tr('New customer')),
                onPressed: () async {
                  final id = await openCustomerForm(c);
                  if (id == null) return;
                  final picked = await s.customers.get(id);
                  if (c.mounted) Navigator.pop(c, picked);
                },
              ),
          ],
        ),
      );
    },
  );
}

class CustomerDetail extends StatefulWidget {
  final String id;
  const CustomerDetail({super.key, required this.id});
  @override
  State<CustomerDetail> createState() => _CustomerDetailState();
}

class _CustomerDetailState extends State<CustomerDetail> {
  int token = 0;
  void refresh() => setState(() => token++);

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return AsyncView<Map<String, Object?>?>(
      reloadToken: token,
      load: () => s.customers.get(widget.id),
      builder: (c, cust) {
        if (cust == null) return Scaffold(appBar: AppBar(), body: EmptyState(tr('No customer found')));
        final tabs = [tr('Details'), tr('Jobs'), if (app.canFinance) tr('Account'), tr('Equipment')];
        return DefaultTabController(
          length: tabs.length,
          child: Scaffold(
            appBar: AppBar(
              title: Text(cust['name'] as String),
              bottom: TabBar(isScrollable: true, tabs: [for (final t in tabs) Tab(text: t)]),
              actions: [
                if (app.can(Perm.customersEdit) && !app.readOnly)
                  IconButton(tooltip: tr('Edit'), icon: const Icon(Icons.edit), onPressed: () async {
                    if (await openCustomerForm(context, existing: cust) != null) refresh();
                  }),
                PopupMenuButton<String>(
                  onSelected: (v) => _menu(v, cust),
                  itemBuilder: (_) => [
                    if (app.can(Perm.jobsCreate)) PopupMenuItem(value: 'job', child: Text(tr('New job'))),
                    if (app.can(Perm.paymentsReceive)) PopupMenuItem(value: 'pay', child: Text(tr('Payment received'))),
                    if (app.canFinance) PopupMenuItem(value: 'statement', child: Text(tr('Statement (print / PDF)'))),
                    PopupMenuItem(value: 'reminder', child: Text(tr('Payment reminder on WhatsApp'))),
                    if (app.can(Perm.customersArchive))
                      PopupMenuItem(value: 'archive', child: Text(cust['archived'] == 1 ? tr('Restore from archive') : tr('Archive'))),
                    if (app.can(Perm.customersArchive)) PopupMenuItem(value: 'delete', child: Text(tr('Delete'))),
                  ],
                ),
              ],
            ),
            body: TabBarView(children: [
              _details(cust),
              _jobs(),
              if (app.canFinance) _account(cust),
              _equipment(),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _menu(String v, Map<String, Object?> cust) async {
    final s = svc(context);
    switch (v) {
      case 'job':
        await openNewJob(context, customer: cust);
      case 'pay':
        await receivePaymentDialog(context, customer: cust);
      case 'statement':
        await showDocActions(context, fileName: 'Statement_${cust['code']}', make: (d) => d.statement('customer', widget.id));
      case 'reminder':
        final bal = await s.customers.balance(widget.id);
        final biz = await s.settings.all();
        final text = await s.messages.build('payment_reminder', L10n.lang,
            {'business': biz['business_name'], 'customer': cust['name'] as String, 'balance': Money.format(bal, symbol: false)});
        if (mounted) await openWhatsApp(context, phone: (cust['whatsapp'] ?? cust['phone']) as String?, text: text, templateKey: 'payment_reminder', customerId: widget.id);
      case 'archive':
        await guard(context, () => s.customers.setArchived(widget.id, cust['archived'] != 1));
      case 'delete':
        if (await confirm(context, tr('Delete this customer? This cannot be undone.'), danger: true) && mounted) {
          final ok = await guard(context, () async {
            await s.customers.delete(widget.id);
            return true;
          });
          if (ok == true && mounted) {
            Navigator.pop(context);
            return;
          }
        }
    }
    refresh();
  }

  Widget _details(Map<String, Object?> cust) {
    final s = svc(context);
    return ListView(padding: const EdgeInsets.all(12), children: [
      SectionCard(children: [
        KV(tr('Customer ID'), cust['code'] as String),
        KV(tr('Mobile'), cust['phone'] as String?),
        KV(tr('WhatsApp'), cust['whatsapp'] as String?),
        KV(tr('Type'), label(customerTypeLabels, cust['customer_type'])),
        KV(tr('Notes'), cust['notes'] as String?),
        KV(tr('Customer since'), (cust['created_at'] as String).substring(0, 10)),
      ]),
      AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: () => s.customers.addresses(widget.id),
        builder: (c, addrs) => SectionCard(
          title: tr('Addresses'),
          trailing: IconButton(
            icon: const Icon(Icons.add_location_alt),
            tooltip: tr('Add address'),
            onPressed: () async {
              final a = await askText(context, tr('Add address'), maxLines: 2);
              if (a != null && mounted) {
                await guard(context, () => s.customers.addAddress(widget.id, a));
                refresh();
              }
            },
          ),
          children: [
            if (addrs.isEmpty) Text(tr('No address saved')),
            for (final a in addrs)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(a['is_default'] == 1 ? Icons.home : Icons.place),
                title: Text(a['address'] as String),
                subtitle: a['city'] == null ? null : Text(a['city'] as String),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    await guard(context, () => s.customers.removeAddress(a['id'] as String));
                    refresh();
                  },
                ),
              ),
          ],
        ),
      ),
    ]);
  }

  Widget _jobs() => AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: () => svc(context).customers.jobs(widget.id),
        builder: (c, jobs) => jobs.isEmpty
            ? EmptyState(tr('No jobs yet'))
            : ListView(children: [
                for (final j in jobs)
                  ListTile(
                    title: Text('${j['job_no']} · ${j['equipment_name'] ?? j['service_type'] ?? ''}'),
                    subtitle: Text('${j['booking_date']} · ${j['reported_fault'] ?? ''}'),
                    trailing: StatusChip(label(jobStatusLabels, j['status']), color: statusColor(j['status'] as String?)),
                    onTap: () async {
                      await openPage(context, JobDetail(id: j['id'] as String));
                      refresh();
                    },
                  ),
              ]),
      );

  Widget _account(Map<String, Object?> cust) => AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: () => svc(context).customers.statement(widget.id),
        builder: (c, rows) {
          final bal = rows.isEmpty ? 0 : rows.last['balance_minor'] as int;
          return ListView(padding: const EdgeInsets.all(12), children: [
            SectionCard(children: [
              KV(bal >= 0 ? tr('Customer owes') : tr('Advance with us'), money(bal.abs()), bold: true),
              const Gap(8),
              Wrap(spacing: 8, children: [
                OutlinedButton.icon(
                    icon: const Icon(Icons.picture_as_pdf),
                    label: Text(tr('Statement')),
                    onPressed: () => showDocActions(context, fileName: 'Statement_${cust['code']}', make: (d) => d.statement('customer', widget.id))),
                OutlinedButton.icon(
                    icon: const Icon(Icons.table_view),
                    label: Text(tr('Export CSV')),
                    onPressed: () => exportTextFile(context, 'Statement_${cust['code']}.csv', [
                          'Date,Details,Debit,Credit,Balance',
                          for (final r in rows)
                            '${r['date']},"${(r['memo'] ?? '').toString().replaceAll('"', "'")}",${Money.toInput(r['debit_minor'] as int)},${Money.toInput(r['credit_minor'] as int)},${Money.toInput(r['balance_minor'] as int)}',
                        ].join('\n'))),
              ]),
            ]),
            const Gap(8),
            if (rows.isEmpty) EmptyState(tr('No transactions yet')),
            for (final r in rows.reversed)
              ListTile(
                dense: true,
                title: Text(tr((r['memo'] ?? '') as String)),
                subtitle: Text('${r['date']} · ${r['entry_no'] ?? ''}'),
                trailing: TrailingInfo([
                  Text((r['debit_minor'] as int) > 0 ? '+ ${money(r['debit_minor'] as int)}' : '- ${money(r['credit_minor'] as int)}',
                      style: TextStyle(color: (r['debit_minor'] as int) > 0 ? Colors.red : Colors.green)),
                  Text(money(r['balance_minor'] as int), style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
          ]);
        },
      );

  Widget _equipment() {
    final s = svc(context);
    return AsyncView<List<Map<String, Object?>>>(
      reloadToken: token,
      load: () => s.customers.equipment(widget.id),
      builder: (c, eq) => Scaffold(
        floatingActionButton: FloatingActionButton.small(
          tooltip: tr('Add equipment'),
          onPressed: () async {
            if (await equipmentForm(context, widget.id)) refresh();
          },
          child: const Icon(Icons.add),
        ),
        body: eq.isEmpty
            ? EmptyState(tr('No equipment saved. Add the customer\'s AC, fridge, motor etc. to keep its service history.'))
            : ListView(children: [
                for (final e in eq)
                  ListTile(
                    leading: const Icon(Icons.devices_other),
                    title: Text([e['name'], e['brand'], e['model']].whereType<String>().join(' · ')),
                    subtitle: Text('${tr('Serial')}: ${e['serial_no'] ?? '-'} · ${tr('Next service')}: ${e['next_service_date'] ?? '-'}'),
                    onTap: () async {
                      if (await equipmentForm(context, widget.id, existing: e)) refresh();
                    },
                  ),
              ]),
      ),
    );
  }
}

Future<bool> equipmentForm(BuildContext context, String customerId, {Map<String, Object?>? existing}) async {
  final s = svc(context);
  String? v(String k) => existing?[k] as String?;
  final name = TextEditingController(text: v('name')), brand = TextEditingController(text: v('brand')),
      model = TextEditingController(text: v('model')), serial = TextEditingController(text: v('serial_no')),
      install = TextEditingController(text: v('install_date')), next = TextEditingController(text: v('next_service_date')),
      interval = TextEditingController(text: existing?['service_interval_days']?.toString() ?? ''), notes = TextEditingController(text: v('notes'));
  final ok = await openPage<bool>(
      context,
      FormPage(
        title: tr('Equipment'),
        onSave: () async => await guard(context, () => s.customers.saveEquipment(
                id: existing?['id'] as String?, customerId: customerId, name: name.text, brand: brand.text, model: model.text,
                serial: serial.text, installDate: install.text, serviceIntervalDays: int.tryParse(interval.text),
                nextServiceDate: next.text, notes: notes.text)) !=
            null,
        fields: (c) => [
          textField(name, tr('Equipment (e.g. Split AC, Fridge, Motor)'), required: true),
          textField(brand, tr('Brand')),
          textField(model, tr('Model')),
          textField(serial, tr('Serial number')),
          textField(install, tr('Installed on (YYYY-MM-DD)')),
          textField(interval, tr('Service every (days)'), keyboard: TextInputType.number),
          textField(next, tr('Next service date (YYYY-MM-DD)')),
          textField(notes, tr('Notes'), maxLines: 2),
        ],
      ));
  return ok == true;
}
