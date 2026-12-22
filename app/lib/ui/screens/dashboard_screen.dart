import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/clock.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/dashboard_service.dart';
import '../../services/job_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';
import '../shell.dart';
import 'accounts_screen.dart';
import 'customers_screen.dart';
import 'invoices_screen.dart';
import 'jobs_screen.dart';
import 'quotations_screen.dart';
import 'search_screen.dart';

typedef _Home = (DashboardData, List<Map<String, Object?>>);

/// The first screen: today's money, one-tap actions, what needs attention and today's jobs.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int token = 0;
  void refresh() {
    if (mounted) setState(() => token++);
  }

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? tr('Good morning') : h < 17 ? tr('Good afternoon') : tr('Good evening');
  }

  Future<_Home> _load(AppState app) async {
    final d = await app.s.dashboard.load();
    if (!app.can(Perm.jobsView)) return (d, const <Map<String, Object?>>[]);
    final late_ = await app.s.jobs.list(filter: 'overdue');
    final today = await app.s.jobs.list(filter: 'today');
    final seen = <Object?>{};
    return (d, [
      for (final j in [...late_, ...today])
        if (JobStatus.open.contains(j['status']) && seen.add(j['id'])) j,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async => refresh(),
        child: AsyncView<_Home>(
          reloadToken: token,
          load: () => _load(app),
          builder: (c, data) {
            final (d, jobs) = data;
            final wide = MediaQuery.sizeOf(context).width >= 1100;
            final left = [_QuickActions(onDone: refresh), ..._attention(app, d), ..._today(app, d, jobs)];
            final right = [if (d.week != null) ..._money(d), ..._bookings(d)];
            Widget col(List<Widget> x) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: x);
            return ListView(padding: EdgeInsets.zero, children: [
              _header(app, d),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                child: wide
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(flex: 3, child: col(left)),
                        const SizedBox(width: 18),
                        Expanded(flex: 2, child: col(right)),
                      ])
                    : col([...left, ...right]),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _header(AppState app, DashboardData d) {
    final shell = shellOf(context);
    final soft = TextStyle(color: Colors.white.withValues(alpha: .94), fontWeight: FontWeight.w600, fontSize: 14);
    Widget line(String label, int? v, String go) => InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => shell.go(go),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: soft.copyWith(fontSize: 13)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(money(v), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        );
    return GradHeader(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_greeting()}${L10n.isUrdu ? '،' : ','} ${app.session?.userName ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: soft),
              Text(app.businessName, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
            ]),
          ),
          IconButton(tooltip: tr('Refresh'), onPressed: refresh, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
        ]),
        const SizedBox(height: 10),
        if (d.receivedToday != null) ...[
          Text(tr('Received today'), style: soft),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(money(d.receivedToday), style: const TextStyle(color: Colors.white, fontSize: 34, height: 1.2, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: line(tr('Customers owe you'), d.outstanding, 'invoices')),
            Container(width: 1, height: 34, margin: const EdgeInsets.symmetric(horizontal: 14), color: Colors.white.withValues(alpha: .4)),
            Expanded(child: line(tr('Expenses today'), d.expensesToday, 'accounts')),
          ]),
        ] else ...[
          Text(tr("Today's jobs"), style: soft),
          Text('${d.todaysJobs}', style: const TextStyle(color: Colors.white, fontSize: 34, height: 1.2, fontWeight: FontWeight.w800)),
        ],
        const SizedBox(height: 14),
        Semantics(
          button: true,
          child: Material(
            color: ZkColors.of(context).card,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                await openPage(context, const SearchScreen());
                refresh();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(children: [
                  const Icon(Icons.search_rounded, color: ZkColors.orange),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(tr('Search customer, job or bill'), maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ZkColors.of(context).sub, fontSize: 15))),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  /// Only things that are waiting for the owner. Nothing shows when there is nothing to do.
  List<Widget> _attention(AppState app, DashboardData d) {
    final shell = shellOf(context);
    final items = [
      if (app.marketWaiting > 0) (Icons.storefront_rounded, ZkColors.orange, app.marketWaiting, tr('Online orders waiting'), 'market'),
      if (d.overdueJobs > 0) (Icons.alarm_rounded, ZkColors.red, d.overdueJobs, tr('Overdue jobs'), 'jobs'),
      if (d.lowStock > 0 && app.can(Perm.inventoryView)) (Icons.inventory_2_rounded, ZkColors.amber2, d.lowStock, tr('Low stock items'), 'inventory'),
      if (d.maintenanceDue > 0) (Icons.build_circle_rounded, ZkColors.blue, d.maintenanceDue, tr('Service due this week'), 'warranty'),
      if (d.warrantyReminders > 0 && app.can(Perm.warrantyManage))
        (Icons.verified_user_rounded, ZkColors.green2, d.warrantyReminders, tr('Warranties ending in 15 days'), 'warranty'),
    ];
    if (items.isEmpty) return const [];
    return [
      SectionTitle(tr('Needs attention')),
      Raised(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final (icon, color, n, text, go) in items)
            InkWell(
              onTap: () => shell.go(go),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Row(children: [
                  SoftIcon(icon, color: color, size: 38),
                  const SizedBox(width: 12),
                  Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text('$n', style: TextStyle(color: ZkColors.tone(context, color), fontSize: 18, fontWeight: FontWeight.w800)),
                  Icon(Icons.chevron_right_rounded, color: ZkColors.of(context).sub),
                ]),
              ),
            ),
        ]),
      ),
    ];
  }

  List<Widget> _today(AppState app, DashboardData d, List<Map<String, Object?>> jobs) {
    if (!app.can(Perm.jobsView)) return const [];
    final today = app.s.ctx.clock.today();
    return [
      SectionTitle(tr("Today's work"), action: tr('All jobs'), onAction: () => shellOf(context).go('jobs')),
      Row(children: [
        for (final (i, (label, n, color, go)) in [
          (tr('Open jobs'), d.pendingJobs, ZkColors.orange, 'jobs'),
          (tr('Completed today'), d.completedToday, ZkColors.green2, 'jobs'),
          (tr('Bookings, 7 days'), d.upcomingBookings, ZkColors.blue, 'bookings'),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Raised(
              onTap: () => shellOf(context).go(go),
              radius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Column(children: [
                Text('$n', style: TextStyle(color: ZkColors.tone(context, color), fontSize: 20, fontWeight: FontWeight.w800)),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, maxLines: 1, style: TextStyle(color: ZkColors.of(context).sub, fontSize: 12.5))),
              ]),
            ),
          ),
        ],
      ]),
      const SizedBox(height: 6),
      if (jobs.isEmpty)
        Raised(
          child: Row(children: [
            const SoftIcon(Icons.task_alt_rounded, color: ZkColors.green2),
            const SizedBox(width: 12),
            Expanded(child: Text(tr('No work is due today.'), style: TextStyle(color: ZkColors.of(context).sub))),
          ]),
        ),
      for (final j in jobs.take(6))
        JobCard(j, today: today, onTap: () async {
          await openPage(context, JobDetail(id: j['id'] as String));
          refresh();
        }),
    ];
  }

  List<Widget> _money(DashboardData d) {
    final shell = shellOf(context);
    final z = ZkColors.of(context);
    Widget fig(String label, int? v, String go, [Color? color]) => Raised(
          onTap: () => shell.go(go),
          padding: const EdgeInsets.all(14),
          radius: 18,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: z.sub, fontSize: 13.5)),
            const SizedBox(height: 2),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(money(v), style: TextStyle(color: color == null ? z.ink : ZkColors.tone(context, color), fontSize: 19, fontWeight: FontWeight.w800))),
          ]),
        );
    return [
      SectionTitle(tr('Money'), action: tr('Khata / Accounts'), onAction: () => shell.go('accounts')),
      Raised(child: _WeekChart(d.week!)),
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: fig(tr('Cash + bank + wallets'), d.availableCash, 'accounts')),
        const SizedBox(width: 10),
        Expanded(child: fig(tr('Profit this month'), d.monthProfit, 'reports', (d.monthProfit ?? 0) < 0 ? ZkColors.red : ZkColors.green2)),
      ]),
    ];
  }

  List<Widget> _bookings(DashboardData d) {
    final z = ZkColors.of(context);
    return [
      SectionTitle(tr('Next bookings'), action: tr('Bookings'), onAction: () => shellOf(context).go('bookings')),
      if (d.nextBookings.isEmpty)
        Raised(child: Text(tr('No bookings in the next 7 days'), style: TextStyle(color: z.sub)))
      else
        for (final b in d.nextBookings)
          RowCard(
            dense: true,
            onTap: () => shellOf(context).go('bookings'),
            leading: const SoftIcon(Icons.event_rounded, color: ZkColors.blue, size: 40),
            title: Text('${b['title']}'),
            subtitle: Text([
              niceDate(b['start_at']),
              [b['customer_name'], b['technician_name']].whereType<String>().join(' · '),
            ].where((e) => e.isNotEmpty).join('\n')),
          ),
    ];
  }
}

/// Money received on each of the last 7 days, as bars.
class _WeekChart extends StatelessWidget {
  final List<(String, int)> days;
  const _WeekChart(this.days);
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final max = days.fold<int>(0, (m, d) => d.$2 > m ? d.$2 : m);
    final total = days.fold<int>(0, (m, d) => m + d.$2);
    const names = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(tr('Received in the last 7 days'), style: TextStyle(color: z.sub, fontSize: 13.5))),
        const SizedBox(width: 8),
        Text(money(total), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ]),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < days.length; i++)
          Expanded(
            child: Tooltip(
              message: '${niceDate(days[i].$1)}: ${money(days[i].$2)}',
              child: Column(children: [
                Container(
                  height: max == 0 || days[i].$2 == 0 ? 4 : 8 + 72.0 * days[i].$2 / max,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: days[i].$2 == 0 ? z.fieldLine : ZkColors.orange.withValues(alpha: i == days.length - 1 ? 1 : .5),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(6), bottom: Radius.circular(2)),
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(tr(names[parseDateKey(days[i].$1).weekday % 7]), maxLines: 1,
                      style: TextStyle(
                          fontSize: 12, color: i == days.length - 1 ? z.ink : z.sub,
                          fontWeight: i == days.length - 1 ? FontWeight.w800 : FontWeight.w600)),
                ),
              ]),
            ),
          ),
      ]),
    ]);
  }
}

class _QuickActions extends StatelessWidget {
  final VoidCallback onDone;
  const _QuickActions({required this.onDone});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final shell = shellOf(context);
    // Name, icon, action, and whether it adds data (off in read-only mode).
    final acts = <(String, IconData, Future<void> Function(), bool)>[
      if (app.can(Perm.jobsCreate)) (tr('New job'), Icons.add_task_rounded, () => openNewJob(context), true),
      if (app.can(Perm.customersCreate)) (tr('New customer'), Icons.person_add_rounded, () => openCustomerForm(context), true),
      if (app.can(Perm.paymentsReceive)) (tr('Payment received'), Icons.payments_rounded, () => receivePaymentDialog(context), true),
      if (app.can(Perm.expensesCreate)) (tr('Expense'), Icons.money_off_rounded, () => expenseDialog(context), true),
      if (app.can(Perm.invoicesCreate))
        (tr('New bill'), Icons.receipt_long_rounded, () async {
          final id = await openInvoiceForm(context);
          if (id != null && context.mounted) await openPage(context, InvoiceDetail(id: id));
        }, true),
      if (app.can(Perm.quotationsManage)) (tr('Quotation'), Icons.request_quote_rounded, () => openQuotationForm(context), true),
      if (app.can(Perm.jobsView)) (tr('Bookings'), Icons.calendar_month_rounded, () async => shell.go('bookings'), false),
      if (app.can(Perm.inventoryView)) (tr('Stock'), Icons.inventory_2_rounded, () async => shell.go('inventory'), false),
    ];
    if (acts.isEmpty) return const SizedBox.shrink();
    return Raised(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
      child: LayoutBuilder(builder: (c, box) {
        final cols = box.maxWidth >= 640 ? 8 : 4;
        return Wrap(runSpacing: 6, children: [
          for (var i = 0; i < acts.length; i++)
            SizedBox(
              width: box.maxWidth / cols - .01,
              child: ActionTile(acts[i].$2, acts[i].$1, ZkColors.tile(i), size: 52, onTap: app.readOnly && acts[i].$4
                  ? null
                  : () async {
                      await acts[i].$3();
                      onDone();
                    }),
            ),
        ]);
      }),
    );
  }
}
