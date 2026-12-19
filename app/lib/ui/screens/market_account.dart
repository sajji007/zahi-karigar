import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../l10n/strings.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';

String? _required(String? v) => (v ?? '').trim().isEmpty ? tr('Required') : null;
String _n(Map m) => ((L10n.isUrdu ? m['name_ur'] : m['name_en']) ?? m['name_en'] ?? '').toString();

/// Log in to an existing online karigar account, by email or mobile number.
class MarketConnectPage extends StatefulWidget {
  const MarketConnectPage({super.key});
  @override
  State<MarketConnectPage> createState() => _MarketConnectPageState();
}

class _MarketConnectPageState extends State<MarketConnectPage> {
  final form = GlobalKey<FormState>();
  final login = TextEditingController(), pass = TextEditingController(), url = TextEditingController();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final m = svc(context).marketplace;
    m.serverUrl().then((u) => url.text = u);
    Future.wait([m.accountEmail(), m.accountPhone()]).then((v) {
      if (mounted && login.text.isEmpty) login.text = v[0] ?? v[1] ?? '';
    });
  }

  Future<void> _go() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    final id = login.text.trim();
    final ok = await guard(context, () async {
      await svc(context).marketplace.connect(
          url: url.text, email: id.contains('@') ? id : null, phone: id.contains('@') ? null : id, password: pass.text);
      return true;
    }, success: tr('Connected'));
    if (!mounted) return;
    setState(() => busy = false);
    if (ok == true) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => GradPage(
        title: tr('Connect online account'),
        body: Form(
          key: form,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 28), children: [
                Text(tr('Use the email (or mobile number) and password of your karigar account.'),
                    style: TextStyle(color: ZkColors.of(context).sub)),
                const SizedBox(height: 16),
                ZkField(login, tr('Email or mobile number'), icon: Icons.alternate_email_rounded,
                    keyboard: TextInputType.emailAddress, autofill: const [AutofillHints.email], validator: _required),
                const SizedBox(height: 14),
                ZkPasswordField(pass, tr('Password'), validator: _required, onSubmitted: (_) => _go()),
                const SizedBox(height: 8),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(tr('Advanced'), style: TextStyle(color: ZkColors.of(context).sub, fontSize: 14)),
                    children: [ZkField(url, tr('Server address'), icon: Icons.dns_rounded, keyboard: TextInputType.url, validator: _required)],
                  ),
                ),
                const SizedBox(height: 18),
                GradButton(tr('Log in'), icon: Icons.login_rounded, busy: busy, onPressed: _go),
              ]),
            ),
          ),
        ),
      );
}

/// Makes a new online karigar account from inside the app, then connects it.
class KarigarSignupPage extends StatefulWidget {
  const KarigarSignupPage({super.key});
  @override
  State<KarigarSignupPage> createState() => _KarigarSignupPageState();
}

class _KarigarSignupPageState extends State<KarigarSignupPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(), business = TextEditingController(), email = TextEditingController(),
      phone = TextEditingController(), pass = TextEditingController(), years = TextEditingController(text: '1'),
      fee = TextEditingController(), bio = TextEditingController();
  final cats = <String>{}, areas = <String>{};
  bool busy = false;
  late Future<Map<String, dynamic>> metaF;

  @override
  void initState() {
    super.initState();
    final m = svc(context).marketplace;
    metaF = m.serverUrl().then((u) => m.meta(url: u));
    // Fill in what the shop already knows.
    final st = svc(context).settings;
    st.get('owner_name').then((v) => name.text = v ?? '');
    st.get('business_name').then((v) => business.text = v ?? '');
    st.get('mobile').then((v) => phone.text = v ?? '');
  }

  Future<void> _go() async {
    if (!form.currentState!.validate()) return;
    if (cats.isEmpty || areas.isEmpty) {
      toast(context, tr('Choose at least one service and one area'), error: true);
      return;
    }
    setState(() => busy = true);
    final m = svc(context).marketplace;
    final ok = await guard(context, () async {
      await m.registerKarigar(
          url: await m.serverUrl(), name: name.text, email: email.text, phone: phone.text, password: pass.text,
          businessName: business.text, categoryIds: cats.toList(), areaIds: areas.toList(),
          experienceYears: int.tryParse(years.text) ?? 0, visitFee: fee.text, bio: bio.text);
      return true;
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok == true) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.check_circle_rounded, color: ZkColors.green, size: 48),
          title: Text(tr('Your online account is made')),
          content: Text(tr('Zahi Karigar will check it. Customers can find you once it is approved. '
              'You can also use this email for cloud backup of your shop.')),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('OK')))],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return GradPage(
      title: tr('Make my online account'),
      subtitle: tr('Get work from customers near you'),
      body: Form(
        key: form,
        child: AsyncView<Map<String, dynamic>>(
          load: () => metaF,
          builder: (c, meta) {
            final allCats = [for (final x in (meta['categories'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
            final allAreas = [for (final x in (meta['areas'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 28), children: [
                  FeePlanCard(meta['fees'] as Map?),
                  SectionTitle(tr('About you')),
                  Raised(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      ZkField(name, tr('Your name'), icon: Icons.person_rounded, validator: _required),
                      const SizedBox(height: 14),
                      ZkField(business, tr('Shop or business name (optional)'), icon: Icons.storefront_rounded),
                      const SizedBox(height: 14),
                      ZkField(email, tr('Email'), icon: Icons.alternate_email_rounded, keyboard: TextInputType.emailAddress,
                          autofill: const [AutofillHints.email],
                          validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : tr('Enter a valid email')),
                      const SizedBox(height: 14),
                      ZkField(phone, tr('Mobile number'), icon: Icons.phone_rounded, keyboard: TextInputType.phone, hint: '03xx-xxxxxxx',
                          validator: _required),
                      const SizedBox(height: 14),
                      ZkPasswordField(pass, tr('Password (at least 8 characters)'),
                          validator: (v) => (v ?? '').length < 8 ? tr('Password must be at least 8 characters') : null),
                    ]),
                  ),
                  SectionTitle(tr('Services you do')),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final cat in allCats)
                      ChoiceBox(_n(cat), selected: cats.contains(cat['id']),
                          onTap: () => setState(() => cats.contains(cat['id']) ? cats.remove(cat['id']) : cats.add(cat['id'] as String))),
                  ]),
                  SectionTitle(tr('Areas where you work')),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final a in allAreas)
                      ChoiceBox(_n(a), icon: Icons.location_on_rounded, selected: areas.contains(a['id']),
                          onTap: () => setState(() => areas.contains(a['id']) ? areas.remove(a['id']) : areas.add(a['id'] as String))),
                  ]),
                  SectionTitle(tr('Your work')),
                  Raised(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      ZkField(years, tr('Years of experience'), icon: Icons.workspace_premium_rounded, keyboard: TextInputType.number,
                          validator: (v) => int.tryParse(v ?? '') == null ? tr('Enter a number') : null),
                      const SizedBox(height: 14),
                      ZkField(fee, tr('Visit fee in rupees (optional)'), icon: Icons.payments_rounded, prefixText: 'Rs ',
                          keyboard: TextInputType.number,
                          validator: (v) => (v ?? '').trim().isEmpty || Money.tryParse(v!) != null ? null : tr('Enter a valid amount')),
                      const SizedBox(height: 14),
                      ZkField(bio, tr('A few words about your work (optional)'), icon: Icons.notes_rounded, maxLines: 3),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Text(tr('Customers see your name, services, areas and rating. Your phone number is shared only after you both agree on a rate.'),
                      style: TextStyle(color: z.sub, fontSize: 13)),
                  const SizedBox(height: 20),
                  GradButton(tr('Make my online account'), icon: Icons.how_to_reg_rounded, busy: busy, onPressed: _go),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }
}
