import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/permissions.dart';
import '../l10n/strings.dart';
import 'app_state.dart';
import 'kit.dart';
import 'theme.dart';
import 'screens/accounts_screen.dart';
import 'screens/backup_screen.dart';
import 'screens/bookings_screen.dart';
import 'screens/customers_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/inventory_screen.dart';
import 'screens/invoices_screen.dart';
import 'screens/jobs_screen.dart';
import 'screens/market_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/quotations_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/staff_screen.dart';
import 'screens/suppliers_screen.dart';
import 'screens/warranty_screen.dart';

class NavItem {
  final String id;
  final String label;
  final IconData icon;
  final String? perm;
  final bool businessOnly;
  final Widget Function() build;
  const NavItem(this.id, this.label, this.icon, this.perm, this.build, {this.businessOnly = false});
}

final navItems = <NavItem>[
  NavItem('home', 'Home', Icons.dashboard, null, () => const DashboardScreen()),
  NavItem('customers', 'Customers', Icons.people, Perm.customersView, () => const CustomersScreen()),
  NavItem('jobs', 'Jobs', Icons.build, Perm.jobsView, () => const JobsScreen()),
  NavItem('bookings', 'Bookings', Icons.calendar_month, Perm.jobsView, () => const BookingsScreen()),
  NavItem('market', 'Online orders', Icons.storefront, Perm.jobsView, () => const MarketScreen()),
  NavItem('quotations', 'Quotations', Icons.request_quote, Perm.quotationsView, () => const QuotationsScreen()),
  NavItem('invoices', 'Invoices', Icons.receipt_long, Perm.invoicesView, () => const InvoicesScreen()),
  NavItem('accounts', 'Khata / Accounts', Icons.account_balance_wallet, Perm.financeView, () => const AccountsScreen()),
  NavItem('inventory', 'Stock', Icons.inventory_2, Perm.inventoryView, () => const InventoryScreen()),
  NavItem('suppliers', 'Suppliers', Icons.local_shipping, Perm.suppliersView, () => const SuppliersScreen()),
  NavItem('staff', 'Staff', Icons.badge, Perm.staffView, () => const StaffScreen(), businessOnly: true),
  NavItem('warranty', 'Warranty', Icons.verified_user, Perm.warrantyManage, () => const WarrantyScreen()),
  NavItem('reports', 'Reports', Icons.bar_chart, Perm.reportsView, () => const ReportsScreen()),
  NavItem('messages', 'WhatsApp messages', Icons.chat, Perm.customersView, () => const MessagesScreen()),
  NavItem('backup', 'Backup & Restore', Icons.backup, Perm.backup, () => const BackupScreen()),
  NavItem('settings', 'Settings', Icons.settings, null, () => const SettingsScreen()),
];

/// Lets any screen switch the main section (e.g. dashboard tiles).
class ShellController extends ChangeNotifier {
  String current = 'home';
  /// Goes up when something was added from the menu, so the open screen loads again.
  int version = 0;
  void reload() {
    version++;
    notifyListeners();
  }

  void go(String id) {
    current = id;
    notifyListeners();
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final ctl = ShellController();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final items = navItems.where((n) => (n.perm == null || app.can(n.perm!)) && !(n.businessOnly && app.individual)).toList();
    if (!items.any((n) => n.id == ctl.current)) ctl.current = 'home';
    final wide = MediaQuery.sizeOf(context).width >= 900;

    // Built inside the listener below, so switching sections shows the new screen.
    Widget bodyNow() {
      var idx = items.indexWhere((n) => n.id == ctl.current);
      if (idx < 0) idx = 0;
      final banner = app.license != null && (app.license!.readOnly || app.license!.showWarning);
      return Column(children: [
        if (banner) _LicenseBanner(onOpen: () => ctl.go('settings')),
        Expanded(
            child: MediaQuery.removePadding(
                context: context,
                removeTop: banner, // the banner already covers the status bar
                child: KeyedSubtree(key: ValueKey('${items[idx].id}-${app.lang}-${ctl.version}'), child: items[idx].build()))),
      ]);
    }

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyL, control: true): app.lock,
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => _newJob(context),
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => ctl.go('customers'),
      const SingleActivator(LogicalKeyboardKey.keyI, control: true): () => ctl.go('invoices'),
      const SingleActivator(LogicalKeyboardKey.keyB, control: true): () => ctl.go('backup'),
      for (var i = 0; i < items.length && i < 9; i++)
        SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), control: true): () => ctl.go(items[i].id),
    };

    return ChangeNotifierProvider.value(
      value: ctl,
      child: CallbackShortcuts(
        bindings: shortcuts,
        child: Focus(
          autofocus: true,
          child: ListenableBuilder(
            listenable: ctl,
            builder: (context, _) => wide
                ? Scaffold(
                    body: Row(children: [
                      _Sidebar(items: items, current: ctl.current, onTap: ctl.go),

                      Expanded(child: bodyNow()),
                    ]),
                  )
                : Scaffold(
                    body: bodyNow(),
                    bottomNavigationBar: _bottomBar(context, app, items),
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _newJob(BuildContext context) async {
    await openNewJob(context);
    if (mounted) ctl.reload();
  }

  /// Phone: Home, Jobs, a big "+" for a new job, Customers, and More.
  Widget _bottomBar(BuildContext context, AppState app, List<NavItem> items) {
    final quick = [
      for (final id in ['home', 'jobs', 'customers', 'invoices'])
        ...items.where((n) => n.id == id),
    ].take(3).toList();
    final entries = [
      for (final n in quick) NavEntry(_roundIcon(n.icon), tr(n.label)),
      NavEntry(Icons.grid_view_rounded, tr('More'), badge: app.marketWaiting),
    ];
    var i = quick.indexWhere((n) => n.id == ctl.current);
    if (i < 0) i = quick.length;
    final canPlus = app.can(Perm.jobsCreate);
    return ZkBottomNav(
      items: entries,
      current: i,
      plusLabel: tr('New job'),
      onPlus: canPlus ? () => _newJob(context) : null,
      onTap: (x) => x < quick.length ? ctl.go(quick[x].id) : _more(context, app, items),
    );
  }

  void _more(BuildContext context, AppState app, List<NavItem> items) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) {
        final z = ZkColors.of(c);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Initials(app.businessName, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(app.businessName, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: z.ink, fontWeight: FontWeight.w800, fontSize: 17)),
                    Text('${app.session?.userName ?? ''} · ${label(roleLabels, app.session?.roleCode)}',
                        style: TextStyle(color: z.sub, fontSize: 13)),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              for (final (g, (name, ids)) in _menuGroups.indexed)
                if (items.any((n) => ids.contains(n.id))) ...[
                  if (g > 0) Divider(height: 20, color: z.line),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
                    child: Text(tr(name), style: TextStyle(color: z.sub, fontSize: 13.5, fontWeight: FontWeight.w700)),
                  ),
                  LayoutBuilder(builder: (c, box) {
                    final cols = box.maxWidth > 520 ? 6 : 4;
                    return Wrap(children: [
                      for (final n in items.where((n) => ids.contains(n.id)))
                        SizedBox(
                          width: box.maxWidth / cols - .01,
                          child: ActionTile(_roundIcon(n.icon), tr(n.label), ZkColors.tile(_tileOf[n.id] ?? 0), size: 48,
                              badge: n.id == 'market' ? app.marketWaiting : 0, onTap: () {
                            Navigator.pop(c);
                            ctl.go(n.id);
                          }),
                        ),
                    ]);
                  }),
                ],
              const SizedBox(height: 10),
              Row(children: [
                IconButton.filledTonal(
                  tooltip: tr('Switch language'),
                  onPressed: () => app.setLanguage(app.lang == 'ur' ? 'en' : 'ur'),
                  icon: const Icon(Icons.translate_rounded),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: tr('Light / dark'),
                  onPressed: () => app.setTheme(app.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark),
                  icon: const Icon(Icons.brightness_6_rounded),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: tr('Lock (Ctrl+L)'),
                  onPressed: () {
                    Navigator.pop(c);
                    app.lock();
                  },
                  icon: const Icon(Icons.lock_rounded),
                ),
                const Spacer(),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: ZkColors.red),
                  onPressed: () {
                    Navigator.pop(c);
                    app.logout();
                  },
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(tr('Log out')),
                ),
              ]),
            ]),
          ),
        );
      },
    );
  }
}

/// The More menu, grouped the way a karigar thinks about the shop.
const _menuGroups = <(String, List<String>)>[
  ('Work', ['jobs', 'customers', 'bookings', 'quotations', 'warranty', 'market']),
  ('Money', ['invoices', 'accounts', 'reports']),
  ('Shop', ['inventory', 'suppliers', 'staff', 'messages', 'backup', 'settings']),
];
const _tileOf = {
  'jobs': 0, 'customers': 1, 'bookings': 3, 'quotations': 4, 'warranty': 5, 'market': 6,
  'invoices': 2, 'accounts': 6, 'reports': 1, 'inventory': 0, 'suppliers': 5, 'staff': 4, 'messages': 2, 'backup': 1, 'settings': 7,
};

/// The rounded version of a menu icon, for the softer new look.
IconData _roundIcon(IconData i) => _round[i] ?? i;
final _round = <IconData, IconData>{
  Icons.dashboard: Icons.space_dashboard_rounded,
  Icons.people: Icons.people_alt_rounded,
  Icons.build: Icons.build_rounded,
  Icons.calendar_month: Icons.calendar_month_rounded,
  Icons.storefront: Icons.storefront_rounded,
  Icons.request_quote: Icons.request_quote_rounded,
  Icons.receipt_long: Icons.receipt_long_rounded,
  Icons.account_balance_wallet: Icons.account_balance_wallet_rounded,
  Icons.inventory_2: Icons.inventory_2_rounded,
  Icons.local_shipping: Icons.local_shipping_rounded,
  Icons.badge: Icons.badge_rounded,
  Icons.verified_user: Icons.verified_user_rounded,
  Icons.bar_chart: Icons.bar_chart_rounded,
  Icons.chat: Icons.chat_rounded,
  Icons.backup: Icons.backup_rounded,
  Icons.settings: Icons.settings_rounded,
};

class _Sidebar extends StatelessWidget {
  final List<NavItem> items;
  final String current;
  final ValueChanged<String> onTap;
  const _Sidebar({required this.items, required this.current, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    return SizedBox(
      width: 260,
      child: Material(
        color: z.card,
        child: SafeArea(
          child: Column(children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
              decoration: BoxDecoration(
                gradient: ZkColors.grad,
                borderRadius: BorderRadius.circular(22),
                
              ),
              child: Row(children: [
                const Icon(Icons.handyman_rounded, color: Colors.white, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(app.businessName, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                    Text('${app.session?.userName ?? ''} · ${label(roleLabels, app.session?.roleCode)}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .88), fontSize: 12.5)),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
                for (final n in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Material(
                      color: n.id == current ? ZkColors.orange.withValues(alpha: .12) : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => onTap(n.id),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7.5),
                          child: Row(children: [
                            Icon(_roundIcon(n.icon), size: 22, color: n.id == current ? ZkColors.orange : z.sub),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(tr(n.label), maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: n.id == current ? ZkColors.orange : z.ink,
                                      fontWeight: n.id == current ? FontWeight.w800 : FontWeight.w600)),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            Divider(height: 1, color: z.line),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(children: [
                IconButton(
                  tooltip: tr('Switch language'),
                  onPressed: () => app.setLanguage(app.lang == 'ur' ? 'en' : 'ur'),
                  icon: const Icon(Icons.translate_rounded),
                ),
                IconButton(
                  tooltip: tr('Light / dark'),
                  onPressed: () => app.setTheme(app.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark),
                  icon: const Icon(Icons.brightness_6_rounded),
                ),
                IconButton(tooltip: tr('Lock (Ctrl+L)'), onPressed: app.lock, icon: const Icon(Icons.lock_rounded)),
                const Spacer(),
                IconButton(tooltip: tr('Log out'), onPressed: app.logout, icon: const Icon(Icons.logout_rounded)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _LicenseBanner extends StatelessWidget {
  final VoidCallback onOpen;
  const _LicenseBanner({required this.onOpen});
  @override
  Widget build(BuildContext context) {
    final l = context.watch<AppState>().license!;
    final ro = l.readOnly;
    final col = ro ? ZkColors.red : ZkColors.amber2;
    final z = ZkColors.of(context);
    return Material(
      color: Color.alphaBlend(col.withValues(alpha: .14), z.card),
      child: SafeArea(
        bottom: false,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(children: [
              Icon(ro ? Icons.lock_clock_rounded : Icons.info_rounded, color: col, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ro ? '${tr('Read-only mode')}: ${tr(l.message)}' : tr(l.message), maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: z.ink, fontSize: 13.5, fontWeight: FontWeight.w700)),
                  if (ro)
                    Text(tr('Your data is safe. You can view, print, export and back up.'), maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: z.sub, fontSize: 12.5)),
                ]),
              ),
              const SizedBox(width: 8),
              Text(tr('Activate / renew'), style: TextStyle(color: col, fontSize: 13, fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      ),
    );
  }
}

ShellController shellOf(BuildContext c) => c.read<ShellController>();
