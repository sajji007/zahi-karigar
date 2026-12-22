import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import 'customers_screen.dart';
import 'invoices_screen.dart';
import 'jobs_screen.dart';

typedef _Rows = List<Map<String, Object?>>;

/// One search for customers, jobs and bills. Shows only what the user may see.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String q = '';
  int token = 0;

  Future<(_Rows, _Rows, _Rows)> _find(AppState app) async {
    final s = app.s;
    final text = q.trim();
    if (text.isEmpty) return (<Map<String, Object?>>[], <Map<String, Object?>>[], <Map<String, Object?>>[]);
    return (
      app.can(Perm.customersView) ? await s.customers.search(text, limit: 8) : <Map<String, Object?>>[],
      app.can(Perm.jobsView) ? (await s.jobs.list(filter: 'all', query: text)).take(8).toList() : <Map<String, Object?>>[],
      app.can(Perm.invoicesView) ? (await s.invoices.list(query: text)).take(8).toList() : <Map<String, Object?>>[],
    );
  }

  Future<void> _open(Widget page) async {
    await openPage(context, page);
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Search'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(children: [
            SearchBox(hint: tr('Name, phone, job no or bill no'), autofocus: true, onChanged: (v) => setState(() => q = v)),
            Expanded(
              child: AsyncView<(_Rows, _Rows, _Rows)>(
                reloadToken: '$q|$token',
                load: () => _find(app),
                builder: (c, found) {
                  final (customers, jobs, bills) = found;
                  if (q.trim().isEmpty) return EmptyState(tr('Type a name, phone number, job number or bill number'), icon: Icons.search_rounded);
                  if (customers.isEmpty && jobs.isEmpty && bills.isEmpty) return EmptyState(tr('Nothing found'), icon: Icons.search_off_rounded);
                  return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
                    if (customers.isNotEmpty) SectionTitle(tr('Customers')),
                    for (final r in customers)
                      RowCard(
                        leading: Initials(r['name'] as String, size: 44),
                        title: Text('${r['name']}'),
                        subtitle: Text('${r['phone'] ?? r['code']}'),
                        onTap: () => _open(CustomerDetail(id: r['id'] as String)),
                      ),
                    if (jobs.isNotEmpty) SectionTitle(tr('Jobs')),
                    for (final j in jobs) JobCard(j, today: app.s.ctx.clock.today(), onTap: () => _open(JobDetail(id: j['id'] as String))),
                    if (bills.isNotEmpty) SectionTitle(tr('Invoices')),
                    for (final r in bills)
                      RowCard(
                        leading: SoftIcon(Icons.receipt_long_rounded, color: statusColor(r['status'] as String?)),
                        title: Text('${r['customer_name']}'),
                        subtitle: Text('${r['invoice_no']} · ${niceDate(r['date'])}'),
                        trailing: Text(money(r['total_minor'] as int)),
                        onTap: () => _open(InvoiceDetail(id: r['id'] as String)),
                      ),
                  ]);
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
