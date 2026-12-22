import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../core/errors.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../platform/platform.dart';
import '../../services/backup_service.dart';
import '../../services/base.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';

/// Language switch used on the first screens: two small pills.
class LangSwitch extends StatelessWidget {
  final bool onDark;
  const LangSwitch({super.key, this.onDark = false});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    Widget pill(String code, String text) {
      final on = app.lang == code;
      return GestureDetector(
        onTap: () => app.setLanguage(code),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(gradient: on ? ZkColors.grad : null, borderRadius: BorderRadius.circular(16)),
          child: Text(text,
              style: TextStyle(
                  color: on ? Colors.white : (onDark ? Colors.white : z.sub), fontWeight: FontWeight.w800,
                  fontFamily: code == 'ur' ? 'NotoNaskh' : 'Inter')),
        ),
      );
    }

    return Semantics(
      label: tr('Switch language'),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: onDark ? Colors.white.withValues(alpha: .2) : z.card,
            borderRadius: BorderRadius.circular(20),
            border: onDark ? null : Border.all(color: z.fieldLine)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [pill('ur', 'اردو'), pill('en', 'EN')]),
      ),
    );
  }
}

Widget _bubble(double s, double o) =>
    Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: o)));

/// Big gradient card with a white icon box, used to pick customer or karigar.
class RoleCard extends StatelessWidget {
  final List<Color> colors;
  final IconData icon;
  final String title, subtitle, action;
  final VoidCallback onTap;
  const RoleCard({super.key, required this.colors, required this.icon, required this.title, required this.subtitle,
      required this.action, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: title,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
              boxShadow: [BoxShadow(color: colors.last.withValues(alpha: .4), offset: const Offset(0, 14), blurRadius: 24)],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              PositionedDirectional(end: -30, top: -30, child: _bubble(150, .14)),
              PositionedDirectional(start: -20, bottom: -40, child: _bubble(110, .10)),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(subtitle, style: TextStyle(color: Colors.white.withValues(alpha: .92), fontSize: 14, height: 1.3)),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(action, style: TextStyle(color: colors.last, fontWeight: FontWeight.w800)),
                          const SizedBox(width: 4),
                          Icon(Directionality.of(context) == TextDirection.rtl ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded,
                              size: 18, color: colors.last),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: const [BoxShadow(color: Color(0x33000000), offset: Offset(0, 10), blurRadius: 18)],
                    ),
                    child: ShaderMask(
                      shaderCallback: (r) => LinearGradient(colors: colors).createShader(r),
                      child: Icon(icon, size: 52, color: Colors.white),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      );
}

const customerColors = [Color(0xFF4FA8FF), Color(0xFF2962FF)];
const karigarColors = [ZkColors.orange, ZkColors.pink];

/// First screen on a new install: who is using the app?
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(padding: const EdgeInsets.fromLTRB(22, 12, 22, 24), children: [
              Row(children: [
                Tile3D(Icons.handyman_rounded, ZkColors.tile(0), size: 42),
                const SizedBox(width: 10),
                Expanded(
                    child: Text('Zahi Karigar',
                        style: TextStyle(color: z.ink, fontSize: 19, fontWeight: FontWeight.w800, fontFamily: 'Inter'))),
                const LangSwitch(),
              ]),
              const SizedBox(height: 26),
              Text(tr('Welcome! Who are you?'), style: TextStyle(color: z.ink, fontSize: 26, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(tr('Choose once. Each has its own simple app.'), style: TextStyle(color: z.sub, fontSize: 15)),
              const SizedBox(height: 22),
              RoleCard(
                colors: customerColors,
                icon: Icons.person_search_rounded,
                title: tr('I am a Customer'),
                subtitle: tr('Find AC, electrician, plumber and more near you'),
                action: tr('Continue'),
                onTap: () => app.chooseRole('customer'),
              ),
              const SizedBox(height: 18),
              RoleCard(
                colors: karigarColors,
                icon: Icons.handyman_rounded,
                title: tr('I am a Karigar'),
                subtitle: tr('Get new work online and run your shop with the app'),
                action: tr('Continue'),
                onTap: () => app.chooseRole('karigar'),
              ),
              const SizedBox(height: 24),
              Row(children: [
                for (final (i, st) in [
                  (Icons.search_rounded, tr('Find'), 1),
                  (Icons.handshake_rounded, tr('Agree rate'), 0),
                  (Icons.star_rounded, tr('Work + rating'), 6),
                ].indexed) ...[
                  if (i > 0)
                    Expanded(
                        child: Container(
                            height: 3, margin: const EdgeInsets.only(bottom: 22), color: ZkColors.orange.withValues(alpha: .25))),
                  Flexible(
                    flex: 3,
                    child: Column(children: [
                      Tile3D(st.$1, ZkColors.tile(st.$3), size: 40),
                      const SizedBox(height: 4),
                      Text(st.$2,
                          maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: z.sub, fontSize: 12, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ],
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Karigar's first step: set up a new shop, or bring back a shop from an
/// online backup or a backup file (new phone, computer, or a fresh install).
class KarigarStartScreen extends StatelessWidget {
  final VoidCallback onNewShop;
  const KarigarStartScreen({super.key, required this.onNewShop});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    Widget option(IconData icon, int tile, String title, String sub, VoidCallback onTap) => Raised(
          onTap: onTap,
          child: Row(children: [
            Tile3D(icon, ZkColors.tile(tile), size: 54),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(color: z.ink, fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(color: z.sub, fontSize: 13.5)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: z.sub),
          ]),
        );
    return Scaffold(
      body: Column(children: [
        GradHeader(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconButton(
                  tooltip: tr('Back'),
                  onPressed: () => app.chooseRole(null),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
              const Spacer(),
              const LangSwitch(onDark: true),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Karigar app'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                  Text(tr('Jobs, bills, khata and online orders'),
                      style: TextStyle(color: Colors.white.withValues(alpha: .92), fontSize: 14.5)),
                ]),
              ),
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                child: ShaderMask(
                    shaderCallback: (r) => ZkColors.grad.createShader(r),
                    child: const Icon(Icons.storefront_rounded, size: 40, color: Colors.white)),
              ),
            ]),
          ]),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(padding: const EdgeInsets.all(20), children: [
                option(Icons.add_business_rounded, 0, tr('Set up my shop'), tr('New here? It takes 2 minutes.'), onNewShop),
                const SizedBox(height: 14),
                option(Icons.cloud_download_rounded, 1, tr('Bring back my shop from online backup'),
                    tr('New phone or computer? Log in with your email.'), () => openPage(context, const CloudRestoreScreen())),
                const SizedBox(height: 14),
                option(Icons.folder_zip_rounded, 2, tr('Bring back my shop from a backup file'),
                    tr('Choose the .zkbak file you saved on WhatsApp, Drive or USB.'), () => openPage(context, const FileRestoreScreen())),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Fresh install: choose a backup file, type its recovery key, and the shop is back.
class FileRestoreScreen extends StatefulWidget {
  /// Picks the file and gives its path; only tests replace it.
  final Future<String?> Function()? pick;
  const FileRestoreScreen({super.key, this.pick});
  @override
  State<FileRestoreScreen> createState() => _FileRestoreScreenState();
}

class _FileRestoreScreenState extends State<FileRestoreScreen> {
  final key = TextEditingController();
  final form = GlobalKey<FormState>();
  String? file;
  Map<String, Object?>? header;
  bool busy = false;

  @override
  void dispose() {
    key.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    await guard(context, () async {
      final path = widget.pick != null
          ? await widget.pick!()
          : await pickFileCopy(destDir: p.join((await PlatformInfo.dataDir()).path, 'incoming'));
      if (path == null) return;
      Map<String, Object?> h;
      try {
        h = BackupService.readHeader(await File(path).readAsBytes());
      } catch (_) {
        throw BusinessException('Choose a Zahi Karigar backup file (.zkbak)');
      }
      if (mounted) {
        setState(() {
          file = path;
          header = h;
        });
      }
    });
  }

  Future<void> _restore(AppState app) async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    await guard(context, () async {
      await app.restoreOnNewDevice(file!, key.text.trim());
      await app.chooseRole('karigar');
    }, success: tr('Shop restored. Please log in.'));
    if (!mounted) return;
    setState(() => busy = false);
    if (app.setupDone) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return GradPage(
      title: tr('Restore from a backup file'),
      subtitle: tr('Your customers, jobs, bills and khata come back'),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(20), children: [
            RowCard(
              leading: SoftIcon(header == null ? Icons.folder_open_rounded : Icons.task_alt_rounded,
                  color: header == null ? ZkColors.orange : ZkColors.green2),
              title: Text(header == null ? tr('Choose the backup file') : '${header!['business']}'),
              subtitle: Text(header == null
                  ? tr('Save it on this phone first. Its name ends with .zkbak')
                  : '${tr('Made on')} ${fmtWhen(header!['created_at'] as String?)}'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: busy ? null : _pick,
            ),
            if (header != null) ...[
              const SizedBox(height: 14),
              Form(
                key: form,
                child: ZkField(key, tr('Backup Recovery Key'), icon: Icons.key_rounded, hint: 'XXXXX-XXXXX-XXXXX-XXXXX',
                    validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
              ),
              const SizedBox(height: 22),
              GradButton(tr('Restore this backup'), icon: Icons.restore_rounded, busy: busy, onPressed: () => _restore(app)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// New phone or computer: log in to the online karigar account, pick a
/// backup and restore it. The recovery key comes from the account when it
/// was saved online; otherwise the owner types it.
class CloudRestoreScreen extends StatefulWidget {
  const CloudRestoreScreen({super.key});
  @override
  State<CloudRestoreScreen> createState() => _CloudRestoreScreenState();
}

class _CloudRestoreScreenState extends State<CloudRestoreScreen> {
  final email = TextEditingController(), pass = TextEditingController(), key = TextEditingController();
  final form = GlobalKey<FormState>();
  List<Map<String, dynamic>>? backups;
  bool hasKey = false;
  bool busy = false;
  String? picked;

  Future<void> _login(AppState app) async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    final r = await guard(context, () async {
      final s = app.s;
      s.ctx.session = Session.system({Perm.restore, Perm.backup, Perm.settings});
      try {
        await s.marketplace.connect(url: await s.marketplace.serverUrl(), email: email.text, password: pass.text);
        return await s.cloudBackup.list();
      } finally {
        s.ctx.session = null;
      }
    });
    if (!mounted) return;
    setState(() {
      busy = false;
      if (r != null) {
        backups = [for (final b in (r['backups'] as List? ?? const [])) (b as Map).cast<String, dynamic>()];
        hasKey = r['has_key'] == true;
        picked = backups!.isEmpty ? null : backups!.first['id'] as String;
      }
    });
  }

  Future<void> _restore(AppState app) async {
    final b = backups!.firstWhere((x) => x['id'] == picked);
    setState(() => busy = true);
    await guard(context, () async {
      final s = app.s;
      s.ctx.session = Session.system({Perm.restore, Perm.backup, Perm.settings});
      String file;
      String? recovery;
      try {
        file = await s.cloudBackup.download(b, (await Directory.systemTemp.createTemp('zkcloud')).path);
        recovery = key.text.trim().isNotEmpty ? key.text.trim() : await s.cloudBackup.keyFromOnline(pass.text);
      } finally {
        s.ctx.session = null;
      }
      if (recovery == null) throw BusinessException('Type your Backup Recovery Key. It was not saved online.');
      await app.restoreOnNewDevice(file, recovery);
      // The restored shop is a karigar shop.
      await app.chooseRole('karigar');
    }, success: tr('Shop restored. Please log in.'));
    if (mounted) {
      setState(() => busy = false);
      if (app.setupDone) Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    return GradPage(
      title: tr('Restore from online backup'),
      subtitle: tr('Log in with your karigar email'),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(20), children: [
            if (backups == null)
              Form(
                key: form,
                child: AutofillGroup(
                  child: Column(children: [
                    ZkField(email, tr('Email'), icon: Icons.mail_rounded, keyboard: TextInputType.emailAddress,
                        autofill: const [AutofillHints.email],
                        validator: (v) => (v ?? '').contains('@') ? null : tr('Please enter your email address')),
                    const SizedBox(height: 14),
                    ZkPasswordField(pass, tr('Password'),
                        validator: (v) => (v ?? '').isEmpty ? tr('Required') : null, onSubmitted: (_) => _login(app)),
                    const SizedBox(height: 22),
                    GradButton(tr('Log in'), icon: Icons.login_rounded, busy: busy, onPressed: () => _login(app)),
                  ]),
                ),
              )
            else if (backups!.isEmpty)
              Raised(child: Text(tr('No online backup found for this account yet.'), style: TextStyle(color: z.sub)))
            else ...[
              Text(tr('Choose a backup'), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              RadioGroup<String>(
                groupValue: picked,
                onChanged: (v) => setState(() => picked = v),
                child: Column(children: [
                  for (final b in backups!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Raised(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: RadioListTile<String>(
                          value: b['id'] as String,
                          title: Text(fmtWhen(b['created_at'] as String?)),
                          subtitle: Text('${b['device'] ?? ''}  ·  ${fileSize((b['size_bytes'] as num).toInt())}'),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              ZkField(key, hasKey ? tr('Backup Recovery Key (optional)') : tr('Backup Recovery Key'),
                  icon: Icons.key_rounded,
                  hint: hasKey ? tr('Saved online. Leave empty to use it.') : 'ABCD-EFGH-...'),
              const SizedBox(height: 22),
              GradButton(tr('Restore this backup'), icon: Icons.restore_rounded, busy: busy,
                  onPressed: picked == null ? null : () => _restore(app)),
            ],
          ]),
        ),
      ),
    );
  }
}

String fileSize(int b) => b > 1024 * 1024 ? '${(b / 1024 / 1024).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';

/// "14 Dec 2026, 3:05 PM" in local time from an ISO UTC time.
String fmtWhen(String? iso) {
  final d = DateTime.tryParse(iso ?? '')?.toLocal();
  if (d == null) return '-';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  if (L10n.isUrdu) return niceDate(d.toIso8601String().substring(0, 16));
  return '${d.day} ${m[d.month - 1]} ${d.year}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}
