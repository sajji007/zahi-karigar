import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../doc_actions.dart';
import 'customers_screen.dart';
import 'jobs_screen.dart';

const warrantyKindLabels = {'service': 'Service / repair work', 'part': 'Part', 'product': 'Product'};

class WarrantyScreen extends StatefulWidget {
  const WarrantyScreen({super.key});
  @override
  State<WarrantyScreen> createState() => _WarrantyScreenState();
}

class _WarrantyScreenState extends State<WarrantyScreen> {
  int token = 0;
  void refresh() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: ZkAppBar(
          title: Text(tr('Warranty & service')),
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            Tab(text: tr('Active')), Tab(text: tr('Expiring in 30 days')), Tab(text: tr('Expired')), Tab(text: tr('Claims')), Tab(text: tr('Service due')),
          ]),
        ),
        floatingActionButton: app.can(Perm.warrantyManage) && !app.readOnly
            ? FloatingActionButton.extended(
                onPressed: () async {
                  await _addManual();
                  refresh();
                },
                icon: const Icon(Icons.verified),
                label: Text(tr('Add warranty')))
            : null,
        body: TabBarView(children: [
          for (final f in ['active', 'expiring', 'expired'])
            AsyncView<List<Map<String, Object?>>>(
              reloadToken: token,
              load: () => s.warranty.list(filter: f),
              builder: (c, rows) => rows.isEmpty
                  ? EmptyState(tr('Nothing here'), icon: Icons.verified_outlined)
                  : ListView(padding: kListPad, children: [
                      for (final w in rows)
                        RowCard(
                          title: Text('${w['description']} · ${w['customer_name']}'),
                          subtitle: Text('${w['certificate_no'] ?? ''} · ${niceDate(w['start_date'])} – ${niceDate(w['end_date'])}'
                              '${(w['claims'] as int) > 0 ? ' · ${tr('Claims')}: ${w['claims']}' : ''}'),
                          trailing: Text(label(warrantyKindLabels, w['kind'])),
                          onTap: () async {
                            await _warrantyActions(w, expired: f == 'expired');
                            refresh();
                          },
                        ),
                    ]),
            ),
          AsyncView<List<Map<String, Object?>>>(
            reloadToken: token,
            load: () => s.warranty.claims(),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No warranty claims'))
                : ListView(padding: kListPad, children: [
                    for (final r in rows)
                      RowCard(
                        title: Text('${r['customer_name']} · ${r['description']}'),
                        subtitle: Text('${niceDate(r['date'])} · ${r['issue']}${r['job_no'] == null ? '' : ' · ${r['job_no']}'}${r['resolution'] == null ? '' : '\n${r['resolution']}'}'),
                        trailing: StatusChip(tr(r['status'] == 'open' ? 'Open' : r['status'] == 'resolved' ? 'Resolved' : 'Rejected'),
                            color: r['status'] == 'open' ? Colors.orange : r['status'] == 'resolved' ? Colors.green : Colors.grey),
                        onTap: r['status'] != 'open' || !app.can(Perm.warrantyManage) || app.readOnly
                            ? null
                            : () async {
                                final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (c) => SimpleDialog(title: Text(tr('Close claim')), children: [
                                          SimpleDialogOption(onPressed: () => Navigator.pop(c, true), child: Text(tr('Resolved'))),
                                          SimpleDialogOption(onPressed: () => Navigator.pop(c, false), child: Text(tr('Rejected'))),
                                        ]));
                                if (ok == null || !context.mounted) return;
                                final note = await askText(context, tr('What was done?'));
                                if (note == null || !context.mounted) return;
                                await guard(context, () => s.warranty.resolveClaim(r['id'] as String, note, rejected: !ok));
                                refresh();
                              },
                      ),
                  ]),
          ),
          AsyncView<List<Map<String, Object?>>>(
            reloadToken: token,
            load: () => s.warranty.maintenanceDue(days: 14),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No equipment due for service in the next 14 days'))
                : ListView(padding: kListPad, children: [
                    for (final e in rows)
                      RowCard(
                        title: Text('${e['name']} · ${e['customer_name']}'),
                        subtitle: Text('${tr('Next service')}: ${niceDate(e['next_service_date'])}'),
                        trailing: Wrap(children: [
                          IconButton(
                            tooltip: tr('WhatsApp reminder'),
                            icon: const Icon(Icons.chat),
                            onPressed: () async {
                              final biz = await s.settings.all();
                              final text = await s.messages.build('next_service', L10n.lang, {
                                'business': biz['business_name'], 'customer': e['customer_name'] as String, 'item': e['name'] as String,
                                'date': e['next_service_date'] as String,
                              });
                              if (context.mounted) {
                                await openWhatsApp(context, phone: (e['whatsapp'] ?? e['customer_phone']) as String?, text: text,
                                    templateKey: 'next_service', customerId: e['customer_id'] as String);
                              }
                            },
                          ),
                          if (app.can(Perm.jobsCreate) && !app.readOnly)
                            IconButton(
                              tooltip: tr('New job'),
                              icon: const Icon(Icons.add_task),
                              onPressed: () async {
                                final cust = await s.customers.get(e['customer_id'] as String);
                                if (cust != null && context.mounted) await openNewJob(context, customer: cust);
                                refresh();
                              },
                            ),
                        ]),
                      ),
                  ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _warrantyActions(Map<String, Object?> w, {required bool expired}) async {
    final s = svc(context);
    final app = appOf(context);
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(w['description'] as String), subtitle: Text('${w['start_date']} → ${w['end_date']}')),
          ListTile(leading: const Icon(Icons.workspace_premium), title: Text(tr('Warranty certificate (print / PDF)')), onTap: () => Navigator.pop(c, 'cert')),
          ListTile(leading: const Icon(Icons.chat), title: Text(tr('WhatsApp: warranty expiry reminder')), onTap: () => Navigator.pop(c, 'wa')),
          if (!expired && app.can(Perm.warrantyManage) && !app.readOnly)
            ListTile(leading: const Icon(Icons.report_problem), title: Text(tr('Warranty claim (opens a repeat job)')), onTap: () => Navigator.pop(c, 'claim')),
          if (w['job_id'] != null) ListTile(leading: const Icon(Icons.build), title: Text(tr('Open original job')), onTap: () => Navigator.pop(c, 'job')),
        ]),
      ),
    );
    if (v == null || !mounted) return;
    switch (v) {
      case 'cert':
        await showDocActions(context, fileName: 'Warranty_${w['certificate_no'] ?? w['id']}', make: (d) => d.warrantyCertificate(w['id'] as String));
      case 'job':
        await openPage(context, JobDetail(id: w['job_id'] as String));
      case 'wa':
        final biz = await s.settings.all();
        final text = await s.messages.build('warranty_expiry', L10n.lang, {
          'business': biz['business_name'], 'business_phone': biz['mobile'], 'customer': w['customer_name'] as String,
          'item': w['description'] as String, 'date': w['end_date'] as String,
        });
        if (mounted) {
          await openWhatsApp(context, phone: w['customer_phone'] as String?, text: text, templateKey: 'warranty_expiry', customerId: w['customer_id'] as String);
        }
      case 'claim':
        final issue = await askText(context, tr('What is the problem now?'), maxLines: 3);
        if (issue != null && mounted) {
          await guard(context, () => s.warranty.claim(w['id'] as String, issue: issue), success: tr('Claim saved and a repeat job was opened'));
        }
    }
  }

  Future<void> _addManual() async {
    final s = svc(context);
    final cust = await pickCustomer(context);
    if (cust == null || !mounted) return;
    var kind = 'service';
    final desc = TextEditingController();
    final days = TextEditingController(text: '90');
    var start = s.ctx.clock.today();
    await openPage<bool>(
      context,
      FormPage(
        title: '${tr('Add warranty')} · ${cust['name']}',
        onSave: () async => await guard(context, () => s.warranty.addManual(
                customerId: cust['id'] as String, kind: kind, description: desc.text, startDate: start, days: int.tryParse(days.text) ?? 0),
            success: tr('Saved')) != null,
        fields: (c) => [
          dropdown<String>(label: tr('Type'), value: kind, items: {for (final e in warrantyKindLabels.entries) e.key: tr(e.value)}, onChanged: (v) => kind = v!),
          textField(desc, tr('What is covered'), required: true),
          textField(days, tr('Warranty (days)'), keyboard: TextInputType.number, required: true),
          StatefulBuilder(builder: (c, setS) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Starts on')),
                trailing: Text(start),
                onTap: () async {
                  final d = await pickDateKey(c, initial: start);
                  if (d != null) setS(() => start = d);
                },
              )),
        ],
      ),
    );
  }
}
