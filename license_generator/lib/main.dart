import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:zahi_license/zahi_license.dart';

import 'src/vault.dart';

void main() => runApp(const GeneratorApp());

/// Where the generator keeps its working folder setting.
Future<File> _configFile() async => File(p.join((await getApplicationSupportDirectory()).path, 'generator_config.json'));

Future<Directory> defaultVaultDir() async {
  Directory base;
  try {
    base = await getApplicationDocumentsDirectory();
  } catch (_) {
    // Some computers have no Documents folder; fall back to the app's own folder.
    base = await getApplicationSupportDirectory();
  }
  return Directory(p.join(base.path, 'Zahi Tech License Generator'));
}

Future<Directory> loadVaultDir() async {
  try {
    final f = await _configFile();
    if (f.existsSync()) {
      final path = (jsonDecode(await f.readAsString()) as Map)['vault'] as String?;
      if (path != null && path.isNotEmpty) return Directory(path);
    }
  } catch (_) {}
  return defaultVaultDir();
}

Future<void> saveVaultDir(Directory d) async {
  final f = await _configFile();
  await f.parent.create(recursive: true);
  await f.writeAsString(jsonEncode({'vault': d.path}));
}

class GeneratorApp extends StatelessWidget {
  final Directory? vaultDir; // tests pass a temp folder
  const GeneratorApp({super.key, this.vaultDir});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF1565C0));
    return MaterialApp(
      title: 'Zahi Tech License Generator',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      home: Root(vaultDir: vaultDir),
    );
  }
}

class Root extends StatefulWidget {
  final Directory? vaultDir;
  const Root({super.key, this.vaultDir});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  Vault? vault;
  SigningKey? key;
  Timer? _idle;
  static const idleLock = Duration(minutes: 15);

  @override
  void initState() {
    super.initState();
    (widget.vaultDir != null ? Future.value(widget.vaultDir!) : loadVaultDir()).then((d) => setState(() => vault = Vault(d)));
  }

  void _touch() {
    _idle?.cancel();
    if (key != null) _idle = Timer(idleLock, lock);
  }

  void lock() {
    _idle?.cancel();
    setState(() => key = null);
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = vault;
    if (v == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Listener(
      onPointerDown: (_) => _touch(),
      child: key == null
          ? UnlockScreen(
              vault: v,
              onUnlocked: (k) => setState(() {
                key = k;
                _touch();
              }),
              onFolderChanged: (d) async {
                if (widget.vaultDir == null) await saveVaultDir(d);
                setState(() => vault = Vault(d));
              })
          : HomeScreen(vault: v, signingKey: key!, onLock: lock),
    );
  }
}

// ---------------------------------------------------------------- unlock

class UnlockScreen extends StatefulWidget {
  final Vault vault;
  final ValueChanged<SigningKey> onUnlocked;
  final ValueChanged<Directory> onFolderChanged;
  const UnlockScreen({super.key, required this.vault, required this.onUnlocked, required this.onFolderChanged});
  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final pass = TextEditingController(), repeat = TextEditingController();
  String? error;
  bool busy = false;
  String? importText;
  String? importName;

  Future<void> _run(Future<SigningKey> Function() f) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final k = await f();
      widget.onUnlocked(k);
    } catch (e) {
      setState(() => error = e is LicenseException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pickFolder() async {
    final path = await FilePicker.getDirectoryPath(dialogTitle: 'Choose the licence generator folder');
    if (path != null) widget.onFolderChanged(Directory(path));
  }

  Future<void> _pickKeyFile() async {
    final f = await FilePicker.pickFile(dialogTitle: 'Open a Zahi Tech key file');
    if (f == null) return;
    final t = await f.xFile.readAsString();
    setState(() {
      importText = t;
      importName = f.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.vault;
    final has = v.hasKey;
    final creating = !has && importText == null;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  Text('Zahi Tech License Generator', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text('Signs offline licences for Zahi Karigar. Keep this program and its key only on your own computer.',
                      style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.folder_outlined),
                    title: const Text('Working folder'),
                    subtitle: Text(v.dir.path),
                    trailing: TextButton(onPressed: busy ? null : _pickFolder, child: const Text('Change')),
                  ),
                  const Divider(),
                  if (has) ...[
                    const Text('Enter the passphrase to unlock the signing key.'),
                  ] else if (importText != null) ...[
                    Text('Import key file "$importName". Enter its passphrase.'),
                  ] else ...[
                    const Text('No signing key in this folder yet. Create one, or import your existing key file from its backup.'),
                    const SizedBox(height: 8),
                    const Text(
                        'Important: every Zahi Karigar build trusts one key. If you lose the key or its passphrase you cannot issue licences that existing customers\' apps accept. Back up the key file to a USB drive and write the passphrase down somewhere safe.',
                        style: TextStyle(color: Color(0xFFB71C1C))),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('pass'),
                    controller: pass,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Passphrase', border: OutlineInputBorder()),
                    onSubmitted: has ? (_) => _run(() => v.unlock(pass.text)) : null,
                  ),
                  if (creating) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('repeat'),
                      controller: repeat,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Repeat passphrase', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 4),
                    Text('At least ${Vault.minPassphrase} characters.', style: Theme.of(context).textTheme.bodySmall),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: 16),
                  if (has)
                    FilledButton(onPressed: busy ? null : () => _run(() => v.unlock(pass.text)), child: const Text('Unlock'))
                  else if (importText != null) ...[
                    FilledButton(onPressed: busy ? null : () => _run(() => v.importKey(importText!, pass.text)), child: const Text('Import key')),
                    TextButton(onPressed: busy ? null : () => setState(() => importText = null), child: const Text('Cancel')),
                  ] else ...[
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () {
                              final err = Vault.checkPassphrase(pass.text, repeat.text);
                              if (err != null) {
                                setState(() => error = err);
                                return;
                              }
                              _run(() => v.createKey(pass.text));
                            },
                      child: const Text('Create new signing key'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: busy ? null : _pickKeyFile, child: const Text('Import existing key file')),
                  ],
                  if (busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- home

class HomeScreen extends StatefulWidget {
  final Vault vault;
  final SigningKey signingKey;
  final VoidCallback onLock;
  const HomeScreen({super.key, required this.vault, required this.signingKey, required this.onLock});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [
      IssuePage(vault: widget.vault, signingKey: widget.signingKey),
      RegisterPage(vault: widget.vault),
      VerifyPage(signingKey: widget.signingKey),
      KeyPage(vault: widget.vault, signingKey: widget.signingKey),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 800;
    const dest = [
      (Icons.add_card, 'Issue licence'),
      (Icons.list_alt, 'Issued licences'),
      (Icons.verified_outlined, 'Check a file'),
      (Icons.key, 'Signing key'),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text('License Generator · key ${widget.signingKey.keyId}'),
        actions: [IconButton(tooltip: 'Lock', onPressed: widget.onLock, icon: const Icon(Icons.lock_outline))],
      ),
      body: wide
          ? Row(children: [
              NavigationRail(
                selectedIndex: tab,
                labelType: NavigationRailLabelType.all,
                onDestinationSelected: (i) => setState(() => tab = i),
                destinations: [for (final d in dest) NavigationRailDestination(icon: Icon(d.$1), label: Text(d.$2))],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: pages[tab]),
            ])
          : pages[tab],
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: [for (final d in dest) NavigationDestination(icon: Icon(d.$1), label: d.$2)],
            ),
    );
  }
}

final _date = DateFormat('d MMM yyyy');
String fmtDate(DateTime? d) => d == null ? 'Never' : _date.format(d.toLocal());

const typeNames = {
  LicenseType.trial: 'Trial',
  LicenseType.timed: 'Fixed number of days',
  LicenseType.monthly: 'Monthly',
  LicenseType.annual: 'Annual',
  LicenseType.lifetime: 'Lifetime',
};
const featureNames = {
  LicenseFeature.inventory: 'Inventory',
  LicenseFeature.staff: 'Staff and payroll',
  LicenseFeature.multiUser: 'More than one user',
  LicenseFeature.reports: 'Reports',
  LicenseFeature.driveBackup: 'Google Drive backup',
  LicenseFeature.quotations: 'Quotations',
};

Future<void> openFolder(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.run('explorer', [path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [path]);
    } else {
      await Process.run('xdg-open', [path]);
    }
  } catch (_) {}
}

void snack(BuildContext context, String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

// ---------------------------------------------------------------- issue

class IssuePage extends StatefulWidget {
  final Vault vault;
  final SigningKey signingKey;
  const IssuePage({super.key, required this.vault, required this.signingKey});
  @override
  State<IssuePage> createState() => _IssuePageState();
}

class _IssuePageState extends State<IssuePage> {
  final r = IssueRequest();
  final name = TextEditingController(),
      phone = TextEditingController(),
      device = TextEditingController(),
      days = TextEditingController(text: '30'),
      users = TextEditingController(text: '0'),
      supersedes = TextEditingController(),
      note = TextEditingController();
  bool anyDevice = false;
  String? error;
  IssuedLicense? last;
  bool busy = false;

  DateTime? get _expiryPreview {
    final n = int.tryParse(days.text);
    return r.type == LicenseType.lifetime ? null : expiryFor(r.type, DateTime.now(), days: n);
  }

  Future<void> _issue() async {
    r
      ..licensee = name.text
      ..phone = phone.text
      ..deviceCode = anyDevice ? '*' : device.text
      ..days = int.tryParse(days.text)
      ..maxUsers = int.tryParse(users.text) ?? -1
      ..supersedes = supersedes.text
      ..note = note.text;
    final err = r.validate();
    if (err != null) {
      setState(() => error = err);
      return;
    }
    if (anyDevice) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                title: const Text('Licence for any device?'),
                content: const Text('This licence would work on every computer or phone it is copied to. Use it only for your own testing.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Issue anyway')),
                ],
              ));
      if (ok != true) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final out = await widget.vault.issue(widget.signingKey, r);
      setState(() => last = out);
    } catch (e) {
      setState(() => error = e is LicenseException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _saveCopy() async {
    final l = last!;
    final uri = await FilePicker.saveFile(
        dialogTitle: 'Save a copy of the licence', fileName: p.basename(l.file.path), bytes: Uint8List.fromList(utf8.encode(l.text)));
    if (uri != null && mounted) snack(context, 'Saved ${uri.toFilePath()}');
  }

  void _newForm() {
    for (final c in [name, phone, device, supersedes, note]) {
      c.clear();
    }
    setState(() {
      last = null;
      anyDevice = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = last;
    if (l != null) {
      return ListView(padding: const EdgeInsets.all(24), children: [
        Text('Licence issued', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text('${l.data.licenseId} for ${l.data.licensee}'),
        Text('Type: ${typeNames[l.data.type]} · Expires: ${fmtDate(l.data.expiresAt)}'),
        Text('Device: ${l.data.deviceCode}'),
        const SizedBox(height: 8),
        SelectableText('Saved in ${l.file.path}'),
        const SizedBox(height: 8),
        const Text('Send this .zkl file to the customer (for example on WhatsApp). In Zahi Karigar they open Settings, Licence, Activate, and choose the file.'),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: _saveCopy, icon: const Icon(Icons.save_alt), label: const Text('Save a copy')),
          OutlinedButton.icon(onPressed: () => openFolder(l.file.parent.path), icon: const Icon(Icons.folder_open), label: const Text('Open folder')),
          OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: l.text));
                snack(context, 'Licence text copied');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy licence text')),
          TextButton(onPressed: _newForm, child: const Text('Issue another')),
        ]),
      ]);
    }
    final needsDays = r.type == LicenseType.trial || r.type == LicenseType.timed;
    return ListView(padding: const EdgeInsets.all(24), children: [
      Text('Issue a licence', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      TextField(key: const Key('licensee'), controller: name, decoration: const InputDecoration(labelText: 'Customer or business name *', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(
        key: const Key('device'),
        controller: device,
        enabled: !anyDevice,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(
            labelText: 'Device code *', hintText: 'ABCD-EFGH-JKLM-NPQR', helperText: 'The customer sees it in Zahi Karigar under Settings, Licence.', border: OutlineInputBorder()),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: anyDevice,
        onChanged: (v) => setState(() => anyDevice = v ?? false),
        title: const Text('Any device (testing only)'),
      ),
      DropdownButtonFormField<String>(
        initialValue: r.type,
        decoration: const InputDecoration(labelText: 'Licence type', border: OutlineInputBorder()),
        items: [for (final t in LicenseType.all) DropdownMenuItem(value: t, child: Text(typeNames[t]!))],
        onChanged: (t) => setState(() {
          r.type = t!;
          if (t == LicenseType.trial) days.text = '14';
          if (t == LicenseType.timed) days.text = '30';
        }),
      ),
      if (needsDays) ...[
        const SizedBox(height: 12),
        TextField(
            controller: days,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Number of days', border: OutlineInputBorder())),
      ],
      const SizedBox(height: 8),
      Text('Starts today. Expires: ${fmtDate(_expiryPreview)}'),
      const SizedBox(height: 16),
      Text('Features', style: Theme.of(context).textTheme.titleMedium),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: r.features.contains(LicenseFeature.all),
        title: const Text('Everything'),
        onChanged: (v) => setState(() => r.features = v == true ? {LicenseFeature.all} : {}),
      ),
      if (!r.features.contains(LicenseFeature.all))
        for (final f in LicenseFeature.list)
          CheckboxListTile(
            contentPadding: const EdgeInsets.only(left: 24),
            value: r.features.contains(f),
            title: Text(featureNames[f]!),
            onChanged: (v) => setState(() => v == true ? r.features.add(f) : r.features.remove(f)),
          ),
      const SizedBox(height: 12),
      TextField(
          controller: users,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Maximum users', helperText: '0 means no limit', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(
          controller: supersedes,
          decoration: const InputDecoration(
              labelText: 'Replaces licence (optional)', hintText: 'ZKL-2026-XXXXXXXX', helperText: 'For renewals or moving to a new device', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)', border: OutlineInputBorder())),
      if (error != null) ...[
        const SizedBox(height: 12),
        Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
      const SizedBox(height: 16),
      FilledButton.icon(onPressed: busy ? null : _issue, icon: const Icon(Icons.draw), label: const Text('Sign and save licence')),
    ]);
  }
}

// ---------------------------------------------------------------- register

class RegisterPage extends StatefulWidget {
  final Vault vault;
  const RegisterPage({super.key, required this.vault});
  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final all = widget.vault.register().reversed.toList();
    final s = q.toLowerCase();
    final list = s.isEmpty
        ? all
        : all.where((d) => [d.licenseId, d.licensee, d.phone ?? '', d.deviceCode, d.note ?? ''].any((x) => x.toLowerCase().contains(s))).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search name, phone, device or licence id', border: OutlineInputBorder()),
            onChanged: (v) => setState(() => q = v)),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Expanded(child: Text('${list.length} of ${all.length} licences')),
          TextButton.icon(onPressed: () => openFolder(widget.vault.issuedDir.path), icon: const Icon(Icons.folder_open), label: const Text('Open folder')),
        ]),
      ),
      Expanded(
        child: list.isEmpty
            ? const Center(child: Text('No licences issued yet'))
            : ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (c, i) {
                  final d = list[i];
                  final expired = d.expiresAt != null && d.expiresAt!.isBefore(DateTime.now());
                  return ListTile(
                    title: Text('${d.licensee} · ${typeNames[d.type] ?? d.type}'),
                    subtitle: Text('${d.licenseId} · device ${d.deviceCode}${d.phone == null ? '' : ' · ${d.phone}'}\n'
                        'Issued ${fmtDate(d.issuedAt)} · expires ${fmtDate(d.expiresAt)}${d.supersedes == null ? '' : ' · replaces ${d.supersedes}'}'),
                    isThreeLine: true,
                    trailing: expired ? const Chip(label: Text('Expired')) : null,
                    onTap: () => showDialog<void>(
                        context: c,
                        builder: (cc) => AlertDialog(
                              title: Text(d.licenseId),
                              content: SingleChildScrollView(child: SelectableText(describe(d))),
                              actions: [TextButton(onPressed: () => Navigator.pop(cc), child: const Text('Close'))],
                            )),
                  );
                },
              ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- verify

class VerifyPage extends StatefulWidget {
  final SigningKey signingKey;
  const VerifyPage({super.key, required this.signingKey});
  @override
  State<VerifyPage> createState() => _VerifyPageState();
}

class _VerifyPageState extends State<VerifyPage> {
  final text = TextEditingController();
  String? result;
  bool ok = false;

  Future<void> _check() async {
    try {
      final d = await verifyLicense(text.text, {widget.signingKey.keyId: widget.signingKey.publicKey});
      setState(() {
        ok = true;
        result = 'Valid licence signed by this key.\n\n${describe(d)}';
      });
    } catch (e) {
      setState(() {
        ok = false;
        result = 'Not valid: ${e is LicenseException ? e.message : e}';
      });
    }
  }

  Future<void> _open() async {
    final f = await FilePicker.pickFile(dialogTitle: 'Open a licence file');
    if (f == null) return;
    text.text = await f.xFile.readAsString();
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(24), children: [
      Text('Check a licence file', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      const Text('Shows whether a .zkl file was signed by this key and has not been changed.'),
      const SizedBox(height: 16),
      Wrap(spacing: 8, children: [
        FilledButton.icon(onPressed: _open, icon: const Icon(Icons.file_open), label: const Text('Open file')),
        OutlinedButton(onPressed: _check, child: const Text('Check pasted text')),
      ]),
      const SizedBox(height: 12),
      TextField(controller: text, maxLines: 8, decoration: const InputDecoration(labelText: 'Or paste the licence text', border: OutlineInputBorder())),
      if (result != null) ...[
        const SizedBox(height: 16),
        SelectableText(result!, style: TextStyle(color: ok ? null : Theme.of(context).colorScheme.error)),
      ],
    ]);
  }
}

// ---------------------------------------------------------------- key

class KeyPage extends StatelessWidget {
  final Vault vault;
  final SigningKey signingKey;
  const KeyPage({super.key, required this.vault, required this.signingKey});

  @override
  Widget build(BuildContext context) {
    final build = '--dart-define=ZK_LICENSE_PUBKEYS=${signingKey.buildValue}';
    return ListView(padding: const EdgeInsets.all(24), children: [
      Text('Signing key', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text('Key id: ${signingKey.keyId}'),
      const SizedBox(height: 16),
      Text('Public key for app builds', style: Theme.of(context).textTheme.titleMedium),
      const Text('Zahi Karigar only accepts licences signed by keys it was built with. Add this to every build command. It is safe to share: it can check licences but cannot make them.'),
      const SizedBox(height: 8),
      SelectableText(build, style: const TextStyle(fontFamily: 'monospace')),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: build));
              snack(context, 'Copied');
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy')),
      ),
      const SizedBox(height: 16),
      Text('Back up the key', style: Theme.of(context).textTheme.titleMedium),
      const Text('The backup stays locked with the same passphrase. Keep it on a USB drive that is stored safely, not on a shared or cloud folder.'),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.usb),
          label: const Text('Save a backup copy'),
          onPressed: () async {
            final folder = await FilePicker.getDirectoryPath(dialogTitle: 'Choose where to save the key backup');
            if (folder == null) return;
            try {
              final f = await vault.backupKeyTo(folder);
              if (context.mounted) snack(context, 'Saved ${f.path}');
            } catch (e) {
              if (context.mounted) snack(context, e is LicenseException ? e.message : '$e');
            }
          },
        ),
      ),
      const SizedBox(height: 16),
      SelectableText('Key file: ${vault.keyFile.path}'),
    ]);
  }
}
