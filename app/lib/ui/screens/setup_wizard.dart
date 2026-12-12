import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../l10n/strings.dart';
import '../../pdf/pdf_docs.dart';
import '../../platform/platform.dart';
import '../app_state.dart';
import '../common.dart';

/// First launch: language, business profile, owner account, invoice
/// preferences, and the backup recovery key.
class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key});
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

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final steps = [
      Step(title: Text(tr('Language')), isActive: step >= 0, content: _language(app)),
      Step(title: Text(tr('Business')), isActive: step >= 1, content: Form(key: keys[1], child: _business())),
      Step(title: Text(tr('Owner login')), isActive: step >= 2, content: Form(key: keys[2], child: _ownerStep())),
      Step(title: Text(tr('Invoices')), isActive: step >= 3, content: Form(key: keys[3], child: _invoiceStep())),
      Step(title: Text(tr('Backup key')), isActive: step >= 4, content: _backupStep()),
    ];
    return Scaffold(
      appBar: AppBar(title: Text('Zahi Karigar · ${tr('Setup')}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Stepper(
            currentStep: step,
            steps: steps,
            onStepTapped: (i) => i < step ? setState(() => step = i) : null,
            onStepContinue: busy ? null : _next,
            onStepCancel: step == 0 ? null : () => setState(() => step--),
            controlsBuilder: (c, d) => Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Row(children: [
                FilledButton(onPressed: d.onStepContinue, child: Text(step == 4 ? tr('Finish setup') : tr('Next'))),
                const Gap(),
                if (step > 0) TextButton(onPressed: d.onStepCancel, child: Text(tr('Back'))),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _language(AppState app) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Choose the language for the app. You can change it later in Settings.')),
        const Gap(),
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ur', label: Text('اردو'))],
          selected: {app.lang},
          onSelectionChanged: (v) => app.setLanguage(v.first),
        ),
        const Gap(),
        SwitchListTile(
          title: Text(tr('Dark mode')),
          value: app.themeMode == ThemeMode.dark,
          onChanged: (v) => app.setTheme(v ? ThemeMode.dark : ThemeMode.light),
        ),
      ]);

  Widget _business() => Column(children: [
        RadioGroup<String>(
          groupValue: mode,
          onChanged: (v) => setState(() => mode = v!),
          child: Column(children: [
            RadioListTile(value: 'individual', title: Text(tr('I work alone (individual karigar)')),
                subtitle: Text(tr('Hides staff, users and payroll to keep things simple'))),
            RadioListTile(value: 'business', title: Text(tr('I run a shop / business with staff'))),
          ]),
        ),
        const Gap(),
        textField(name, tr('Business name'), required: true),
        const Gap(),
        textField(owner, tr('Owner name'), required: true),
        const Gap(),
        textField(mobile, tr('Mobile number'), required: true, keyboard: TextInputType.phone, hint: '03xx-xxxxxxx'),
        const Gap(),
        textField(whatsapp, tr('WhatsApp number (if different)'), keyboard: TextInputType.phone),
        const Gap(),
        textField(address, tr('Address')),
        const Gap(),
        textField(city, tr('City'), required: true),
        const Gap(),
        AsyncView(
          load: () => svc(context).categories.list(activeOnly: true),
          builder: (c, cats) => dropdown<String>(
              label: tr('Main service category'), value: categoryId,
              items: {for (final r in cats) r['id'] as String: trName(r, en: 'name_en')}, onChanged: (v) => categoryId = v),
        ),
        const Gap(),
        textField(hours, tr('Working hours')),
        const Gap(),
        Row(children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.image),
            label: Text(logoPath == null ? tr('Add logo (optional)') : tr('Change logo')),
            onPressed: () async {
              final dir = await PlatformInfo.dataDir();
              final path = await pickFileCopy(destDir: '${dir.path}/branding', imagesOnly: true);
              if (path != null) setState(() => logoPath = path);
            },
          ),
          if (logoPath != null) ...[const Gap(), const Icon(Icons.check_circle, color: Colors.green)],
        ]),
      ]);

  Widget _ownerStep() => Column(children: [
        Text(tr('This is the Owner account. The Owner can do everything, including adding staff logins.')),
        const Gap(),
        textField(username, tr('Username'), required: true),
        const Gap(),
        TextFormField(
          controller: password, obscureText: true,
          decoration: InputDecoration(labelText: tr('Password (at least 8 characters)')),
          validator: (v) => (v ?? '').length < 8 ? tr('Password must be at least 8 characters') : null,
        ),
        const Gap(),
        TextFormField(
          controller: password2, obscureText: true,
          decoration: InputDecoration(labelText: tr('Repeat password')),
          validator: (v) => v != password.text ? tr('Passwords do not match') : null,
        ),
        const Gap(),
        TextFormField(
          controller: pin, obscureText: true, keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('Quick unlock PIN (4-6 digits, optional)')),
          validator: (v) => (v ?? '').isEmpty || RegExp(r'^\d{4,6}$').hasMatch(v!) ? null : tr('PIN must be 4 to 6 digits'),
        ),
      ]);

  Widget _invoiceStep() => Column(children: [
        textField(footer, tr('Message at the bottom of invoices'), hint: tr('Thank you for your business')),
        const Gap(),
        textField(terms, tr('Terms and conditions (optional)'), maxLines: 3),
        const Gap(),
        TextFormField(
          controller: tax, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Default tax % (0 if you do not charge tax)')),
          validator: (v) => Money.tryParse(v ?? '') == null ? tr('Enter a number') : null,
        ),
        const Gap(),
        textField(dueDays, tr('Payment due after (days)'), keyboard: TextInputType.number,
            validator: (v) => int.tryParse(v ?? '') == null ? tr('Enter a number') : null),
        const Gap(),
        textField(warrantyDays, tr('Default service warranty (days)'), keyboard: TextInputType.number,
            validator: (v) => int.tryParse(v ?? '') == null ? tr('Enter a number') : null),
        const Gap(),
        dropdown<String>(label: tr('Default printer paper'), value: paper, items: {
          Paper.a4.name: tr('A4 page'), Paper.roll80.name: tr('80mm slip'), Paper.roll58.name: tr('58mm slip'),
        }, onChanged: (v) => paper = v ?? 'a4'),
      ]);

  Widget _backupStep() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Your backups are locked with this Backup Recovery Key. Write it on paper and keep it safe. Without it, a backup cannot be opened on a new phone or computer.')),
        const Gap(),
        if (recoveryKey == null)
          const LinearProgressIndicator()
        else
          SelectableText(recoveryKey!, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, letterSpacing: 2, fontFamily: 'DejaVu')),
        const Gap(),
        Text(tr('You can see this key again later in Backup & Restore.')),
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
