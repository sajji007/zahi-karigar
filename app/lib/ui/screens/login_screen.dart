import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/strings.dart';
import '../app_state.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';

class LoginScreen extends StatefulWidget {
  final bool lockMode;
  const LoginScreen({super.key, this.lockMode = false});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  Map<String, Object?>? user;
  bool usePin = false;
  final secret = TextEditingController();
  bool busy = false;

  Future<void> _go(AppState app) async {
    if (user == null || secret.text.isEmpty) return;
    setState(() => busy = true);
    final session = await guard(context, () => usePin
        ? app.s.auth.loginWithPin(user!['id'] as String, secret.text)
        : app.s.auth.login(user!['username'] as String, secret.text));
    if (!mounted) return;
    setState(() => busy = false);
    secret.clear();
    if (session != null) app.login(session);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final z = ZkColors.of(context);
    return Scaffold(
      body: AsyncView<List<Map<String, Object?>>>(
        load: app.s.auth.loginUsers,
        builder: (c, users) {
          if (widget.lockMode) user ??= users.where((u) => u['id'] == app.lockedUserId).firstOrNull;
          user ??= users.length == 1 ? users.first : null;
          final hasPin = (user?['has_pin'] as int? ?? 0) == 1;
          if (!hasPin) usePin = false;
          return ListView(padding: EdgeInsets.zero, children: [
            GradHeader(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
              child: Column(children: [
                Container(
                  width: 84, height: 84,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .22),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: .6), width: 2),
                  ),
                  child: Icon(widget.lockMode ? Icons.lock_rounded : Icons.handyman_rounded, size: 44, color: Colors.white),
                ),
                const SizedBox(height: 14),
                Text(app.businessName, textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(widget.lockMode ? tr('Locked. Enter your PIN or password.') : tr('Please log in'),
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .92))),
              ]),
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (users.length > 1 && !widget.lockMode) ...[
                      Text(tr('Who is logging in?'), style: TextStyle(color: z.sub, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      Wrap(spacing: 10, runSpacing: 10, children: [
                        for (final u in users)
                          ChoiceBox(u['display_name'] as String, icon: Icons.person_rounded, selected: user?['id'] == u['id'],
                              onTap: () => setState(() => user = u)),
                      ]),
                      const SizedBox(height: 18),
                    ] else if (user != null) ...[
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Initials(user!['display_name'] as String, size: 40),
                        const SizedBox(width: 10),
                        Text(user!['display_name'] as String, style: TextStyle(color: z.ink, fontSize: 17, fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 18),
                    ],
                    if (hasPin) ...[
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(value: false, label: Text(tr('Password')), icon: const Icon(Icons.password_rounded)),
                          ButtonSegment(value: true, label: Text(tr('PIN')), icon: const Icon(Icons.dialpad_rounded)),
                        ],
                        selected: {usePin},
                        onSelectionChanged: (v) => setState(() => usePin = v.first),
                      ),
                      const SizedBox(height: 16),
                    ],
                    ZkPasswordField(
                      secret,
                      usePin ? tr('PIN') : tr('Password'),
                      key: ValueKey(usePin),
                      autofocus: true,
                      icon: usePin ? Icons.dialpad_rounded : Icons.key_rounded,
                      keyboard: usePin ? TextInputType.number : null,
                      onSubmitted: (_) => _go(app),
                    ),
                    const SizedBox(height: 22),
                    GradButton(widget.lockMode ? tr('Unlock') : tr('Log in'),
                        icon: Icons.login_rounded, busy: busy, onPressed: user == null ? null : () => _go(app)),
                    if (widget.lockMode) ...[
                      const SizedBox(height: 8),
                      TextButton(onPressed: app.logout, child: Text(tr('Switch user'))),
                    ],
                    const SizedBox(height: 18),
                    Text(tr('Forgot the password? The Owner can reset it from Users. If the Owner password is lost, contact Zahi Tech support.'),
                        textAlign: TextAlign.center, style: TextStyle(color: z.sub, fontSize: 12.5)),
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
