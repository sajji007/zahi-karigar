import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../l10n/strings.dart';
import '../../services/customer_market_service.dart';
import '../app_state.dart';
import '../common.dart';
import '../kit.dart';
import '../screens/welcome_screen.dart';
import '../theme.dart';
import 'customer_requests.dart';

CustomerMarketService cust(BuildContext c) => c.read<AppState>().s.customerMarket;

/// Icon for a service category, by its id.
IconData categoryIcon(String? id) => switch (id) {
      'cat-electrician' => Icons.electrical_services_rounded,
      'cat-plumber' => Icons.plumbing_rounded,
      'cat-ac-technician' => Icons.ac_unit_rounded,
      'cat-refrigerator-technician' => Icons.kitchen_rounded,
      'cat-solar-technician' => Icons.solar_power_rounded,
      'cat-auto-mechanic' => Icons.directions_car_rounded,
      'cat-motorcycle-mechanic' => Icons.two_wheeler_rounded,
      'cat-carpenter' => Icons.carpenter_rounded,
      'cat-painter' => Icons.format_paint_rounded,
      'cat-welder' => Icons.hardware_rounded,
      'cat-mobile-repair' => Icons.phone_android_rounded,
      'cat-computer-repair' => Icons.computer_rounded,
      'cat-cctv-technician' => Icons.videocam_rounded,
      'cat-home-appliance-repair' => Icons.blender_rounded,
      'cat-construction-services' => Icons.foundation_rounded,
      'cat-water-filtration-services' => Icons.water_drop_rounded,
      'cat-generator-repair' => Icons.bolt_rounded,
      'cat-industrial-machinery-repair' => Icons.precision_manufacturing_rounded,
      'cat-cleaning-services' => Icons.cleaning_services_rounded,
      'cat-transport-services' => Icons.local_shipping_rounded,
      'cat-tailoring-services' => Icons.checkroom_rounded,
      'cat-general-maintenance' => Icons.home_repair_service_rounded,
      _ => Icons.handyman_rounded,
    };

/// Goes up when the customer logs in or out anywhere in the customer app.
final customerLogin = ValueNotifier<int>(0);

/// Opens sign up (or log in) as a page. True when the customer is now logged in.
Future<bool> askCustomerAccount(BuildContext context, {bool signUp = true}) async {
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (c) => CustomerAuthScreen(pushed: true, startSignUp: signUp, onDone: () => Navigator.of(c).pop(true))));
  if (ok == true) customerLogin.value++;
  return ok == true;
}

/// Words people type for each service, in English, Roman Urdu and Urdu.
const _serviceWords = <String, List<String>>{
  'cat-ac-technician': ['ac', 'a.c', 'air condition', 'aircon', 'cooling', 'thanda', 'gas', 'split', 'inverter ac', 'اے سی', 'ٹھنڈا', 'گیس'],
  'cat-electrician': ['bijli', 'wiring', 'wire', 'switch', 'board', 'light', 'bulb', 'fan', 'pankha', 'ups', 'short', 'current',
      'electric', 'بجلی', 'وائرنگ', 'پنکھا', 'سوئچ', 'لائٹ', 'یو پی ایس'],
  'cat-plumber': ['nal', 'tap', 'pipe', 'leak', 'paani', 'pani', 'water tank', 'motor', 'geyser', 'gizer', 'washroom', 'flush',
      'sink', 'drain', 'gutter', 'نل', 'پائپ', 'پانی', 'گیزر', 'لیک'],
  'cat-refrigerator-technician': ['fridge', 'freezer', 'refrigerator', 'deep freezer', 'فریج', 'فریزر'],
  'cat-solar-technician': ['solar', 'panel', 'battery', 'سولر', 'پینل'],
  'cat-auto-mechanic': ['car', 'gaari', 'gari', 'engine', 'gaadi', 'گاڑی', 'کار'],
  'cat-motorcycle-mechanic': ['bike', 'motorcycle', 'motor cycle', 'cd70', 'honda', 'puncture', 'بائیک', 'موٹر سائیکل'],
  'cat-carpenter': ['wood', 'door', 'darwaza', 'furniture', 'almari', 'cupboard', 'lakri', 'carpenter', 'دروازہ', 'فرنیچر', 'لکڑی', 'الماری'],
  'cat-painter': ['paint', 'rang', 'colour', 'color', 'polish', 'رنگ', 'پینٹ'],
  'cat-welder': ['weld', 'welding', 'gate', 'grill', 'jangla', 'ویلڈنگ', 'گیٹ', 'جنگلا'],
  'cat-mobile-repair': ['mobile', 'phone', 'screen', 'charging', 'موبائل', 'فون'],
  'cat-computer-repair': ['computer', 'laptop', 'pc', 'printer', 'کمپیوٹر', 'لیپ ٹاپ'],
  'cat-cctv-technician': ['cctv', 'camera', 'dvr', 'کیمرہ'],
  'cat-home-appliance-repair': ['washing machine', 'machine', 'oven', 'microwave', 'iron', 'istri', 'blender', 'juicer', 'مشین', 'استری'],
  'cat-generator-repair': ['generator', 'genset', 'جنریٹر'],
  'cat-cleaning-services': ['clean', 'safai', 'cleaning', 'صفائی'],
  'cat-tailoring-services': ['tailor', 'darzi', 'silai', 'stitch', 'درزی', 'سلائی'],
  'cat-water-filtration-services': ['filter', 'ro plant', 'water filter', 'فلٹر'],
  'cat-construction-services': ['mistri', 'construction', 'cement', 'tiles', 'marble', 'brick', 'مستری', 'ٹائل', 'تعمیر'],
  'cat-transport-services': ['shifting', 'loader', 'truck', 'transport', 'سامان', 'شفٹنگ'],
};

/// Guesses the service from words like "AC thanda nahi kar raha" or "نل لیک". Null when nothing fits.
String? guessService(String text, Iterable<String> categoryIds) {
  final q = ' ${text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}.]+', unicode: true), ' ')} ';
  String? best;
  var bestLen = 0;
  for (final id in categoryIds) {
    for (final w in _serviceWords[id] ?? const <String>[]) {
      final hit = RegExp(r'^[a-z0-9. ]+$').hasMatch(w) ? q.contains(' $w ') : q.contains(w);
      if (hit && w.length > bestLen) {
        best = id;
        bestLen = w.length;
      }
    }
  }
  return best;
}

String nameOf(Map<String, dynamic>? row) => row == null ? '' : trName(row.cast<String, Object?>(), en: 'name_en');

/// The customer app: sign up or log in, then Home, My requests and Account.
class CustomerApp extends StatefulWidget {
  const CustomerApp({super.key});
  @override
  State<CustomerApp> createState() => _CustomerAppState();
}

class _CustomerAppState extends State<CustomerApp> {
  bool? loggedIn;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final v = await cust(context).isLoggedIn();
    if (mounted) setState(() => loggedIn = v);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    customerLogin.removeListener(_check);
    customerLogin.addListener(_check);
  }

  @override
  void dispose() {
    customerLogin.removeListener(_check);
    super.dispose();
  }

  /// Customers can look around first. An account is asked for only when they send a request.
  @override
  Widget build(BuildContext context) {
    if (loggedIn == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return CustomerShell(key: ValueKey(loggedIn), loggedIn: loggedIn!, onLoggedOut: () => setState(() => loggedIn = false));
  }
}

// ---------------------------------------------------------------- sign up / log in

class CustomerAuthScreen extends StatefulWidget {
  final VoidCallback onDone;
  /// Opened as a page (Back closes it) instead of as the first screen (Back goes to Customer or Karigar).
  final bool pushed;
  final bool startSignUp;
  const CustomerAuthScreen({super.key, required this.onDone, this.pushed = false, this.startSignUp = true});
  @override
  State<CustomerAuthScreen> createState() => _CustomerAuthScreenState();
}

class _CustomerAuthScreenState extends State<CustomerAuthScreen> {
  late bool signUp = widget.startSignUp;
  bool busy = false;
  final form = GlobalKey<FormState>();
  final name = TextEditingController(), email = TextEditingController(), phone = TextEditingController(),
      pass = TextEditingController(), login = TextEditingController();

  Future<void> _go() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    final c = cust(context);
    final ok = await guard(context, () => signUp
        ? c.signUp(name: name.text, email: email.text, phone: phone.text, password: pass.text)
        : c.logIn(login: login.text, password: pass.text));
    if (!mounted) return;
    setState(() => busy = false);
    if (ok != null) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    String? req(String? v) => (v ?? '').trim().isEmpty ? tr('Required') : null;
    return Scaffold(
      body: Column(children: [
        GradHeader(
          colors: customerColors,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconButton(
                  tooltip: tr('Back'),
                  onPressed: () => widget.pushed ? Navigator.of(context).pop(false) : app.chooseRole(null),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
              const Spacer(),
              const LangSwitch(onDark: true),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(signUp ? tr('Create your account') : tr('Welcome back'),
                      style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                  Text(signUp ? tr('Free. Only your name, mobile number and a password.') : tr('Log in to see your requests'),
                      style: TextStyle(color: Colors.white.withValues(alpha: .92), fontSize: 14.5)),
                ]),
              ),
              Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
                child: ShaderMask(
                    shaderCallback: (r) => const LinearGradient(colors: customerColors).createShader(r),
                    child: Icon(signUp ? Icons.person_add_alt_1_rounded : Icons.login_rounded, size: 38, color: Colors.white)),
              ),
            ]),
          ]),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: form,
                child: AutofillGroup(
                  child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 28), children: [
                    if (signUp) ...[
                      ZkField(name, tr('Your name'), icon: Icons.person_rounded, autofill: const [AutofillHints.name], validator: req),
                      const SizedBox(height: 14),
                      ZkField(phone, tr('Mobile number'), icon: Icons.phone_iphone_rounded, keyboard: TextInputType.phone,
                          hint: '03xx-xxxxxxx', autofill: const [AutofillHints.telephoneNumber], validator: req),
                      const SizedBox(height: 14),
                      ZkField(email, tr('Email (optional)'), icon: Icons.mail_rounded, keyboard: TextInputType.emailAddress,
                          autofill: const [AutofillHints.email],
                          validator: (v) => (v ?? '').trim().isEmpty || v!.contains('@') ? null : tr('Email address does not look right')),
                    ] else
                      ZkField(login, tr('Email or mobile number'), icon: Icons.mail_rounded, keyboard: TextInputType.emailAddress,
                          autofill: const [AutofillHints.email], validator: req),
                    const SizedBox(height: 14),
                    ZkPasswordField(pass, signUp ? tr('Password (at least 8 characters)') : tr('Password'),
                        validator: (v) => signUp && (v ?? '').length < 8
                            ? tr('Password must be at least 8 characters')
                            : (v ?? '').isEmpty ? tr('Required') : null,
                        onSubmitted: (_) => _go()),
                    if (signUp) ...[
                      const SizedBox(height: 12),
                      Row(children: [
                        const Icon(Icons.shield_rounded, size: 18, color: ZkColors.green),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(tr('Your number is shown to the karigar only after you both agree on the rate.'),
                                style: TextStyle(color: z.sub, fontSize: 13))),
                      ]),
                    ],
                    const SizedBox(height: 24),
                    GradButton(signUp ? tr('Create account') : tr('Log in'),
                        icon: Icons.arrow_forward_rounded, busy: busy, colors: customerColors, onPressed: _go),
                    const SizedBox(height: 14),
                    Center(
                      child: TextButton(
                        onPressed: () => setState(() => signUp = !signUp),
                        child: Text(signUp ? tr('Already have an account? Log in') : tr('New here? Create an account')),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- shell

class CustomerShell extends StatefulWidget {
  final bool loggedIn;
  final VoidCallback onLoggedOut;
  const CustomerShell({super.key, this.loggedIn = true, required this.onLoggedOut});
  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final lang = context.watch<AppState>().lang;
    final pages = [
      CustomerHome(onOpenRequests: () => setState(() => tab = 1)),
      widget.loggedIn ? const MyRequestsScreen() : const GuestScreen(forRequests: true),
      widget.loggedIn ? CustomerAccountScreen(onLoggedOut: widget.onLoggedOut) : const GuestScreen(forRequests: false),
    ];
    return Scaffold(
      body: KeyedSubtree(key: ValueKey('$tab-$lang'), child: pages[tab]),
      extendBody: true,
      bottomNavigationBar: ZkBottomNav(
        current: tab,
        onTap: (i) => setState(() => tab = i),
        items: [
          NavEntry(Icons.home_rounded, tr('Home')),
          NavEntry(Icons.receipt_long_rounded, tr('My requests')),
          NavEntry(Icons.person_rounded, tr('Account')),
        ],
      ),
    );
  }
}

/// My requests and Account before the customer has an account.
class GuestScreen extends StatelessWidget {
  final bool forRequests;
  const GuestScreen({super.key, required this.forRequests});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    return ListView(padding: EdgeInsets.zero, children: [
      GradHeader(
        colors: customerColors,
        child: Text(forRequests ? tr('My requests') : tr('Account'),
            style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Raised(
            padding: const EdgeInsets.all(18),
            child: Column(children: [
              Tile3D(forRequests ? Icons.receipt_long_rounded : Icons.person_add_alt_1_rounded, ZkColors.tile(forRequests ? 0 : 3), size: 64),
              const SizedBox(height: 12),
              Text(forRequests ? tr('Your requests will show here') : tr('Make a free account'),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(tr('Look around without an account. When you send your first request, we ask only your name, mobile number and a password.'),
                  textAlign: TextAlign.center, style: TextStyle(color: z.sub)),
              const SizedBox(height: 16),
              GradButton(tr('Create account'), icon: Icons.person_add_alt_1_rounded, colors: customerColors,
                  onPressed: () => askCustomerAccount(context)),
              const SizedBox(height: 8),
              TextButton(onPressed: () => askCustomerAccount(context, signUp: false), child: Text(tr('Already have an account? Log in'))),
            ]),
          ),
          if (!forRequests) ...[
            const SizedBox(height: 14),
            Raised(
              padding: EdgeInsets.zero,
              child: Column(children: [
                ListTile(
                    leading: const Icon(Icons.translate_rounded),
                    title: Text(tr('Language')),
                    trailing: Text(app.lang == 'ur' ? 'اردو' : 'English'),
                    onTap: () => app.setLanguage(app.lang == 'ur' ? 'en' : 'ur')),
                ListTile(
                    leading: const Icon(Icons.handyman_rounded),
                    title: Text(tr('I am a karigar: switch app')),
                    onTap: () => app.chooseRole(null)),
              ]),
            ),
          ],
        ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- home

class CustomerHome extends StatefulWidget {
  final VoidCallback onOpenRequests;
  const CustomerHome({super.key, required this.onOpenRequests});
  @override
  State<CustomerHome> createState() => _CustomerHomeState();
}

class _CustomerHomeState extends State<CustomerHome> {
  Map<String, dynamic>? meta;
  Map<String, dynamic> user = {};
  String? area;
  List<Map<String, dynamic>>? karigars;
  List<Map<String, dynamic>> open = [];
  Object? error;
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = cust(context);
    try {
      user = await c.savedUser();
      area = await c.savedArea();
      final m = await c.meta();
      final list = await c.search(area: area);
      List<Map<String, dynamic>> mine = [];
      try {
        mine = await c.requests(filter: 'open');
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        meta = m;
        karigars = list;
        open = mine;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  List<Map<String, dynamic>> get cats => [for (final x in (meta?['categories'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
  List<Map<String, dynamic>> get areas => [for (final x in (meta?['areas'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];

  Future<void> _pickArea() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 0, 12, 16), children: [
          Padding(padding: const EdgeInsets.all(8), child: Text(tr('Your area'), style: Theme.of(c).textTheme.titleMedium)),
          ListTile(leading: const Icon(Icons.public_rounded), title: Text(tr('All areas')), onTap: () => Navigator.pop(c, '')),
          for (final a in areas)
            ListTile(
              leading: const Icon(Icons.location_on_rounded),
              title: Text(nameOf(a)),
              subtitle: Text('${a['city']}'),
              selected: a['id'] == area,
              onTap: () => Navigator.pop(c, a['id'] as String),
            ),
        ]),
      ),
    );
    if (picked == null || !mounted) return;
    await cust(context).saveArea(picked.isEmpty ? null : picked);
    if (!mounted) return;
    setState(() {
      area = picked.isEmpty ? null : picked;
      karigars = null;
    });
    _load();
  }

  /// Smart search: "AC thanda nahi kar raha" opens AC technicians; other words search names and services.
  void _searchFor(String text) {
    final q = text.trim();
    if (q.isEmpty || meta == null) return;
    final id = guessService(q, cats.map((c) => c['id'] as String));
    final cat = id == null ? null : cats.where((c) => c['id'] == id).firstOrNull;
    if (cat != null) {
      openPage(context, KarigarListScreen(title: nameOf(cat), category: id, area: area, meta: meta!, problem: q));
    } else {
      openPage(context, KarigarListScreen(title: q, query: q, area: area, meta: meta!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final areaName = area == null ? tr('All areas') : nameOf(areas.where((a) => a['id'] == area).firstOrNull);
    final first = ((user['name'] as String?) ?? '').split(' ').first;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: EdgeInsets.zero, children: [
        GradHeader(
          colors: customerColors,
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(first.isEmpty ? tr('Assalam o Alaikum') : '${tr('Assalam o Alaikum')}, $first',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: meta == null ? null : _pickArea,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(16)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.location_on_rounded, color: Colors.white, size: 17),
                        const SizedBox(width: 4),
                        Flexible(
                            child: Text(areaName, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                        const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 20),
                      ]),
                    ),
                  ),
                ]),
              ),
              Stack(clipBehavior: Clip.none, children: [
                IconButton(
                  tooltip: tr('My requests'),
                  onPressed: widget.onOpenRequests,
                  icon: const Icon(Icons.notifications_rounded, color: Colors.white, size: 28),
                ),
                if (open.isNotEmpty) PositionedDirectional(end: 4, top: 2, child: CountBadge(open.length)),
              ]),
            ]),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(color: z.card, borderRadius: BorderRadius.circular(18),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), offset: Offset(0, 8), blurRadius: 18)]),
              child: TextField(
                controller: search,
                textInputAction: TextInputAction.search,
                onSubmitted: _searchFor,
                decoration: InputDecoration(
                  hintText: tr('Write your problem: AC not cooling, tap leaking...'),
                  prefixIcon: const Icon(Icons.search_rounded, color: ZkColors.blue),
                  filled: true,
                  fillColor: z.card,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                ),
              ),
            ),
          ]),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Raised(
              child: Column(children: [
                const Icon(Icons.wifi_off_rounded, size: 40, color: ZkColors.red),
                const SizedBox(height: 8),
                Text(errorText(error!), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh_rounded), label: Text(tr('Try again'))),
              ]),
            ),
          )
        else if (meta == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (open.isNotEmpty) ...[
                const SizedBox(height: 16),
                Raised(
                  onTap: widget.onOpenRequests,
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Tile3D(Icons.receipt_long_rounded, ZkColors.tile(0), size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(tr('You have {n} open request(s)').replaceAll('{n}', '${open.length}'),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
              ],
              SectionTitle(tr('Services')),
              LayoutBuilder(builder: (c, box) {
                final cols = (box.maxWidth / 96).floor().clamp(3, 8);
                return GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: .78,
                  children: [
                    for (final (i, cat) in cats.indexed)
                      ActionTile(categoryIcon(cat['id'] as String?), nameOf(cat), ZkColors.tile(i), size: 54,
                          onTap: () => openPage(context,
                              KarigarListScreen(title: nameOf(cat), category: cat['id'] as String, area: area, meta: meta!))),
                  ],
                );
              }),
              SectionTitle(area == null ? tr('Top karigars') : tr('Karigars in your area')),
              if (karigars == null)
                const Center(child: CircularProgressIndicator())
              else if (karigars!.isEmpty)
                Raised(child: Text(tr('No karigar is listed here yet. Try another area.'), style: TextStyle(color: z.sub)))
              else
                for (final k in karigars!.take(10))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: KarigarCard(k, meta: meta!, onTap: () => openPage(context, KarigarDetailScreen(id: k['id'] as String, meta: meta!))),
                  ),
            ]),
          ),
      ]),
    );
  }
}

/// A karigar in a list: avatar, name, rating, jobs done and visit fee.
class KarigarCard extends StatelessWidget {
  final Map<String, dynamic> k;
  final Map<String, dynamic> meta;
  final VoidCallback onTap;
  const KarigarCard(this.k, {super.key, required this.meta, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final cats = [for (final x in (meta['categories'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
    final kc = (k['categories'] as List? ?? const []).cast<String>();
    final work = cats.where((c) => kc.contains(c['id'])).map(nameOf).join(', ');
    final rating = (k['rating'] as num?)?.toDouble();
    final fee = (k['visit_fee_minor'] as num?)?.toInt() ?? 0;
    final name = (k['business_name'] as String?)?.isNotEmpty == true ? k['business_name'] as String : k['name'] as String;
    return Raised(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Initials(name, size: 54),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                  child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: z.ink, fontWeight: FontWeight.w800, fontSize: 16))),
              if (k['verified'] == true) ...[
                const SizedBox(width: 4),
                Tooltip(message: tr('Verified'), child: const Icon(Icons.verified_rounded, color: ZkColors.blue, size: 18)),
              ],
            ]),
            Text(work, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: z.sub, fontSize: 13)),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (rating != null)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Stars(rating, size: 13),
                  const SizedBox(width: 4),
                  Flexible(
                      child: Text('${rating.toStringAsFixed(1)} (${k['rating_count']})',
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: z.sub, fontSize: 12.5, fontWeight: FontWeight.w700))),
                ])
              else
                Pill(tr('New'), ZkColors.blue),
              Text('${k['jobs_done'] ?? 0} ${tr('jobs')}', maxLines: 1,
                  style: TextStyle(color: z.sub, fontSize: 12.5, fontWeight: FontWeight.w600)),
            ]),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(fee > 0 ? Money.format(fee) : tr('Free visit'),
              style: const TextStyle(color: ZkColors.orange, fontWeight: FontWeight.w800, fontSize: 15)),
          Text(tr('visit fee'), style: TextStyle(color: z.sub, fontSize: 11.5)),
        ]),
      ]),
    );
  }
}

/// Karigars for one service, a search, or an area.
class KarigarListScreen extends StatefulWidget {
  final String title;
  final String? category, query, area;
  /// What the customer wrote in the search box, so the request form starts with it.
  final String? problem;
  final Map<String, dynamic> meta;
  const KarigarListScreen({super.key, required this.title, this.category, this.query, this.area, this.problem, required this.meta});
  @override
  State<KarigarListScreen> createState() => _KarigarListScreenState();
}

class _KarigarListScreenState extends State<KarigarListScreen> {
  int token = 0;
  @override
  Widget build(BuildContext context) => GradPage(
        title: widget.title,
        subtitle: widget.problem == null ? tr('Choose a karigar and send a request') : '${tr('For')}: ${widget.problem}',
        body: RefreshIndicator(
          onRefresh: () async => setState(() => token++),
          child: AsyncView<List<Map<String, dynamic>>>(
            reloadToken: token,
            load: () => cust(context).search(category: widget.category, area: widget.area, q: widget.query),
            builder: (c, list) => list.isEmpty
                ? ListView(children: [
                    EmptyState(tr('No karigar found. Try another area or search.'), icon: Icons.person_search_rounded),
                  ])
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (c, i) => KarigarCard(list[i], meta: widget.meta,
                        onTap: () => openPage(context, KarigarDetailScreen(id: list[i]['id'] as String, meta: widget.meta, problem: widget.problem))),
                  ),
          ),
        ),
      );
}

// ---------------------------------------------------------------- account

class CustomerAccountScreen extends StatefulWidget {
  final VoidCallback onLoggedOut;
  const CustomerAccountScreen({super.key, required this.onLoggedOut});
  @override
  State<CustomerAccountScreen> createState() => _CustomerAccountScreenState();
}

class _CustomerAccountScreenState extends State<CustomerAccountScreen> {
  Map<String, dynamic> user = {};

  @override
  void initState() {
    super.initState();
    cust(context).savedUser().then((u) {
      if (mounted) setState(() => user = u);
    });
    cust(context).me().then<void>((u) {
      if (mounted) setState(() => user = u);
    }).catchError((_) {});
  }

  Future<void> _edit() async {
    final name = TextEditingController(text: user['name'] as String? ?? '');
    final email = TextEditingController(text: user['email'] as String? ?? '');
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Edit profile')),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ZkField(name, tr('Your name'), icon: Icons.person_rounded,
                validator: (v) => (v ?? '').trim().length < 2 ? tr('Required') : null),
            const SizedBox(height: 12),
            ZkField(email, tr('Email'), icon: Icons.mail_rounded, keyboard: TextInputType.emailAddress,
                validator: (v) => (v ?? '').contains('@') ? null : tr('Please enter your email address')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null, child: Text(tr('Save'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final u = await guard(context, () => cust(context).updateProfile(name: name.text, email: email.text), success: tr('Saved'));
    if (u != null && mounted) setState(() => user = u);
  }

  Future<void> _password() async {
    final old = TextEditingController(), nw = TextEditingController();
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Change password')),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ZkPasswordField(old, tr('Current password'), validator: (v) => (v ?? '').isEmpty ? tr('Required') : null),
            const SizedBox(height: 12),
            ZkPasswordField(nw, tr('New password'),
                validator: (v) => (v ?? '').length < 8 ? tr('Password must be at least 8 characters') : null),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null, child: Text(tr('Save'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await guard(context, () => cust(context).changePassword(old.text, nw.text), success: tr('Password changed'));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    final name = (user['name'] as String?) ?? '';
    Widget row(IconData icon, int tile, String text, VoidCallback onTap, {Widget? trailing}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Raised(
            onTap: onTap,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Tile3D(icon, ZkColors.tile(tile), size: 40),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: TextStyle(color: z.ink, fontWeight: FontWeight.w700, fontSize: 15.5))),
              trailing ?? Icon(Icons.chevron_right_rounded, color: z.sub),
            ]),
          ),
        );
    return ListView(padding: EdgeInsets.zero, children: [
      GradHeader(
        colors: customerColors,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
        child: Row(children: [
          Initials(name.isEmpty ? '?' : name, size: 64, colors: const [Color(0xFFFFFFFF), Color(0xFFDDE8FF)]),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
              if (user['email'] != null) Text('${user['email']}', style: TextStyle(color: Colors.white.withValues(alpha: .9))),
              if (user['phone'] != null) Text('${user['phone']}', style: TextStyle(color: Colors.white.withValues(alpha: .9))),
            ]),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
        child: Column(children: [
          row(Icons.edit_rounded, 1, tr('Edit profile'), _edit),
          row(Icons.lock_rounded, 4, tr('Change password'), _password),
          row(Icons.translate_rounded, 5, tr('Language'), () => app.setLanguage(app.lang == 'ur' ? 'en' : 'ur'),
              trailing: const LangSwitch()),
          row(Icons.dark_mode_rounded, 7, tr('Dark mode'),
              () => app.setTheme(app.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark),
              trailing: Switch(
                  value: app.themeMode == ThemeMode.dark,
                  onChanged: (v) => app.setTheme(v ? ThemeMode.dark : ThemeMode.light))),
          row(Icons.handyman_rounded, 0, tr('I am a karigar: switch app'), () async {
            if (!await confirm(context, tr('Log out and open the karigar app?'))) return;
            if (!context.mounted) return;
            await cust(context).logOut();
            await app.chooseRole(null);
          }),
          row(Icons.logout_rounded, 3, tr('Log out'), () async {
            if (!await confirm(context, tr('Log out from this phone?'))) return;
            if (!context.mounted) return;
            await cust(context).logOut();
            widget.onLoggedOut();
          }),
        ]),
      ),
    ]);
  }
}
