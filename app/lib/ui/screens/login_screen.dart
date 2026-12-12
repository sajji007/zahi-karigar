import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/strings.dart';
import '../app_state.dart';
import '../common.dart';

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
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AsyncView<List<Map<String, Object?>>>(
              load: app.s.auth.loginUsers,
              builder: (c, users) {
                if (widget.lockMode) user ??= users.where((u) => u['id'] == app.lockedUserId).firstOrNull;
                user ??= users.length == 1 ? users.first : null;
                final hasPin = (user?['has_pin'] as int? ?? 0) == 1;
                if (!hasPin) usePin = false;
                return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Icon(widget.lockMode ? Icons.lock : Icons.handyman, size: 64, color: Theme.of(context).colorScheme.primary),
                  const Gap(),
                  Text(app.businessName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
                  Text(widget.lockMode ? tr('Locked. Enter your PIN or password.') : tr('Please log in'), textAlign: TextAlign.center),
                  const Gap(24),
                  dropdown<String>(
                    label: tr('User'),
                    value: user?['id'] as String?,
                    items: {for (final u in users) u['id'] as String: u['display_name'] as String},
                    onChanged: (v) => setState(() => user = users.firstWhere((u) => u['id'] == v)),
                  ),
                  const Gap(),
                  if (hasPin)
                    SegmentedButton<bool>(
                      segments: [ButtonSegment(value: false, label: Text(tr('Password'))), ButtonSegment(value: true, label: Text(tr('PIN')))],
                      selected: {usePin},
                      onSelectionChanged: (v) => setState(() => usePin = v.first),
                    ),
                  const Gap(),
                  TextField(
                    controller: secret,
                    obscureText: true,
                    autofocus: true,
                    keyboardType: usePin ? TextInputType.number : TextInputType.visiblePassword,
                    decoration: InputDecoration(labelText: usePin ? tr('PIN') : tr('Password'), prefixIcon: const Icon(Icons.key)),
                    onSubmitted: (_) => _go(app),
                  ),
                  const Gap(),
                  FilledButton.icon(
                    onPressed: busy ? null : () => _go(app),
                    icon: const Icon(Icons.login),
                    label: Text(widget.lockMode ? tr('Unlock') : tr('Log in')),
                  ),
                  if (widget.lockMode) TextButton(onPressed: app.logout, child: Text(tr('Switch user'))),
                  const Gap(),
                  Text(tr('Forgot the password? The Owner can reset it from Users. If the Owner password is lost, contact Zahi Tech support.'),
                      textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                ]);
              },
            ),
          ),
        ),
      ),
    );
  }
}
