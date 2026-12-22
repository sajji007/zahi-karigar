import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/money.dart';
import '../../l10n/strings.dart';
import '../../services/base.dart' show whatsappNumber;
import '../common.dart';
import '../kit.dart';
import '../screens/welcome_screen.dart' show customerColors, fmtWhen;
import '../theme.dart';
import 'customer_app.dart';

String _rs(Object? minor) => minor == null ? '-' : Money.format((minor as num).toInt());

// ---------------------------------------------------------------- karigar profile

class KarigarDetailScreen extends StatelessWidget {
  final String id;
  final Map<String, dynamic> meta;
  final String? problem;
  const KarigarDetailScreen({super.key, required this.id, required this.meta, this.problem});

  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return Scaffold(
      body: AsyncView<Map<String, dynamic>>(
        load: () => cust(context).karigar(id),
        builder: (c, r) {
          final k = (r['karigar'] as Map).cast<String, dynamic>();
          final reviews = [for (final x in (r['reviews'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
          final cats = [for (final x in (meta['categories'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
          final areas = [for (final x in (meta['areas'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
          final kc = (k['categories'] as List? ?? const []).cast<String>();
          final ka = (k['areas'] as List? ?? const []).cast<String>();
          final name = (k['business_name'] as String?)?.isNotEmpty == true ? k['business_name'] as String : k['name'] as String;
          final rating = (k['rating'] as num?)?.toDouble();
          final fee = (k['visit_fee_minor'] as num?)?.toInt() ?? 0;
          Widget stat(String v, String l, int tile, IconData icon) => Expanded(
                child: Raised(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                  child: Column(children: [
                    Tile3D(icon, ZkColors.tile(tile), size: 36),
                    const SizedBox(height: 6),
                    Text(v, style: TextStyle(color: z.ink, fontWeight: FontWeight.w800, fontSize: 16)),
                    Text(l, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: z.sub, fontSize: 12)),
                  ]),
                ),
              );
          return Column(children: [
            Expanded(
              child: ListView(padding: EdgeInsets.zero, children: [
                GradHeader(
                  padding: const EdgeInsets.fromLTRB(8, 4, 20, 26),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    IconButton(
                        tooltip: tr('Back'),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 12),
                      child: Row(children: [
                        Initials(name, size: 72, colors: const [Colors.white, Color(0xFFFFE3D0)]),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Flexible(
                                  child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800))),
                              if (k['verified'] == true) ...[
                                const SizedBox(width: 6),
                                const Icon(Icons.verified_rounded, color: Colors.white, size: 20),
                              ],
                            ]),
                            if (k['business_name'] != null) Text('${k['name']}', style: TextStyle(color: Colors.white.withValues(alpha: .9))),
                            const SizedBox(height: 4),
                            Row(children: [
                              Container(
                                width: 9, height: 9,
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle, color: k['available'] == true ? const Color(0xFF7CF29C) : Colors.white54),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                  child: Text(k['available'] == true ? tr('Taking work now') : tr('Busy right now'),
                                      maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                            ]),
                          ]),
                        ),
                      ]),
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      stat(rating == null ? tr('New') : '$rating', tr('Rating'), 6, Icons.star_rounded),
                      const SizedBox(width: 10),
                      stat('${k['jobs_done'] ?? 0}', tr('Jobs done'), 2, Icons.task_alt_rounded),
                      const SizedBox(width: 10),
                      stat('${k['experience_years'] ?? 0}', tr('Years'), 1, Icons.workspace_premium_rounded),
                    ]),
                    if ((k['bio'] as String?)?.isNotEmpty == true) ...[
                      SectionTitle(tr('About')),
                      Raised(child: Text('${k['bio']}', style: TextStyle(color: z.ink, height: 1.4))),
                    ],
                    SectionTitle(tr('Services')),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final cat in cats.where((c) => kc.contains(c['id'])))
                        Pill(nameOf(cat), ZkColors.orange, icon: categoryIcon(cat['id'] as String?)),
                    ]),
                    SectionTitle(tr('Works in')),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final a in areas.where((a) => ka.contains(a['id']))) Pill(nameOf(a), ZkColors.blue, icon: Icons.location_on_rounded),
                    ]),
                    SectionTitle(tr('Reviews')),
                    if (reviews.isEmpty)
                      Text(tr('No reviews yet.'), style: TextStyle(color: z.sub))
                    else
                      for (final rv in reviews)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Raised(
                            padding: const EdgeInsets.all(14),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Stars((rv['stars'] as num).toDouble()),
                                const SizedBox(width: 8),
                                Text('${rv['customer_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              ]),
                              if ((rv['comment'] as String?)?.isNotEmpty == true) ...[
                                const SizedBox(height: 6),
                                Text('${rv['comment']}'),
                              ],
                            ]),
                          ),
                        ),
                  ]),
                ),
              ]),
            ),
            Container(
              decoration: BoxDecoration(color: z.card, boxShadow: const [BoxShadow(color: Color(0x1A1C2033), blurRadius: 18, offset: Offset(0, -4))]),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                  child: Row(children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(tr('Visit fee'), style: TextStyle(color: z.sub, fontSize: 12.5)),
                      Text(fee > 0 ? Money.format(fee) : tr('Free visit'),
                          style: const TextStyle(color: ZkColors.orange, fontSize: 19, fontWeight: FontWeight.w800)),
                    ]),
                    const SizedBox(width: 16),
                    Expanded(
                      child: GradButton(tr('Send request'), icon: Icons.send_rounded,
                          onPressed: k['available'] == true
                              ? () => openPage(context, RequestFormScreen(karigar: k, meta: meta, problem: problem))
                              : null),
                    ),
                  ]),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- send request

class RequestFormScreen extends StatefulWidget {
  final Map<String, dynamic> karigar;
  final Map<String, dynamic> meta;
  final String? problem;
  const RequestFormScreen({super.key, required this.karigar, required this.meta, this.problem});
  @override
  State<RequestFormScreen> createState() => _RequestFormScreenState();
}

class _RequestFormScreenState extends State<RequestFormScreen> {
  final form = GlobalKey<FormState>();
  final address = TextEditingController(), problem = TextEditingController(), offer = TextEditingController(),
      when = TextEditingController();
  String? category, area;
  String whenChoice = 'Today';
  bool busy = false;
  /// Null while checking. When false, the form also asks name, mobile number and a password.
  bool? loggedIn;
  final nameC = TextEditingController(), phoneC = TextEditingController(), passC = TextEditingController();

  late final cats = [
    for (final x in (widget.meta['categories'] as List? ?? const []))
      if ((widget.karigar['categories'] as List? ?? const []).contains((x as Map)['id'])) x.cast<String, dynamic>()
  ];
  late final areas = [
    for (final x in (widget.meta['areas'] as List? ?? const []))
      if ((widget.karigar['areas'] as List? ?? const []).contains((x as Map)['id'])) x.cast<String, dynamic>()
  ];

  @override
  void initState() {
    super.initState();
    if (cats.length == 1) category = cats.first['id'] as String;
    if (areas.length == 1) area = areas.first['id'] as String;
    if (widget.problem != null) {
      problem.text = widget.problem!;
      category ??= guessService(widget.problem!, cats.map((c) => c['id'] as String));
    }
    cust(context).isLoggedIn().then((v) {
      if (mounted) setState(() => loggedIn = v);
    });
    cust(context).savedArea().then((a) {
      if (mounted && a != null && areas.any((x) => x['id'] == a)) setState(() => area = a);
    });
  }

  Future<void> _send() async {
    if (!form.currentState!.validate()) return;
    if (category == null || area == null) {
      toast(context, tr('Choose the service and your area'), error: true);
      return;
    }
    setState(() => busy = true);
    final time = whenChoice == 'Other' ? when.text : tr(whenChoice);
    final c = cust(context);
    if (loggedIn == false) {
      // One step: make the free account and send the request together.
      final u = await guard(context, () => c.signUp(name: nameC.text, phone: phoneC.text, password: passC.text));
      if (!mounted) return;
      if (u == null) {
        setState(() => busy = false);
        return;
      }
      loggedIn = true;
      customerLogin.value++;
    }
    final b = await guard(context, () => c.sendRequest(
        karigarId: widget.karigar['id'] as String, categoryId: category!, areaId: area!, address: address.text,
        problem: problem.text, preferredTime: time, offerRupees: offer.text));
    if (!mounted) return;
    setState(() => busy = false);
    if (b != null) {
      await cust(context).saveArea(area);
      if (!mounted) return;
      toast(context, tr('Request sent. The karigar will answer soon.'));
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RequestDetailScreen(id: b['id'] as String)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final k = widget.karigar;
    final name = (k['business_name'] as String?)?.isNotEmpty == true ? k['business_name'] as String : k['name'] as String;
    return GradPage(
      title: tr('Send request'),
      subtitle: name,
      body: Form(
        key: form,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 28), children: [
              Text(tr('What work do you need?'), style: TextStyle(color: z.sub, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final c in cats)
                  ChoiceBox(nameOf(c), icon: categoryIcon(c['id'] as String?), selected: category == c['id'],
                      onTap: () => setState(() => category = c['id'] as String)),
              ]),
              const SizedBox(height: 16),
              ZkField(problem, tr('Tell the karigar the problem'), icon: Icons.build_rounded, maxLines: 3,
                  hint: tr('e.g. Ceiling fan not working, makes noise'),
                  validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
              const SizedBox(height: 16),
              Text(tr('Your area'), style: TextStyle(color: z.sub, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final a in areas)
                  ChoiceBox(nameOf(a), icon: Icons.location_on_rounded, selected: area == a['id'],
                      onTap: () => setState(() => area = a['id'] as String)),
              ]),
              const SizedBox(height: 16),
              ZkField(address, tr('Address'), icon: Icons.home_rounded, maxLines: 2, hint: tr('House, street, near...'),
                  validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
              const SizedBox(height: 16),
              Text(tr('When?'), style: TextStyle(color: z.sub, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final w in ['Today', 'Tomorrow', 'This week', 'Other'])
                  ChoiceBox(tr(w), selected: whenChoice == w, onTap: () => setState(() => whenChoice = w)),
              ]),
              if (whenChoice == 'Other') ...[
                const SizedBox(height: 10),
                ZkField(when, tr('Preferred time'), icon: Icons.schedule_rounded, hint: tr('e.g. Friday after 4 PM')),
              ],
              const SizedBox(height: 16),
              ZkField(offer, tr('Your offer in rupees (optional)'), icon: Icons.payments_rounded, prefixText: 'Rs ',
                  keyboard: TextInputType.number, hint: '1500',
                  validator: (v) => (v ?? '').trim().isEmpty || Money.tryParse(v!) != null ? null : tr('Enter a valid amount')),
              const SizedBox(height: 8),
              Text(tr('The karigar can accept your offer or send their own rate. Nothing is final until you both agree.'),
                  style: TextStyle(color: z.sub, fontSize: 13)),
              if (loggedIn == false) ...[
                const SizedBox(height: 18),
                Raised(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Tile3D(Icons.person_add_alt_1_rounded, ZkColors.tile(3), size: 40),
                      const SizedBox(width: 10),
                      Expanded(child: Text(tr('About you (free account, made with this request)'), style: const TextStyle(fontWeight: FontWeight.w800))),
                    ]),
                    const SizedBox(height: 12),
                    ZkField(nameC, tr('Your name'), icon: Icons.person_rounded,
                        validator: (v) => (v ?? '').trim().length < 2 ? tr('Required') : null),
                    const SizedBox(height: 12),
                    ZkField(phoneC, tr('Mobile number'), icon: Icons.phone_iphone_rounded, keyboard: TextInputType.phone, hint: '03xx-xxxxxxx',
                        validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
                    const SizedBox(height: 12),
                    ZkPasswordField(passC, tr('Password (at least 8 characters)'),
                        validator: (v) => (v ?? '').length < 8 ? tr('Password must be at least 8 characters') : null),
                    const SizedBox(height: 6),
                    Text(tr('Your number is shown to the karigar only after you both agree on the rate.'),
                        style: TextStyle(color: z.sub, fontSize: 12.5)),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () async {
                          if (await askCustomerAccount(context, signUp: false) && mounted) setState(() => loggedIn = true);
                        },
                        child: Text(tr('Already have an account? Log in')),
                      ),
                    ),
                  ]),
                ),
              ],
              const SizedBox(height: 22),
              GradButton(tr('Send request'), icon: Icons.send_rounded, busy: busy, onPressed: loggedIn == null ? null : _send),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- my requests

class MyRequestsScreen extends StatefulWidget {
  const MyRequestsScreen({super.key});
  @override
  State<MyRequestsScreen> createState() => _MyRequestsScreenState();
}

class _MyRequestsScreenState extends State<MyRequestsScreen> {
  String filter = 'open';
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return Column(children: [
      GradHeader(
        colors: customerColors,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('My requests'), style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Row(children: [
            for (final (f, l) in [('open', tr('Open')), ('closed', tr('Finished'))])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  label: Text(l),
                  selected: filter == f,
                  onSelected: (_) => setState(() => filter = f),
                ),
              ),
          ]),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () async => setState(() => token++),
          child: AsyncView<List<Map<String, dynamic>>>(
            reloadToken: '$filter$token',
            load: () => cust(context).requests(filter: filter),
            builder: (c, list) => list.isEmpty
                ? ListView(children: [
                    EmptyState(filter == 'open' ? tr('No open requests. Find a karigar on Home.') : tr('Nothing here yet'),
                        icon: Icons.receipt_long_rounded),
                  ])
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (c, i) {
                      final b = list[i];
                      final (st, col) = requestStatus(b['status'] as String?);
                      final k = (b['karigar'] as Map?)?.cast<String, dynamic>() ?? {};
                      final rate = b['agreed_minor'] ?? b['karigar_quote_minor'] ?? b['customer_offer_minor'];
                      return Raised(
                        padding: const EdgeInsets.all(14),
                        onTap: () async {
                          await openPage(context, RequestDetailScreen(id: b['id'] as String));
                          if (mounted) setState(() => token++);
                        },
                        child: Row(children: [
                          Tile3D(categoryIcon((b['category'] as Map?)?['id'] as String?), ZkColors.tile(i), size: 48),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(nameOf((b['category'] as Map?)?.cast<String, dynamic>()),
                                  style: TextStyle(color: z.ink, fontWeight: FontWeight.w800, fontSize: 15.5)),
                              Text('${k['business_name'] ?? k['name'] ?? ''}  ·  ${b['booking_no']}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: z.sub, fontSize: 13)),
                              const SizedBox(height: 6),
                              Pill(st, col),
                            ]),
                          ),
                          if (rate != null)
                            Text(_rs(rate), style: const TextStyle(color: ZkColors.orange, fontWeight: FontWeight.w800, fontSize: 15)),
                        ]),
                      );
                    },
                  ),
          ),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- request detail

class RequestDetailScreen extends StatefulWidget {
  final String id;
  const RequestDetailScreen({super.key, required this.id});
  @override
  State<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends State<RequestDetailScreen> {
  int token = 0;
  final msg = TextEditingController();
  int stars = 0;
  final comment = TextEditingController();
  bool busy = false;

  void _reload() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  Future<void> _act(Map<String, dynamic> b, String action) async {
    String? rupees, note;
    if (action == 'counter') {
      rupees = await askText(context, tr('Your new offer in rupees'), keyboard: TextInputType.number);
      if (rupees == null || !mounted) return;
    }
    if (!mounted) return;
    if (action == 'accept_quote' &&
        !await confirm(context, tr('Agree to {rate}? Your phone number will be shared with the karigar.').replaceAll('{rate}', _rs(b['karigar_quote_minor'])))) {
      return;
    }
    if (action == 'cancel') {
      final started = ['confirmed', 'in_progress'].contains(b['status']);
      if (!mounted) return;
      if (started) {
        note = await askText(context, tr('Why are you cancelling? (the karigar will see it)'));
        if (note == null) return;
      } else if (!await confirm(context, tr('Cancel this request?'), danger: true)) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => busy = true);
    await guard(context, () => cust(context).act(b['id'] as String, action, rupees: rupees, note: note));
    if (mounted) {
      setState(() => busy = false);
      _reload();
    }
  }

  Future<void> _send(String id) async {
    if (msg.text.trim().isEmpty) return;
    await guard(context, () => cust(context).sendMessage(id, msg.text));
    if (mounted) {
      msg.clear();
      _reload();
    }
  }

  Future<void> _review(String id) async {
    if (stars == 0) {
      toast(context, tr('Choose 1 to 5 stars'), error: true);
      return;
    }
    await guard(context, () => cust(context).review(id, stars, comment.text), success: tr('Thank you for the rating!'));
    _reload();
  }

  Future<void> _complain(String id) async {
    final t = await askComplaint(context);
    if (t == null || !mounted) return;
    await guard(context, () => cust(context).complain(id, t), success: tr('Sent to the Zahi Karigar team'));
  }

  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return Scaffold(
      body: AsyncView<Map<String, dynamic>>(
        reloadToken: token,
        load: () => cust(context).request(widget.id),
        builder: (c, b) {
          final (st, col) = requestStatus(b['status'] as String?);
          final k = (b['karigar'] as Map?)?.cast<String, dynamic>() ?? {};
          final me = (b['customer'] as Map?)?['id'];
          final can = (b['can'] as List? ?? const []).cast<String>();
          final msgs = [for (final m in (b['messages'] as List? ?? const [])) (m as Map).cast<String, dynamic>()];
          final phone = k['phone'] as String?;
          final wa = whatsappNumber(k['whatsapp'] as String? ?? phone);
          final open = ['requested', 'quoted', 'confirmed', 'in_progress'].contains(b['status']);
          Widget money(String l, Object? v, {bool strong = false}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(l, style: TextStyle(color: z.sub))),
                  Text(_rs(v), style: TextStyle(color: strong ? ZkColors.green : z.ink, fontWeight: FontWeight.w800, fontSize: strong ? 18 : 15)),
                ]),
              );
          return Column(children: [
            GradHeader(
              colors: customerColors,
              padding: const EdgeInsets.fromLTRB(8, 4, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  IconButton(
                      tooltip: tr('Back'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
                  Expanded(
                    child: Text('${b['booking_no']}', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(tooltip: tr('Refresh'), onPressed: _reload, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
                ]),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 12),
                  child: Row(children: [
                    Initials('${k['business_name'] ?? k['name'] ?? '?'}', size: 50, colors: const [Colors.white, Color(0xFFDDE8FF)]),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${k['business_name'] ?? k['name'] ?? ''}',
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                        Text(nameOf((b['category'] as Map?)?.cast<String, dynamic>()), style: TextStyle(color: Colors.white.withValues(alpha: .9))),
                      ]),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                      child: Text(st, style: TextStyle(color: col, fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
                  Raised(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(tr('Rate'), style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      money(tr('Your offer'), b['customer_offer_minor']),
                      money(tr("Karigar's rate"), b['karigar_quote_minor']),
                      if (b['agreed_minor'] != null) ...[const Divider(), money(tr('Agreed rate'), b['agreed_minor'], strong: true)],
                      if (b['final_minor'] != null) money(tr('Final bill'), b['final_minor'], strong: true),
                      if (can.isNotEmpty) const SizedBox(height: 12),
                      if (can.contains('accept_quote'))
                        GradButton('${tr('Accept')} ${_rs(b['karigar_quote_minor'])}', icon: Icons.handshake_rounded,
                            busy: busy, colors: const [Color(0xFF7CF29C), ZkColors.green], onPressed: () => _act(b, 'accept_quote')),
                      if (can.contains('counter')) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(onPressed: busy ? null : () => _act(b, 'counter'),
                            icon: const Icon(Icons.swap_horiz_rounded), label: Text(tr('Offer another rate'))),
                      ],
                      if (can.contains('cancel')) ...[
                        const SizedBox(height: 4),
                        TextButton.icon(
                            style: TextButton.styleFrom(foregroundColor: ZkColors.red),
                            onPressed: busy ? null : () => _act(b, 'cancel'),
                            icon: const Icon(Icons.close_rounded), label: Text(tr('Cancel request'))),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 12),
                  if (phone != null)
                    Raised(
                      child: Row(children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => launchUrl(Uri.parse('tel:$phone'), mode: LaunchMode.externalApplication),
                            icon: const Icon(Icons.call_rounded), label: Text(tr('Call')),
                          ),
                        ),
                        if (wa != null) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(foregroundColor: ZkColors.green),
                              onPressed: () => launchUrl(Uri.parse('https://wa.me/$wa'), mode: LaunchMode.externalApplication),
                              icon: const Icon(Icons.chat_rounded), label: Text(tr('WhatsApp')),
                            ),
                          ),
                        ],
                      ]),
                    )
                  else if (open)
                    Raised(
                      child: Row(children: [
                        const Icon(Icons.lock_rounded, color: ZkColors.blue),
                        const SizedBox(width: 10),
                        Expanded(child: Text(tr('Phone numbers are shared after you both agree on the rate.'), style: TextStyle(color: z.sub))),
                      ]),
                    ),
                  const SizedBox(height: 12),
                  Raised(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Details'), style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      _line(context, Icons.build_rounded, '${b['problem']}'),
                      _line(context, Icons.location_on_rounded, '${b['address']}, ${nameOf((b['area'] as Map?)?.cast<String, dynamic>())}'),
                      if (b['preferred_time'] != null) _line(context, Icons.schedule_rounded, '${b['preferred_time']}'),
                      _line(context, Icons.event_rounded, fmtWhen(b['created_at'] as String?)),
                      if (b['cancel_reason'] != null) _line(context, Icons.info_rounded, '${b['cancel_reason']}'),
                    ]),
                  ),
                  SectionTitle(tr('Chat')),
                  for (final m in msgs)
                    Align(
                      alignment: m['sender_id'] == me ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 320),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          gradient: m['sender_id'] == me ? const LinearGradient(colors: customerColors) : null,
                          color: m['sender_id'] == me ? null : z.card,
                          borderRadius: BorderRadius.circular(18),
                          border: m['sender_id'] == me ? null : Border.all(color: z.line),
                        ),
                        child: Text('${m['body']}', style: TextStyle(color: m['sender_id'] == me ? Colors.white : z.ink)),
                      ),
                    ),
                  if (msgs.isEmpty) Text(tr('No messages yet.'), style: TextStyle(color: z.sub)),
                  if (open) ...[
                    const SizedBox(height: 8),
                    QuickReplies(customerQuickReplies, onPick: (t) {
                      msg.text = t;
                      _send(b['id'] as String);
                    }),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: msg,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(b['id'] as String),
                          decoration: InputDecoration(hintText: tr('Write a message...'), prefixIcon: const Icon(Icons.chat_bubble_rounded)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: tr('Send'),
                        onPressed: () => _send(b['id'] as String),
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ]),
                  ],
                  if (b['status'] == 'completed' && b['reviewed'] != true) ...[
                    SectionTitle(tr('Rate the work')),
                    Raised(
                      child: Column(children: [
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          for (var i = 1; i <= 5; i++)
                            IconButton(
                              tooltip: '$i',
                              onPressed: () => setState(() => stars = i),
                              icon: Icon(stars >= i ? Icons.star_rounded : Icons.star_outline_rounded, color: ZkColors.amber, size: 38),
                            ),
                        ]),
                        const SizedBox(height: 8),
                        ZkField(comment, tr('A few words (optional)'), icon: Icons.rate_review_rounded, maxLines: 2),
                        const SizedBox(height: 14),
                        GradButton(tr('Send rating'), icon: Icons.star_rounded, onPressed: () => _review(b['id'] as String)),
                      ]),
                    ),
                  ],
                  if (b['reviewed'] == true) ...[
                    const SizedBox(height: 12),
                    Row(children: [Text(tr('Your rating')), const SizedBox(width: 8), Stars(((b['review_stars'] as num?) ?? 0).toDouble())]),
                  ],
                  if (!['requested'].contains(b['status'])) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: ZkColors.red, side: const BorderSide(color: ZkColors.red),
                          minimumSize: const Size.fromHeight(48)),
                      onPressed: () => _complain(b['id'] as String),
                      icon: const Icon(Icons.flag_rounded),
                      label: Text(tr('Complaint: tell the Zahi Karigar team')),
                    ),
                  ],
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _line(BuildContext c, IconData i, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, size: 20, color: ZkColors.blue),
          const SizedBox(width: 10),
          Expanded(child: Text(t)),
        ]),
      );
}
