import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/dashboard_service.dart';
import '../app_state.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';
import '../shell.dart';
import 'accounts_screen.dart';
import 'customers_screen.dart';
import 'invoices_screen.dart';
import 'jobs_screen.dart';
import 'quotations_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int token = 0;
  void refresh() => setState(() => token++);

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? tr('Good morning') : h < 17 ? tr('Good afternoon') : tr('Good evening');
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final shell = shellOf(context);
    final z = ZkColors.of(context);
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async => refresh(),
        child: AsyncView<DashboardData>(
          reloadToken: token,
          load: app.s.dashboard.load,
          builder: (c, d) {
            final w = MediaQuery.sizeOf(context).width;
            final cols = w > 1300 ? 4 : w > 700 ? 3 : 2;
            // Fixed tile height (grows with Urdu / large text) so labels never get cut.
            final tileH = 112.0 * MediaQuery.textScalerOf(context).scale(1) * (L10n.lang == 'ur' ? 1.3 : 1.0);
            Widget grid(List<Widget> tiles) => GridView(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols, mainAxisExtent: tileH, mainAxisSpacing: 10, crossAxisSpacing: 10),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: tiles);
            return ListView(padding: EdgeInsets.zero, children: [
              GradHeader(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 26),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${_greeting()}, ${app.session?.userName ?? ''}',
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.white.withValues(alpha: .9), fontWeight: FontWeight.w600)),
                        Text(app.businessName, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                    IconButton(
                        tooltip: tr('Refresh'), onPressed: refresh, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
                  ]),
                  const SizedBox(height: 14),
                  Row(children: [
                    _headStat(tr("Today's jobs"), '${d.todaysJobs}', () => shell.go('jobs')),
                    const SizedBox(width: 10),
                    _headStat(tr('Pending jobs'), '${d.pendingJobs}', () => shell.go('jobs')),
                    if (d.availableCash != null) ...[
                      const SizedBox(width: 10),
                      _headStat(tr('Received today'), money(d.receivedToday), () => shell.go('accounts')),
                    ],
                  ]),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _QuickActions(onDone: refresh),
                  SectionTitle(tr('Work')),
                  grid([
                    StatTile(label: tr('Completed today'), value: '${d.completedToday}', icon: Icons.task_alt_rounded, color: ZkColors.green, onTap: () => shell.go('jobs')),
                    StatTile(label: tr('Overdue jobs'), value: '${d.overdueJobs}', icon: Icons.warning_amber_rounded,
                        color: d.overdueJobs > 0 ? ZkColors.red : null, onTap: () => shell.go('jobs')),
                    StatTile(label: tr('Upcoming bookings (7 days)'), value: '${d.upcomingBookings}', icon: Icons.event_rounded, color: ZkColors.blue, onTap: () => shell.go('bookings')),
                    if (app.can(Perm.inventoryView))
                      StatTile(label: tr('Low stock items'), value: '${d.lowStock}', icon: Icons.inventory_rounded,
                          color: d.lowStock > 0 ? ZkColors.amber : null, onTap: () => shell.go('inventory')),
                    if (app.can(Perm.warrantyManage))
                      StatTile(label: tr('Warranties ending in 15 days'), value: '${d.warrantyReminders}', icon: Icons.verified_user_rounded, onTap: () => shell.go('warranty')),
                    StatTile(label: tr('Service due this week'), value: '${d.maintenanceDue}', icon: Icons.miscellaneous_services_rounded, onTap: () => shell.go('warranty')),
                  ]),
                  if (d.availableCash != null) ...[
                    SectionTitle(tr('Money')),
                    grid([
                      StatTile(label: tr('Expenses today'), value: money(d.expensesToday), icon: Icons.north_east_rounded, color: ZkColors.red, onTap: () => shell.go('accounts')),
                      StatTile(label: tr('Customers owe you'), value: money(d.outstanding), icon: Icons.pending_rounded, color: ZkColors.amber, onTap: () => shell.go('invoices')),
                      StatTile(label: tr('Cash + bank + wallets'), value: money(d.availableCash), icon: Icons.account_balance_wallet_rounded, color: ZkColors.blue, onTap: () => shell.go('accounts')),
                      StatTile(label: tr('Profit this month'), value: money(d.monthProfit), icon: Icons.trending_up_rounded,
                          color: (d.monthProfit ?? 0) < 0 ? ZkColors.red : ZkColors.green, onTap: () => shell.go('reports')),
                    ]),
                  ],
                  SectionTitle(tr('Next bookings')),
                  Raised(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: d.nextBookings.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(tr('No bookings in the next 7 days'), style: TextStyle(color: z.sub)))
                        : Column(children: [
                            for (final b in d.nextBookings)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Tile3D(Icons.schedule_rounded, [Color(0xFF4FA8FF), Color(0xFF2962FF)], size: 40),
                                title: Text('${b['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text([
                                  (b['start_at'] as String).replaceFirst('T', '  '),
                                  b['customer_name'], b['technician_name'],
                                ].whereType<String>().join(' · ')),
                              ),
                          ]),
                  ),
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _headStat(String label, String value, VoidCallback onTap) => Expanded(
        child: Material(
          color: Colors.white.withValues(alpha: .18),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                ),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 12)),
              ]),
            ),
          ),
        ),
      );
}

class _QuickActions extends StatelessWidget {
  final VoidCallback onDone;
  const _QuickActions({required this.onDone});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    var n = 0;
    Widget b(String text, IconData icon, Future<void> Function() go) => SizedBox(
          width: 86,
          child: ActionTile(icon, text, ZkColors.tile(n++), onTap: app.readOnly
              ? null
              : () async {
                  await go();
                  onDone();
                }),
        );
    final tiles = [
      if (app.can(Perm.jobsCreate)) b(tr('New job'), Icons.add_task_rounded, () => openNewJob(context)),
      if (app.can(Perm.customersCreate)) b(tr('New customer'), Icons.person_add_rounded, () => openCustomerForm(context)),
      if (app.can(Perm.paymentsReceive)) b(tr('Payment received'), Icons.payments_rounded, () => receivePaymentDialog(context)),
      if (app.can(Perm.expensesCreate)) b(tr('Expense'), Icons.money_off_rounded, () => expenseDialog(context)),
      if (app.can(Perm.quotationsManage)) b(tr('Quotation'), Icons.request_quote_rounded, () => openQuotationForm(context)),
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();
    return Raised(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      child: Wrap(alignment: WrapAlignment.spaceAround, runSpacing: 12, children: tiles),
    );
  }
}
