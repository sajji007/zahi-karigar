import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/permissions.dart';
import '../l10n/strings.dart';
import 'app_state.dart';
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
    final idx = items.indexWhere((n) => n.id == ctl.current);

    final body = Column(children: [
      if (app.license != null && (app.license!.readOnly || app.license!.showWarning)) _LicenseBanner(onOpen: () => ctl.go('settings')),
      Expanded(child: KeyedSubtree(key: ValueKey('${ctl.current}-${app.lang}'), child: items[idx].build())),
    ]);

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyL, control: true): app.lock,
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => openNewJob(context),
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
                      const VerticalDivider(width: 1),
                      Expanded(child: body),
                    ]),
                  )
                : Scaffold(
                    drawer: Drawer(child: _Sidebar(items: items, current: ctl.current, onTap: (id) {
                      Navigator.pop(context);
                      ctl.go(id);
                    })),
                    body: body,
                    bottomNavigationBar: _bottomBar(items),
                  ),
          ),
        ),
      ),
    );
  }

  Widget? _bottomBar(List<NavItem> items) {
    final quick = items.where((n) => ['home', 'jobs', 'customers', 'invoices'].contains(n.id)).toList();
    if (quick.length < 2) return null;
    final i = quick.indexWhere((n) => n.id == ctl.current);
    return NavigationBar(
      selectedIndex: i < 0 ? 0 : i,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      onDestinationSelected: (x) => ctl.go(quick[x].id),
      destinations: [for (final n in quick) NavigationDestination(icon: Icon(n.icon), label: tr(n.label))],
    );
  }
}

class _Sidebar extends StatelessWidget {
  final List<NavItem> items;
  final String current;
  final ValueChanged<String> onTap;
  const _Sidebar({required this.items, required this.current, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 250,
      child: Material(
        color: Theme.of(context).brightness == Brightness.dark ? null : const Color(0xFFF2F6FC),
        child: SafeArea(
          child: Column(children: [
            Container(
              width: double.infinity,
              color: cs.primary,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(app.businessName, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: cs.onPrimary, fontSize: 18, fontWeight: FontWeight.bold)),
                Text('${app.session?.userName ?? ''} · ${label(roleLabels, app.session?.roleCode)}',
                    style: TextStyle(color: cs.onPrimary.withValues(alpha: 0.85))),
              ]),
            ),
            Expanded(
              child: ListView(children: [
                for (final n in items)
                  ListTile(
                    leading: Icon(n.icon),
                    title: Text(tr(n.label)),
                    selected: n.id == current,
                    selectedTileColor: cs.primary.withValues(alpha: 0.1),
                    onTap: () => onTap(n.id),
                    dense: true,
                  ),
              ]),
            ),
            const Divider(height: 1),
            Row(children: [
              IconButton(
                tooltip: tr('Switch language'),
                onPressed: () => app.setLanguage(app.lang == 'ur' ? 'en' : 'ur'),
                icon: const Icon(Icons.translate),
              ),
              IconButton(
                tooltip: tr('Light / dark'),
                onPressed: () => app.setTheme(app.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark),
                icon: const Icon(Icons.brightness_6),
              ),
              IconButton(tooltip: tr('Lock (Ctrl+L)'), onPressed: app.lock, icon: const Icon(Icons.lock)),
              const Spacer(),
              IconButton(tooltip: tr('Log out'), onPressed: app.logout, icon: const Icon(Icons.logout)),
            ]),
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
    return MaterialBanner(
      backgroundColor: ro ? Colors.red.shade50 : Colors.orange.shade50,
      leading: Icon(ro ? Icons.lock_clock : Icons.warning_amber, color: ro ? Colors.red : Colors.orange),
      content: Text(ro
          ? '${tr('Read-only mode')}: ${tr(l.message)} ${tr('Your data is safe. You can view, print, export and back up.')}'
          : '${tr(l.message)}${l.daysLeft != null ? ' (${l.daysLeft} ${tr('days left')})' : ''}',
          maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black87)),
      forceActionsBelow: MediaQuery.sizeOf(context).width < 700,
      actions: [TextButton(onPressed: onOpen, child: Text(tr('Activate / renew')))],
    );
  }
}

ShellController shellOf(BuildContext c) => c.read<ShellController>();
