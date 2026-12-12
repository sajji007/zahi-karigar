import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/dashboard_service.dart';
import '../app_state.dart';
import '../common.dart';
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

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final shell = shellOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(app.businessName),
        actions: [IconButton(tooltip: tr('Refresh'), onPressed: refresh, icon: const Icon(Icons.refresh))],
      ),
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
                    crossAxisCount: cols, mainAxisExtent: tileH, mainAxisSpacing: 4, crossAxisSpacing: 8),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: tiles);
            return ListView(padding: const EdgeInsets.all(12), children: [
              _QuickActions(onDone: refresh),
              const Gap(),
              Text(tr('Work'), style: Theme.of(context).textTheme.titleMedium),
              grid([
                StatTile(label: tr("Today's jobs"), value: '${d.todaysJobs}', icon: Icons.today, onTap: () => shell.go('jobs')),
                StatTile(label: tr('Pending jobs'), value: '${d.pendingJobs}', icon: Icons.pending_actions, onTap: () => shell.go('jobs')),
                StatTile(label: tr('Completed today'), value: '${d.completedToday}', icon: Icons.task_alt, color: Colors.green, onTap: () => shell.go('jobs')),
                StatTile(label: tr('Overdue jobs'), value: '${d.overdueJobs}', icon: Icons.warning_amber,
                    color: d.overdueJobs > 0 ? Colors.red : null, onTap: () => shell.go('jobs')),
                StatTile(label: tr('Upcoming bookings (7 days)'), value: '${d.upcomingBookings}', icon: Icons.event, onTap: () => shell.go('bookings')),
                if (app.can(Perm.inventoryView))
                  StatTile(label: tr('Low stock items'), value: '${d.lowStock}', icon: Icons.inventory,
                      color: d.lowStock > 0 ? Colors.orange : null, onTap: () => shell.go('inventory')),
                if (app.can(Perm.warrantyManage))
                  StatTile(label: tr('Warranties ending in 15 days'), value: '${d.warrantyReminders}', icon: Icons.verified_user, onTap: () => shell.go('warranty')),
                StatTile(label: tr('Service due this week'), value: '${d.maintenanceDue}', icon: Icons.miscellaneous_services, onTap: () => shell.go('warranty')),
              ]),
              if (d.availableCash != null) ...[
                const Gap(),
                Text(tr('Money'), style: Theme.of(context).textTheme.titleMedium),
                grid([
                  StatTile(label: tr('Received today'), value: money(d.receivedToday), icon: Icons.south_west, color: Colors.green, onTap: () => shell.go('accounts')),
                  StatTile(label: tr('Expenses today'), value: money(d.expensesToday), icon: Icons.north_east, color: Colors.red, onTap: () => shell.go('accounts')),
                  StatTile(label: tr('Customers owe you'), value: money(d.outstanding), icon: Icons.pending, onTap: () => shell.go('invoices')),
                  StatTile(label: tr('Cash + bank + wallets'), value: money(d.availableCash), icon: Icons.account_balance_wallet, onTap: () => shell.go('accounts')),
                  StatTile(label: tr('Profit this month'), value: money(d.monthProfit), icon: Icons.trending_up,
                      color: (d.monthProfit ?? 0) < 0 ? Colors.red : Colors.green, onTap: () => shell.go('reports')),
                ]),
              ],
              const Gap(),
              SectionCard(
                title: tr('Next bookings'),
                children: d.nextBookings.isEmpty
                    ? [Text(tr('No bookings in the next 7 days'))]
                    : [
                        for (final b in d.nextBookings)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.schedule),
                            title: Text('${b['title']}'),
                            subtitle: Text([
                              (b['start_at'] as String).replaceFirst('T', '  '),
                              b['customer_name'], b['technician_name'],
                            ].whereType<String>().join(' · ')),
                          ),
                      ],
              ),
            ]);
          },
        ),
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  final VoidCallback onDone;
  const _QuickActions({required this.onDone});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    Widget b(String text, IconData icon, Future<void> Function() go) => FilledButton.tonalIcon(
          onPressed: app.readOnly ? null : () async {
            await go();
            onDone();
          },
          icon: Icon(icon),
          label: Text(text),
        );
    return Wrap(spacing: 8, runSpacing: 8, children: [
      if (app.can(Perm.jobsCreate)) b(tr('New job'), Icons.add_task, () => openNewJob(context)),
      if (app.can(Perm.customersCreate)) b(tr('New customer'), Icons.person_add, () => openCustomerForm(context)),
      if (app.can(Perm.paymentsReceive)) b(tr('Payment received'), Icons.payments, () => receivePaymentDialog(context)),
      if (app.can(Perm.expensesCreate)) b(tr('Expense'), Icons.money_off, () => expenseDialog(context)),
      if (app.can(Perm.quotationsManage)) b(tr('Quotation'), Icons.request_quote, () => openQuotationForm(context)),
    ]);
  }
}
