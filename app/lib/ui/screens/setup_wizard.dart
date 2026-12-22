import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../l10n/strings.dart';
import '../../pdf/pdf_docs.dart';
import '../../platform/platform.dart';
import '../app_state.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';

/// First launch: language, business profile, owner account, invoice
/// preferences, and the backup recovery key.
class SetupWizard extends StatefulWidget {
  /// Goes back to the start screen, before anything is saved.
  final VoidCallback? onBack;
  const SetupWizard({super.key, this.onBack});
  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  int step = 0;
  final keys = List.generate(5, (_) => GlobalKey<FormState>());
  String mode = 'business';
  String? categoryId;
  String? logoPath;
  String paper = 'a4';
  final name = TextEditingController(), owner = TextEditingController(), mobile = TextEditingController(),
      whatsapp = TextEditingController(), address = TextEditingController(), city = TextEditingController(),
      hours = TextEditingController(text: '9:00 AM - 7:00 PM'), username = TextEditingController(text: 'owner'),
      password = TextEditingController(), password2 = TextEditingController(), pin = TextEditingController(),
      footer = TextEditingController(), terms = TextEditingController(), tax = TextEditingController(text: '0'),
      dueDays = TextEditingController(text: '7'), warrantyDays = TextEditingController(text: '30');
  String? recoveryKey;
  bool busy = false;

  static const _titles = ['Language', 'Business', 'Owner login', 'Invoices', 'Backup key'];
  static const _icons = [Icons.translate_rounded, Icons.storefront_rounded, Icons.lock_person_rounded,
      Icons.receipt_long_rounded, Icons.key_rounded];

  String? _req(String? v) => (v ?? '').trim().isEmpty ? tr('Required') : null;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    final body = switch (step) {
      0 => _language(app),
      1 => Form(key: keys[1], child: _business()),
      2 => Form(key: keys[2], child: _ownerStep()),
      3 => Form(key: keys[3], child: _invoiceStep()),
      _ => _backupStep(),
    };
    return GradPage(
      title: tr('Set up my shop'),
      subtitle: '${tr('Step {n} of 5').replaceAll('{n}', '${step + 1}')} · ${tr(_titles[step])}',
      onBack: step > 0 ? () => setState(() => step--) : widget.onBack,
      headerExtra: Row(children: [
        for (var i = 0; i < 5; i++)
          Expanded(
            child: Container(
              height: 6,
              margin: const EdgeInsetsDirectional.only(end: 6),
              decoration: BoxDecoration(
                  color: i <= step ? Colors.white : Colors.white.withValues(alpha: .35), borderRadius: BorderRadius.circular(4)),
            ),
          ),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 30), children: [
            Row(children: [
              Tile3D(_icons[step], ZkColors.tile(step), size: 50),
              const SizedBox(width: 12),
              Expanded(child: Text(tr(_titles[step]), style: TextStyle(color: z.ink, fontSize: 21, fontWeight: FontWeight.w800))),
            ]),
            const SizedBox(height: 16),
            Raised(padding: const EdgeInsets.all(18), child: body),
            const SizedBox(height: 22),
            GradButton(step == 4 ? tr('Finish setup') : tr('Next'),
                icon: step == 4 ? Icons.check_rounded : Icons.arrow_forward_rounded, busy: busy, onPressed: busy ? null : _next),
          ]),
        ),
      ),
    );
  }

  Widget _language(AppState app) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Choose the language for the app. You can change it later in Settings.')),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: ChoiceBox('English', selected: app.lang == 'en', onTap: () => app.setLanguage('en'))),
          const SizedBox(width: 10),
          Expanded(child: ChoiceBox('اردو', selected: app.lang == 'ur', onTap: () => app.setLanguage('ur'))),
        ]),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Dark mode')),
          value: app.themeMode == ThemeMode.dark,
          onChanged: (v) => app.setTheme(v ? ThemeMode.dark : ThemeMode.light),
        ),
      ]);

  Widget _business() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ChoiceBox(tr('I work alone (individual karigar)'), icon: Icons.person_rounded, selected: mode == 'individual',
            onTap: () => setState(() => mode = 'individual')),
        const SizedBox(height: 8),
        ChoiceBox(tr('I run a shop / business with staff'), icon: Icons.groups_rounded, selected: mode == 'business',
            onTap: () => setState(() => mode = 'business')),
        if (mode == 'individual')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('Hides staff, users and payroll to keep things simple'), style: TextStyle(color: ZkColors.of(context).sub, fontSize: 13)),
          ),
        const SizedBox(height: 16),
        ZkField(name, tr('Business name'), icon: Icons.storefront_rounded, validator: _req),
        const SizedBox(height: 14),
        ZkField(owner, tr('Owner name'), icon: Icons.person_rounded, validator: _req),
        const SizedBox(height: 14),
        ZkField(mobile, tr('Mobile number'), icon: Icons.phone_rounded, keyboard: TextInputType.phone, hint: '03xx-xxxxxxx', validator: _req),
        const SizedBox(height: 14),
        ZkField(whatsapp, tr('WhatsApp number (if different)'), icon: Icons.chat_rounded, keyboard: TextInputType.phone),
        const SizedBox(height: 14),
        ZkField(address, tr('Address'), icon: Icons.home_rounded),
        const SizedBox(height: 14),
        ZkField(city, tr('City'), icon: Icons.location_city_rounded, validator: _req),
        const SizedBox(height: 14),
        AsyncView(
          load: () => svc(context).categories.list(activeOnly: true),
          builder: (c, cats) => dropdown<String>(
              label: tr('Main service category'), value: categoryId,
              items: {for (final r in cats) r['id'] as String: trName(r, en: 'name_en')}, onChanged: (v) => categoryId = v),
        ),
        const SizedBox(height: 14),
        ZkField(hours, tr('Working hours'), icon: Icons.schedule_rounded),
        const SizedBox(height: 14),
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.image_rounded),
            label: Text(logoPath == null ? tr('Add logo (optional)') : tr('Change logo')),
            onPressed: () async {
              final dir = await PlatformInfo.dataDir();
              if (!context.mounted) return;
              final path = await guard(context, () => pickFileCopy(destDir: '${dir.path}/branding', imagesOnly: true));
              if (path != null && context.mounted) setState(() => logoPath = path);
            },
          ),
          if (logoPath != null) const Icon(Icons.check_circle_rounded, color: ZkColors.green),
        ]),
      ]);

  Widget _ownerStep() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('This is the Owner account. The Owner can do everything, including adding staff logins.')),
        const SizedBox(height: 16),
        ZkField(username, tr('Username'), icon: Icons.badge_rounded, validator: _req),
        const SizedBox(height: 14),
        ZkPasswordField(password, tr('Password (at least 8 characters)'),
            validator: (v) => (v ?? '').length < 8 ? tr('Password must be at least 8 characters') : null),
        const SizedBox(height: 14),
        ZkPasswordField(password2, tr('Repeat password'), validator: (v) => v != password.text ? tr('Passwords do not match') : null),
        const SizedBox(height: 14),
        ZkPasswordField(pin, tr('Quick unlock PIN (4-6 digits, optional)'), icon: Icons.dialpad_rounded, keyboard: TextInputType.number,
            validator: (v) => (v ?? '').isEmpty || RegExp(r'^\d{4,6}$').hasMatch(v!) ? null : tr('PIN must be 4 to 6 digits')),
      ]);

  Widget _invoiceStep() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ZkField(footer, tr('Message at the bottom of invoices'), icon: Icons.short_text_rounded, hint: tr('Thank you for your business')),
        const SizedBox(height: 14),
        ZkField(terms, tr('Terms and conditions (optional)'), icon: Icons.gavel_rounded, maxLines: 3),
        const SizedBox(height: 14),
        ZkField(tax, tr('Default tax % (0 if you do not charge tax)'), icon: Icons.percent_rounded,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) => Money.tryParse(v ?? '') == null ? tr('Enter a number') : null),
        const SizedBox(height: 14),
        ZkField(dueDays, tr('Payment due after (days)'), icon: Icons.event_rounded, keyboard: TextInputType.number,
            validator: (v) => int.tryParse(v ?? '') == null ? tr('Enter a number') : null),
        const SizedBox(height: 14),
        ZkField(warrantyDays, tr('Default service warranty (days)'), icon: Icons.verified_user_rounded, keyboard: TextInputType.number,
            validator: (v) => int.tryParse(v ?? '') == null ? tr('Enter a number') : null),
        const SizedBox(height: 14),
        dropdown<String>(label: tr('Default printer paper'), value: paper, items: {
          Paper.a4.name: tr('A4 page'), Paper.roll80.name: tr('80mm slip'), Paper.roll58.name: tr('58mm slip'),
        }, onChanged: (v) => paper = v ?? 'a4'),
      ]);

  Widget _backupStep() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Your backups are locked with this Backup Recovery Key. Write it on paper and keep it safe. Without it, a backup cannot be opened on a new phone or computer.')),
        const SizedBox(height: 16),
        if (recoveryKey == null)
          const LinearProgressIndicator()
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: ZkColors.amber.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ZkColors.amber.withValues(alpha: .5)),
            ),
            child: SelectableText(recoveryKey!, textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, letterSpacing: 2, fontFamily: 'DejaVu')),
          ),
        const SizedBox(height: 14),
        Text(tr('You can see this key again later in Backup & Restore.')),
        const SizedBox(height: 6),
        Text(tr('Later you can also turn on cloud backup with your email, in Backup & Restore.'),
            style: TextStyle(color: ZkColors.of(context).sub)),
      ]);

  Future<void> _next() async {
    if (step >= 1 && step <= 3 && !keys[step].currentState!.validate()) return;
    if (step == 3) {
      final s = svc(context);
      recoveryKey = await s.backup.recoveryKey();
    }
    if (step < 4) {
      setState(() => step++);
      return;
    }
    setState(() => busy = true);
    final app = appOf(context);
    final ok = await guard(context, () async {
      final s = app.s;
      await s.settings.putMany({
        'business_name': name.text.trim(), 'owner_name': owner.text.trim(), 'mobile': mobile.text.trim(),
        'whatsapp': whatsapp.text.trim().isEmpty ? mobile.text.trim() : whatsapp.text.trim(), 'address': address.text.trim(),
        'city': city.text.trim(), 'category_id': categoryId, 'logo_path': logoPath, 'working_hours': hours.text.trim(),
        'mode': mode, 'invoice_footer': footer.text.trim(), 'invoice_terms': terms.text.trim(),
        'default_tax_bp': '${Money.parse(tax.text)}', 'invoice_due_days': dueDays.text.trim(),
        'default_warranty_days': warrantyDays.text.trim(), 'paper': paper,
        'auto_backup': PlatformInfo.isDesktop ? '1' : '0', 'language': app.lang,
      }, system: true);
      if (!await s.auth.hasAnyUser()) {
        await s.auth.createOwner(
            username: username.text, displayName: owner.text, password: password.text, pin: pin.text.isEmpty ? null : pin.text);
      }
      await s.settings.putSystem('setup_done', '1');
      final session = await s.auth.login(username.text, password.text);
      await app.reloadSettings();
      app.login(session);
      return true;
    });
    if (mounted && ok == null) setState(() => busy = false);
  }
}
