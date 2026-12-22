import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../data/database.dart';
import '../../l10n/strings.dart';
import '../../platform/platform.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import 'reports_screen.dart';

/// Readable names for permissions in the role editor.
const permLabels = <String, String>{
  Perm.customersView: 'See customers', Perm.customersCreate: 'Add customers', Perm.customersEdit: 'Edit customers',
  Perm.customersArchive: 'Archive / delete customers',
  Perm.jobsView: 'See jobs', Perm.jobsCreate: 'Create jobs', Perm.jobsEdit: 'Edit jobs', Perm.jobsCancel: 'Cancel jobs',
  Perm.jobsAssign: 'Assign technicians', Perm.jobsViewOthers: "See other technicians' jobs",
  Perm.quotationsView: 'See quotations', Perm.quotationsManage: 'Make quotations', Perm.quotationsApprove: 'Approve / reject quotations',
  Perm.invoicesView: 'See invoices', Perm.invoicesCreate: 'Make invoices', Perm.invoicesVoid: 'Void invoices',
  Perm.paymentsReceive: 'Receive payments', Perm.paymentsRefund: 'Give refunds', Perm.paymentsVoid: 'Void payments',
  Perm.financeView: 'See khata / accounts', Perm.financeManage: 'Manage accounts and transfers', Perm.expensesCreate: 'Add expenses',
  Perm.dailyClose: 'Close the day', Perm.backdatedEntry: 'Enter past dates',
  Perm.inventoryView: 'See stock', Perm.inventoryManage: 'Manage stock items', Perm.inventoryAdjust: 'Adjust stock',
  Perm.inventoryAllowNegative: 'Allow stock below zero', Perm.viewCostPrices: 'See cost prices',
  Perm.suppliersView: 'See suppliers', Perm.suppliersManage: 'Manage suppliers', Perm.purchasesManage: 'Purchases and supplier payments',
  Perm.staffView: 'See staff', Perm.staffManage: 'Manage staff', Perm.payrollManage: 'Salary and advances', Perm.attendanceMark: 'Mark attendance',
  Perm.usersManage: 'Manage users', Perm.rolesManage: 'Manage roles',
  Perm.warrantyManage: 'Warranty and service history', Perm.bookingsManage: 'Manage bookings',
  Perm.reportsView: 'See reports', Perm.reportsFinancial: 'See money reports', Perm.print: 'Print', Perm.export: 'Export files',
  Perm.backup: 'Make backups', Perm.restore: 'Restore backups', Perm.settings: 'Change settings', Perm.license: 'Manage licence',
  Perm.auditView: 'See activity log',
};

const roleNames = {'owner': 'Owner', 'manager': 'Manager', 'accountant': 'Accountant', 'receptionist': 'Receptionist', 'technician': 'Technician'};
String roleLabel(Map<String, Object?> r) => tr(roleNames[r['role_code'] ?? r['code']] ?? (r['role_name'] ?? r['name']) as String);

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final canSet = app.can(Perm.settings) && !app.readOnly;
    final lic = app.license;
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Settings'))),
      body: PageList(children: [
        SectionCard(title: tr('Language and look'), children: [
          Row(children: [
            Expanded(child: Text(tr('Language'))),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ur', label: Text('اردو'))],
              selected: {app.lang},
              onSelectionChanged: (v) => app.setLanguage(v.first),
            ),
          ]),
          const Gap(),
          Row(children: [
            Expanded(child: Text(tr('Theme'))),
            SegmentedButton<ThemeMode>(
              segments: [
                ButtonSegment(value: ThemeMode.light, label: Text(tr('Light'))),
                ButtonSegment(value: ThemeMode.dark, label: Text(tr('Dark'))),
              ],
              selected: {app.themeMode == ThemeMode.dark ? ThemeMode.dark : ThemeMode.light},
              onSelectionChanged: (v) => app.setTheme(v.first),
            ),
          ]),
        ]),
        SectionCard(title: tr('Business'), children: [
          _tile(context, Icons.store, 'Business profile', canSet ? () => openPage(context, const BusinessProfilePage()) : null),
          _tile(context, Icons.receipt, 'Invoices, quotations and printing',
              canSet ? () => openPage(context, const DocumentSettingsPage()) : null),
          _tile(context, Icons.category, 'Service categories', canSet ? () => openPage(context, const CategoriesPage()) : null),
        ]),
        SectionCard(title: tr('Security'), children: [
          _tile(context, Icons.password, 'Change my password', () => changePassword(context, app.session!.userId, self: true)),
          _tile(context, Icons.pin, 'Set or change my PIN', () => setPin(context, app.session!.userId)),
          if (canSet) _tile(context, Icons.lock_clock, '${tr('Auto lock after')} ${app.autoLockMinutes} ${tr('minutes')}', () => _autoLock(context)),
          _tile(context, Icons.lock, 'Lock now', app.lock),
          if (app.can(Perm.usersManage)) _tile(context, Icons.group, 'Users', () => openPage(context, const UsersPage())),
          if (app.can(Perm.rolesManage) && !app.individual) _tile(context, Icons.admin_panel_settings, 'Roles and permissions', () => openPage(context, const RolesPage())),
          if (app.can(Perm.auditView))
            _tile(context, Icons.history, 'Activity log', () => openPage(context, const ReportView(reportKey: 'audit'))),
        ]),
        SectionCard(title: tr('Licence'), children: [
          if (lic != null) ...[
            KV(tr('Status'), tr(lic.message)),
            if (lic.license != null) ...[
              KV(tr('Licensed to'), lic.license!.licensee),
              KV(tr('Type'), tr(lic.license!.type)),
              KV(tr('Valid until'), lic.license!.expiresAt?.toIso8601String().substring(0, 10) ?? tr('Lifetime')),
            ],
          ],
          if (app.can(Perm.license)) _tile(context, Icons.vpn_key, 'Activate or renew', () => openPage(context, const LicensePage())),
        ]),
        SectionCard(title: tr('About'), children: [
          KV(tr('Edition'), PlatformInfo.edition),
          KV(tr('Version'), AppDatabase.appVersion),
          KV(tr('Made by'), 'Zahi Tech'),
          FutureBuilder<Directory>(
            future: PlatformInfo.dataDir(),
            builder: (c, s) => s.hasData ? KV(tr('Data folder'), s.data!.path) : const SizedBox.shrink(),
          ),
          _tile(context, Icons.description_outlined, 'Open source licences',
              () => showLicensePage(context: context, applicationName: 'Zahi Karigar', applicationVersion: AppDatabase.appVersion)),
        ]),
        const Gap(),
        OutlinedButton.icon(icon: const Icon(Icons.logout), label: Text(tr('Log out')), onPressed: app.logout),
      ]),
    );
  }

  Widget _tile(BuildContext context, IconData icon, String title, VoidCallback? onTap) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: SoftIcon(icon, size: 40),
        title: Text(tr(title)),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        enabled: onTap != null,
        onTap: onTap,
      );

  Future<void> _autoLock(BuildContext context) async {
    final app = context.read<AppState>();
    final t = await askText(context, tr('Lock after how many minutes of no use? (0 = never)'),
        initial: '${app.autoLockMinutes}', keyboard: TextInputType.number);
    final n = int.tryParse(t ?? '');
    if (n == null || n < 0 || !context.mounted) return;
    await guard(context, () => app.s.settings.put('auto_lock_minutes', '$n'), success: tr('Saved'));
    await app.reloadSettings();
  }
}

Future<void> changePassword(BuildContext context, String userId, {bool self = false}) async {
  final cur = TextEditingController(), a = TextEditingController(), b = TextEditingController();
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr(self ? 'Change my password' : 'Reset password')),
      content: Form(
        key: key,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (self) TextFormField(controller: cur, obscureText: true, decoration: InputDecoration(labelText: tr('Current password'))),
          TextFormField(
              controller: a,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('New password'), helperText: tr('At least 8 characters'))),
          TextFormField(
            controller: b,
            obscureText: true,
            decoration: InputDecoration(labelText: tr('New password again')),
            validator: (v) => v != a.text ? tr('Passwords do not match') : null,
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null, child: Text(tr('Save'))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await guard(context, () => svc(context).auth.setPassword(userId, a.text, currentPassword: self ? cur.text : null),
      success: tr('Password changed'));
}

Future<void> setPin(BuildContext context, String userId) async {
  final pin = await askText(context, tr('New PIN (4 to 6 digits). Leave empty to remove the PIN.'),
      keyboard: TextInputType.number, required: false);
  if (pin == null || !context.mounted) return;
  await guard(context, () => svc(context).auth.setPin(userId, pin.trim().isEmpty ? null : pin.trim()), success: tr('Saved'));
}

// ---------------------------------------------------------------- business

class BusinessProfilePage extends StatefulWidget {
  const BusinessProfilePage({super.key});
  @override
  State<BusinessProfilePage> createState() => _BusinessProfilePageState();
}

class _BusinessProfilePageState extends State<BusinessProfilePage> {
  static const keys = ['business_name', 'tagline', 'owner_name', 'mobile', 'whatsapp', 'address', 'city', 'ntn', 'working_hours'];
  static const labels = {
    'business_name': 'Business name', 'tagline': 'Tagline', 'owner_name': 'Owner name', 'mobile': 'Mobile number',
    'whatsapp': 'WhatsApp number', 'address': 'Address', 'city': 'City', 'ntn': 'NTN / tax number (optional)', 'working_hours': 'Working hours',
  };
  final c = {for (final k in keys) k: TextEditingController()};
  String? logo, mode, category;
  Map<String, String> cats = {};
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = svc(context);
    final all = await s.settings.all();
    for (final k in keys) {
      c[k]!.text = all[k] ?? '';
    }
    logo = (all['logo_path'] ?? '').isEmpty ? null : all['logo_path'];
    mode = all['mode'] ?? 'business';
    category = (all['category_id'] ?? '').isEmpty ? null : all['category_id'];
    final ur = L10n.lang == 'ur';
    cats = {
      for (final r in await s.categories.list(activeOnly: true))
        r['id'] as String: ur && (r['name_ur'] as String? ?? '').isNotEmpty ? r['name_ur'] as String : r['name_en'] as String
    };
    if (category != null && !cats.containsKey(category)) category = null;
    setState(() => loaded = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return FormPage(
      title: tr('Business profile'),
      onSave: _save,
      fields: (ctx) => [
        textField(c['business_name']!, tr(labels['business_name']!), required: true),
        for (final k in keys.skip(1))
          textField(c[k]!, tr(labels[k]!),
              keyboard: k == 'mobile' || k == 'whatsapp' ? TextInputType.phone : null, maxLines: k == 'address' ? 2 : 1),
        dropdown<String>(label: tr('Main work'), value: category, items: cats, onChanged: (v) => setState(() => category = v)),
        dropdown<String>(
          label: tr('How you work'),
          value: mode,
          items: {'individual': tr('Single technician'), 'business': tr('Business with staff')},
          onChanged: (v) => setState(() => mode = v),
        ),
        Row(children: [
          if (logo != null && File(logo!).existsSync())
            Padding(padding: const EdgeInsets.only(right: 12), child: Image.file(File(logo!), height: 56)),
          OutlinedButton.icon(
            icon: const Icon(Icons.image),
            label: Text(tr(logo == null ? 'Add logo' : 'Change logo')),
            onPressed: () async {
              final dir = '${(await PlatformInfo.dataDir()).path}${Platform.pathSeparator}branding';
              if (!context.mounted) return;
              final f = await guard(context, () => pickFileCopy(destDir: dir, imagesOnly: true));
              if (f != null && context.mounted) setState(() => logo = f);
            },
          ),
          if (logo != null) TextButton(onPressed: () => setState(() => logo = null), child: Text(tr('Remove'))),
        ]),
      ],
    );
  }

  Future<bool> _save() async {
    final app = context.read<AppState>();
    final r = await guard(context, () async {
      await app.s.settings.putMany({
        for (final k in keys) k: c[k]!.text.trim(),
        'logo_path': logo ?? '',
        'mode': mode,
        'category_id': category ?? '',
      });
      return true;
    }, success: tr('Saved'));
    await app.reloadSettings();
    return r == true;
  }
}

class DocumentSettingsPage extends StatefulWidget {
  const DocumentSettingsPage({super.key});
  @override
  State<DocumentSettingsPage> createState() => _DocumentSettingsPageState();
}

class _DocumentSettingsPageState extends State<DocumentSettingsPage> {
  final footer = TextEditingController(), terms = TextEditingController(), tax = TextEditingController();
  final due = TextEditingController(), validity = TextEditingController(), warranty = TextEditingController();
  String paper = 'a4', thermal = '80';
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    () async {
      final a = await svc(context).settings.all();
      footer.text = a['invoice_footer'] ?? '';
      terms.text = a['invoice_terms'] ?? '';
      final bp = int.tryParse(a['default_tax_bp'] ?? '') ?? 0;
      tax.text = bp == 0 ? '' : Money.toInput(bp);
      due.text = a['invoice_due_days'] ?? '0';
      validity.text = a['quotation_validity_days'] ?? '15';
      warranty.text = a['default_warranty_days'] ?? '0';
      paper = (a['paper'] ?? '').isEmpty ? 'a4' : a['paper']!;
      thermal = (a['thermal_width'] ?? '').isEmpty ? '80' : a['thermal_width']!;
      setState(() => loaded = true);
    }();
  }

  String? _int(String? v) => v != null && v.trim().isNotEmpty && int.tryParse(v.trim()) == null ? tr('Enter a whole number') : null;

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return FormPage(
      title: tr('Invoices, quotations and printing'),
      onSave: () async {
        final app = context.read<AppState>();
        final r = await guard(context, () async {
          final t = tax.text.trim().isEmpty ? 0 : Money.parse(tax.text);
          if (t < 0 || t > 10000) throw FormatException(tr('Tax must be between 0 and 100'));
          await app.s.settings.putMany({
            'invoice_footer': footer.text.trim(), 'invoice_terms': terms.text.trim(), 'default_tax_bp': '$t',
            'invoice_due_days': due.text.trim(), 'quotation_validity_days': validity.text.trim(),
            'default_warranty_days': warranty.text.trim(), 'paper': paper, 'thermal_width': thermal,
          });
          return true;
        }, success: tr('Saved'));
        return r == true;
      },
      fields: (ctx) => [
        textField(tax, tr('Default tax %'), keyboard: const TextInputType.numberWithOptions(decimal: true), hint: '0'),
        textField(due, tr('Invoice due after (days)'), keyboard: TextInputType.number, validator: _int),
        textField(validity, tr('Quotation valid for (days)'), keyboard: TextInputType.number, validator: _int),
        textField(warranty, tr('Default warranty (days)'), keyboard: TextInputType.number, validator: _int),
        textField(terms, tr('Terms and conditions'), maxLines: 4),
        textField(footer, tr('Invoice footer note'), maxLines: 2, hint: tr('e.g. Thank you for your business')),
        dropdown<String>(
            label: tr('Default print size'),
            value: paper,
            items: {'a4': 'A4', 'thermal': tr('Thermal receipt')},
            onChanged: (v) => setState(() => paper = v ?? 'a4')),
        dropdown<String>(
            label: tr('Thermal paper width'),
            value: thermal,
            items: {'58': '58 mm', '80': '80 mm'},
            onChanged: (v) => setState(() => thermal = v ?? '80')),
      ],
    );
  }
}

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});
  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final s = svc(context);
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Service categories'))),
      floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add), label: Text(tr('Add category')), onPressed: () => _edit(null)),
      body: AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: () => s.categories.list(all: true),
        builder: (c, rows) {
          final top = rows.where((r) => r['parent_id'] == null).toList();
          return ListView(children: [
            for (final r in top) ...[
              _row(r, 0),
              for (final sub in rows.where((x) => x['parent_id'] == r['id'])) _row(sub, 1),
            ],
          ]);
        },
      ),
    );
  }

  Widget _row(Map<String, Object?> r, int level) => ListTile(
        contentPadding: EdgeInsets.only(left: 16.0 + level * 24, right: 8),
        title: Text(r['name_en'] as String,
            style: TextStyle(decoration: r['active'] == 1 ? null : TextDecoration.lineThrough)),
        subtitle: (r['name_ur'] as String?)?.isNotEmpty == true ? Text(r['name_ur'] as String) : null,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (level == 0) IconButton(tooltip: tr('Add sub-category'), icon: const Icon(Icons.add), onPressed: () => _edit(null, parent: r['id'] as String)),
          Switch(
            value: r['active'] == 1,
            onChanged: (v) async {
              await guard(context, () => svc(context).categories.save(
                  id: r['id'] as String, nameEn: r['name_en'] as String, nameUr: r['name_ur'] as String?, active: v));
              if (mounted) setState(() => token++);
            },
          ),
        ]),
        onTap: () => _edit(r),
      );

  Future<void> _edit(Map<String, Object?>? r, {String? parent}) async {
    final en = TextEditingController(text: r?['name_en'] as String? ?? '');
    final ur = TextEditingController(text: r?['name_ur'] as String? ?? '');
    final saved = await openPage<bool>(
      context,
      FormPage(
        title: tr(r == null ? (parent == null ? 'Add category' : 'Add sub-category') : 'Edit category'),
        onSave: () async => await guard(context, () async {
              await svc(context).categories.save(
                  id: r?['id'] as String?, nameEn: en.text, nameUr: ur.text, parentId: parent ?? r?['parent_id'] as String?,
                  active: r == null || r['active'] == 1);
              return true;
            }) == true,
        fields: (c) => [
          textField(en, tr('Name in English'), required: true),
          Directionality(textDirection: TextDirection.rtl, child: textField(ur, tr('Name in Urdu'))),
        ],
      ),
    );
    if (saved == true) setState(() => token++);
  }
}

// ---------------------------------------------------------------- users

class UsersPage extends StatefulWidget {
  const UsersPage({super.key});
  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final s = svc(context);
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Users'))),
      floatingActionButton: context.read<AppState>().readOnly
          ? null
          : FloatingActionButton.extended(icon: const Icon(Icons.person_add), label: Text(tr('Add user')), onPressed: _add),
      body: AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: s.auth.users,
        builder: (c, rows) => ListView(children: [
          for (final u in rows)
            ListTile(
              leading: CircleAvatar(child: Text((u['display_name'] as String).characters.first.toUpperCase())),
              title: Text('${u['display_name']} (${u['username']})',
                  style: TextStyle(decoration: u['active'] == 1 ? null : TextDecoration.lineThrough)),
              subtitle: Text('${roleLabel(u)}${u['has_pin'] == 1 ? ' · PIN' : ''}${u['active'] == 1 ? '' : ' · ${tr('Inactive')}'}'),
              trailing: const Icon(Icons.more_vert),
              onTap: () => _actions(u),
            ),
        ]),
      ),
    );
  }

  Future<Map<String, String>> _roles() async =>
      {for (final r in await svc(context).auth.roles()) r['id'] as String: roleLabel({'code': r['code'], 'name': r['name']})};

  Future<Map<String, String>> _staff() async =>
      {for (final r in await svc(context).staff.list(activeOnly: true)) r['id'] as String: r['name'] as String};

  Future<void> _add() async {
    final roles = await _roles();
    final staff = await _staff();
    if (!mounted) return;
    final name = TextEditingController(), user = TextEditingController(), pass = TextEditingController(), pin = TextEditingController();
    String? role, staffId;
    final saved = await openPage<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, setSt) => FormPage(
          title: tr('Add user'),
          onSave: () async => await guard(ctx, () async {
                await svc(ctx).auth.createUser(
                    username: user.text, displayName: name.text, password: pass.text, roleId: role!, pin: pin.text.trim(), staffId: staffId);
                return true;
              }, success: tr('User added')) == true,
          fields: (c) => [
            textField(name, tr('Full name'), required: true),
            textField(user, tr('Username'), required: true),
            textField(pass, tr('Password (at least 8 characters)'), required: true),
            textField(pin, tr('PIN (optional, 4 to 6 digits)'), keyboard: TextInputType.number),
            dropdown<String>(label: tr('Role'), value: role, items: roles, required: true, onChanged: (v) => setSt(() => role = v)),
            if (staff.isNotEmpty)
              dropdown<String>(
                  label: tr('Linked staff member (for technicians)'), value: staffId, items: staff, onChanged: (v) => setSt(() => staffId = v)),
          ],
        ),
      ),
    );
    if (saved == true) setState(() => token++);
  }

  Future<void> _actions(Map<String, Object?> u) async {
    final id = u['id'] as String;
    final a = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Wrap(children: [
          ListTile(leading: const Icon(Icons.badge), title: Text(tr('Change role')), onTap: () => Navigator.pop(c, 'role')),
          ListTile(leading: const Icon(Icons.password), title: Text(tr('Reset password')), onTap: () => Navigator.pop(c, 'pass')),
          ListTile(leading: const Icon(Icons.pin), title: Text(tr('Set or remove PIN')), onTap: () => Navigator.pop(c, 'pin')),
          ListTile(leading: const Icon(Icons.tune), title: Text(tr('Extra permissions for this user')), onTap: () => Navigator.pop(c, 'perm')),
          ListTile(
              leading: Icon(u['active'] == 1 ? Icons.block : Icons.check),
              title: Text(tr(u['active'] == 1 ? 'Deactivate' : 'Activate')),
              onTap: () => Navigator.pop(c, 'active')),
        ]),
      ),
    );
    if (!mounted || a == null) return;
    final s = svc(context);
    switch (a) {
      case 'role':
        final roles = await _roles();
        if (!mounted) return;
        final pick = await showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(title: Text(tr('Change role')), children: [
            for (final e in roles.entries) SimpleDialogOption(onPressed: () => Navigator.pop(c, e.key), child: Text(e.value)),
          ]),
        );
        if (pick != null && mounted) await guard(context, () => s.auth.updateUser(id, roleId: pick), success: tr('Saved'));
      case 'pass':
        await changePassword(context, id);
      case 'pin':
        await setPin(context, id);
      case 'perm':
        await openPage(context, UserOverridesPage(userId: id, name: u['display_name'] as String));
      case 'active':
        final on = u['active'] != 1;
        if (!on && !await confirm(context, tr('This user will not be able to log in.'), danger: true)) return;
        if (mounted) await guard(context, () => s.auth.updateUser(id, active: on), success: tr('Saved'));
    }
    if (mounted) setState(() => token++);
  }
}

class UserOverridesPage extends StatefulWidget {
  final String userId;
  final String name;
  const UserOverridesPage({super.key, required this.userId, required this.name});
  @override
  State<UserOverridesPage> createState() => _UserOverridesPageState();
}

class _UserOverridesPageState extends State<UserOverridesPage> {
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final s = svc(context);
    return Scaffold(
      appBar: ZkAppBar(title: Text('${tr('Permissions')}: ${widget.name}')),
      body: AsyncView<(Map<String, bool>, Set<String>)>(
        reloadToken: token,
        load: () async => (await s.auth.userOverrides(widget.userId), await s.auth.effectivePermissions(widget.userId)),
        builder: (c, d) => ListView(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(tr('Normally a user gets the permissions of their role. Here you can allow or block single permissions for this user only.')),
          ),
          for (final p in Perm.all)
            ListTile(
              title: Text(tr(permLabels[p] ?? p)),
              subtitle: Text(d.$2.contains(p) ? tr('Allowed') : tr('Not allowed')),
              trailing: DropdownButton<String>(
                value: d.$1.containsKey(p) ? (d.$1[p]! ? 'allow' : 'deny') : 'role',
                items: [
                  DropdownMenuItem(value: 'role', child: Text(tr('Same as role'))),
                  DropdownMenuItem(value: 'allow', child: Text(tr('Always allow'))),
                  DropdownMenuItem(value: 'deny', child: Text(tr('Always block'))),
                ],
                onChanged: (v) async {
                  await guard(context, () => s.auth.setUserOverride(widget.userId, p, v == 'role' ? null : v == 'allow'));
                  if (mounted) setState(() => token++);
                },
              ),
            ),
        ]),
      ),
    );
  }
}

class RolesPage extends StatefulWidget {
  const RolesPage({super.key});
  @override
  State<RolesPage> createState() => _RolesPageState();
}

class _RolesPageState extends State<RolesPage> {
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final s = svc(context);
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Roles and permissions'))),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(tr('New role')),
        onPressed: () async {
          final n = await askText(context, tr('Role name'));
          if (n == null || !context.mounted) return;
          final id = await guard(context, () => s.auth.createRole(n.trim(), {}));
          if (id != null && context.mounted) {
            await openPage(context, RoleEditor(roleId: id, name: n.trim()));
            if (mounted) setState(() => token++);
          }
        },
      ),
      body: AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: s.auth.roles,
        builder: (c, rows) => ListView(children: [
          for (final r in rows)
            ListTile(
              leading: const Icon(Icons.admin_panel_settings),
              title: Text(roleLabel({'code': r['code'], 'name': r['name']})),
              subtitle: Text(r['code'] == 'owner' ? tr('Always has every permission') : (r['is_system'] == 1 ? tr('Built-in role') : tr('Custom role'))),
              trailing: r['code'] == 'owner' ? null : const Icon(Icons.chevron_right),
              onTap: r['code'] == 'owner'
                  ? null
                  : () async {
                      await openPage(context, RoleEditor(roleId: r['id'] as String, name: roleLabel({'code': r['code'], 'name': r['name']})));
                      if (mounted) setState(() => token++);
                    },
            ),
        ]),
      ),
    );
  }
}

class RoleEditor extends StatefulWidget {
  final String roleId;
  final String name;
  const RoleEditor({super.key, required this.roleId, required this.name});
  @override
  State<RoleEditor> createState() => _RoleEditorState();
}

class _RoleEditorState extends State<RoleEditor> {
  Set<String>? perms;
  @override
  void initState() {
    super.initState();
    svc(context).auth.rolePermissions(widget.roleId).then((p) => setState(() => perms = p));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ZkAppBar(title: Text(widget.name), actions: [
        TextButton(
          onPressed: perms == null
              ? null
              : () async {
                  final ok = await guard(context, () async {
                    await svc(context).auth.setRolePermissions(widget.roleId, perms!);
                    return true;
                  }, success: tr('Saved'));
                  if (ok == true && context.mounted) Navigator.pop(context, true);
                },
          child: Text(tr('Save')),
        ),
      ]),
      body: perms == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              for (final p in Perm.all)
                CheckboxListTile(
                  title: Text(tr(permLabels[p] ?? p)),
                  value: perms!.contains(p),
                  onChanged: (v) => setState(() => v == true ? perms!.add(p) : perms!.remove(p)),
                ),
            ]),
    );
  }
}

// ---------------------------------------------------------------- licence

class LicensePage extends StatefulWidget {
  const LicensePage({super.key});
  @override
  State<LicensePage> createState() => _LicensePageState();
}

class _LicensePageState extends State<LicensePage> {
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    final lic = app.license;
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Licence'))),
      body: PageList(children: [
        if (lic != null)
          SectionCard(title: tr('Current status'), children: [
            Text(tr(lic.message), style: TextStyle(color: lic.readOnly ? Colors.red : null, fontWeight: FontWeight.bold)),
            if (lic.readOnly)
              Text(tr('Your data is safe. You can still view, print, export and back up everything.')),
            if (lic.license != null) ...[
              KV(tr('Licence number'), lic.license!.licenseId),
              KV(tr('Licensed to'), lic.license!.licensee),
              KV(tr('Type'), tr(lic.license!.type)),
              KV(tr('Valid until'), lic.license!.expiresAt?.toIso8601String().substring(0, 10) ?? tr('Lifetime')),
              KV(tr('Users allowed'), '${lic.license!.maxUsers}'),
            ],
          ]),
        SectionCard(title: tr('This device'), children: [
          Text(tr('Send this device code to Zahi Tech to get your licence file.')),
          FutureBuilder<String>(
            future: s.license.deviceCode(),
            builder: (c, d) => Row(children: [
              Expanded(child: SelectableText(d.data ?? '...', style: const TextStyle(fontSize: 20, fontFamily: 'monospace'))),
              IconButton(
                tooltip: tr('Copy'),
                icon: const Icon(Icons.copy),
                onPressed: d.data == null ? null : () => Clipboard.setData(ClipboardData(text: d.data!)),
              ),
            ]),
          ),
        ]),
        SectionCard(title: tr('Install licence'), children: [
          if (!s.license.configured)
            Text(tr('This copy of the app was built without the Zahi Tech licence key, so licence files cannot be checked. Only the trial works.'),
                style: const TextStyle(color: Colors.orange)),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(icon: const Icon(Icons.file_open), label: Text(tr('Open licence file')), onPressed: _fromFile),
            OutlinedButton.icon(icon: const Icon(Icons.paste), label: Text(tr('Paste licence text')), onPressed: _fromPaste),
          ]),
        ]),
        SectionCard(title: tr('Licence history'), children: [
          AsyncView<List<Map<String, Object?>>>(
            reloadToken: token,
            load: s.license.events,
            builder: (c, rows) => Column(children: [
              for (final r in rows.take(30))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr(r['event'] as String)),
                  subtitle: r['details'] == null ? null : Text('${r['details']}'),
                  trailing: Text((r['at'] as String).substring(0, 10)),
                ),
            ]),
          ),
        ]),
      ]),
    );
  }

  Future<void> _install(String text) async {
    final app = context.read<AppState>();
    final st = await guard(context, () => app.s.license.install(text));
    if (st == null || !mounted) return;
    app.setLicense(st);
    if (!mounted) return;
    setState(() => token++);
    toast(context, tr(st.message), error: st.readOnly);
  }

  Future<void> _fromFile() async {
    final dir = '${(await PlatformInfo.dataDir()).path}${Platform.pathSeparator}incoming';
    if (!mounted) return;
    final f = await guard(context, () => pickFileCopy(destDir: dir));
    if (f == null) return;
    final text = await File(f).readAsString();
    await File(f).delete();
    await _install(text);
  }

  Future<void> _fromPaste() async {
    final t = await askText(context, tr('Paste the licence text from Zahi Tech'), maxLines: 6);
    if (t != null) await _install(t);
  }
}
