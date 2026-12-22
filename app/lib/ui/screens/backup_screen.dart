import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../platform/drive_backup.dart';
import '../../platform/platform.dart';
import '../../services/backup_service.dart';
import '../app_state.dart';
import '../../services/cloud_backup_service.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';
import 'market_account.dart';
import 'welcome_screen.dart' show fileSize, fmtWhen;

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  int token = 0;
  bool busy = false;

  void _reload() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  Future<Map<String, String?>> _load() async {
    final st = svc(context).settings;
    return {
      'dir': await st.get('backup_dir') ?? await PlatformInfo.defaultBackupDir(),
      'keep': await st.get('backup_keep') ?? '14',
      'auto': await st.get('auto_backup') ?? (PlatformInfo.isDesktop ? '1' : '0'),
      'last': await st.get('last_backup_at'),
      'last_file': await st.get('last_backup_file'),
      'error': await st.get('last_backup_error'),
    };
  }

  Future<T?> _busy<T>(Future<T> Function() f, {String? success}) async {
    setState(() => busy = true);
    try {
      return await guard(context, f, success: success);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Backup & Restore'))),
      body: AsyncView<Map<String, String?>>(
        reloadToken: token,
        load: _load,
        builder: (c, v) => PageList(children: [
          if (busy) const LinearProgressIndicator(),
          SectionCard(title: tr('Backup now'), children: [
            KV(tr('Backup folder'), v['dir']!),
            KV(tr('Last backup'), v['last'] == null ? tr('Never') : v['last']!.replaceFirst('T', ' ').substring(0, 16)),
            if (v['error'] != null) Text('${tr('Last error')}: ${v['error']}', style: const TextStyle(color: Colors.red)),
            const Gap(),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                icon: const Icon(Icons.backup),
                label: Text(tr('Back up now')),
                onPressed: busy || !app.can(Perm.backup) ? null : () => _backupTo(v['dir']!),
              ),
              if (PlatformInfo.isDesktop)
                OutlinedButton.icon(
                  icon: const Icon(Icons.usb),
                  label: Text(tr('Back up to USB / other folder')),
                  onPressed: busy || !app.can(Perm.backup) ? null : _backupToPicked,
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.share),
                label: Text(tr('Back up and share file')),
                onPressed: busy || !app.can(Perm.backup) ? null : () => _backupAndShare(v['dir']!),
              ),
            ]),
          ]),
          _cloudCard(app),
          if (app.can(Perm.settings) && !app.readOnly)
            SectionCard(title: tr('Automatic backup'), children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Back up automatically once a day')),
                subtitle: Text(tr('Runs after login when the last backup is older than 24 hours')),
                value: v['auto'] == '1',
                onChanged: (x) => _setSetting('auto_backup', x ? '1' : '0'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Change backup folder')),
                subtitle: Text(v['dir']!),
                trailing: const Icon(Icons.folder_open),
                onTap: PlatformInfo.isDesktop ? _pickFolder : null,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Keep automatic backups')),
                subtitle: Text(tr('Older automatic backups are deleted. Manual and safety backups are never deleted.')),
                trailing: Text(v['keep']!),
                onTap: () async {
                  final t = await askText(context, tr('Keep automatic backups'), initial: v['keep']!, keyboard: TextInputType.number);
                  final n = int.tryParse(t ?? '');
                  if (n != null && n >= 1) await _setSetting('backup_keep', '$n');
                },
              ),
            ]),
          if (app.can(Perm.restore)) _RecoveryKeyCard(),
          _driveCard(app),
          if (app.can(Perm.restore))
            SectionCard(title: tr('Restore'), children: [
              Text(tr('Restoring replaces ALL current data with the data in the backup. '
                  'A safety backup of the current data is made first. You will see what is inside the backup before anything changes.')),
              const Gap(),
              OutlinedButton.icon(
                icon: const Icon(Icons.restore),
                label: Text(tr('Restore from a backup file')),
                onPressed: busy ? null : _restoreFromFile,
              ),
            ]),
          SectionCard(title: tr('Backup history'), children: [
            AsyncView<List<Map<String, Object?>>>(
              reloadToken: token,
              load: () => svc(context).backup.history(),
              builder: (c, rows) => rows.isEmpty
                  ? Text(tr('No backups yet'))
                  : Column(children: [
                      for (final r in rows.take(30))
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(r['status'] == 'ok' ? Icons.check_circle : Icons.error,
                              color: r['status'] == 'ok' ? Colors.green : Colors.red),
                          title: Text('${(r['at'] as String).replaceFirst('T', ' ').substring(0, 16)} · ${tr(r['kind'] as String)}'),
                          subtitle: Text(r['status'] == 'ok'
                              ? '${r['file_name']} · ${((r['size_bytes'] as int? ?? 0) / 1024).toStringAsFixed(0)} KB'
                              : '${r['message'] ?? ''}'),
                          trailing: r['status'] == 'ok' && r['file_name'] != null
                              ? IconButton(
                                  tooltip: tr('Verify'),
                                  icon: const Icon(Icons.fact_check),
                                  onPressed: () => _verify(p.join(r['destination'] as String, r['file_name'] as String)),
                                )
                              : null,
                        ),
                    ]),
            ),
          ]),
        ]),
      ),
    );
  }

  Future<void> _setSetting(String k, String v) async {
    await guard(context, () => svc(context).settings.put(k, v));
    _reload();
  }

  Future<void> _pickFolder() async {
    final d = await guard(context, () => FilePicker.getDirectoryPath(dialogTitle: tr('Choose backup folder')));
    if (d != null) await _setSetting('backup_dir', d);
  }

  Future<String?> _backupTo(String dir) async {
    final f = await _busy(() => svc(context).backup.create(dir), success: tr('Backup saved'));
    _reload();
    return f;
  }

  Future<void> _backupToPicked() async {
    final d = await guard(context, () => FilePicker.getDirectoryPath(dialogTitle: tr('Choose USB drive or folder')));
    if (d != null) await _backupTo(d);
  }

  Future<void> _backupAndShare(String dir) async {
    final f = await _backupTo(dir);
    if (f == null || !mounted) return;
    // The file is useless on another phone without this key, so it is shown right here.
    if (appOf(context).can(Perm.restore)) {
      final k = await guard(context, () => svc(context).backup.recoveryKey());
      if (k == null || !mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Write down this key first')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('The backup file opens only with this key. Write it on paper. Do not send it together with the file.')),
              const Gap(14),
              SelectableText(k, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('I wrote it down'))),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    await guard(context, () => SharePlus.instance.share(ShareParams(files: [XFile(f)], title: p.basename(f))));
  }

  Future<void> _verify(String file) async {
    if (!await File(file).exists()) {
      if (!mounted) return;
      toast(context, tr('File not found. It may have been moved or deleted.'), error: true);
      return;
    }
    final ok = await _busy(() => svc(context).backup.verify(file));
    if (!mounted || ok == null) return;
    toast(context, ok ? tr('Backup is complete and readable') : tr('Backup failed the check'), error: !ok);
  }

  // ---- Cloud backup on the shop's online email account ----

  Future<(bool, String?, String?, bool, Map<String, dynamic>?)> _cloudLoad() async {
    final s = svc(context);
    final on = await s.cloudBackup.available();
    if (!on) return (false, null, null, false, null);
    final email = await s.marketplace.accountEmail() ?? await s.marketplace.accountPhone();
    final last = await s.cloudBackup.lastUpload();
    final auto = await s.cloudBackup.autoEnabled();
    Map<String, dynamic>? list;
    try {
      list = await s.cloudBackup.list();
    } catch (_) {
      list = null; // offline: still show the card
    }
    return (true, email, last, auto, list);
  }

  Widget _cloudCard(AppState app) {
    final z = ZkColors.of(context);
    return AsyncView<(bool, String?, String?, bool, Map<String, dynamic>?)>(
      reloadToken: token,
      load: _cloudLoad,
      builder: (c, v) {
        final (on, email, last, auto, list) = v;
        final owner = app.can(Perm.settings) && !app.readOnly;
        if (!on) {
          return SectionCard(title: tr('Cloud backup'), children: [
            Row(children: [
              const Tile3D(Icons.cloud_rounded, [Color(0xFF4FA8FF), Color(0xFF2962FF)], size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Text(tr('Keep a locked copy of your shop online with your email account. '
                    'On a new phone, log in with the same email to bring your shop back.')),
              ),
            ]),
            const Gap(),
            if (owner)
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  icon: const Icon(Icons.how_to_reg_rounded),
                  label: Text(tr('Make my online account')),
                  onPressed: () async {
                    if (await openPage<bool>(context, const KarigarSignupPage()) == true) _reload();
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.login_rounded),
                  label: Text(tr('I already have an account')),
                  onPressed: () async {
                    if (await openPage<bool>(context, const MarketConnectPage()) == true) _reload();
                  },
                ),
              ])
            else
              Text(tr('Only the owner can connect the online account.'), style: TextStyle(color: z.sub)),
          ]);
        }
        final backups = [for (final b in (list?['backups'] as List? ?? const [])) (b as Map).cast<String, dynamic>()];
        final hasKey = list?['has_key'] == true;
        return SectionCard(title: tr('Cloud backup'), children: [
          KV(tr('Account'), email ?? ''),
          KV(tr('Last upload'), last == null ? tr('Never') : fmtWhen(last)),
          if (list == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(tr('No internet right now. Your backups will upload when you are online.'), style: TextStyle(color: z.sub)),
            ),
          if (owner)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Upload a backup online once a day')),
              subtitle: Text(tr('Only the newest {n} online backups are kept. Each can be up to 5 MB.').replaceAll('{n}', '${CloudBackupService.keep}')),
              value: auto,
              onChanged: (x) async {
                await svc(context).cloudBackup.setAuto(x);
                _reload();
              },
            ),
          if (list != null && !hasKey && owner)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: ZkColors.amber.withValues(alpha: .12), borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                const Icon(Icons.key_rounded, color: ZkColors.amber),
                const SizedBox(width: 10),
                Expanded(child: Text(tr('Save your recovery key online too, locked with your password, so a new phone needs only your email and password.'))),
              ]),
            ),
          const Gap(8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              icon: const Icon(Icons.cloud_upload_rounded),
              label: Text(tr('Upload backup now')),
              onPressed: busy || !app.can(Perm.backup) || list == null ? null : _cloudUpload,
            ),
            if (owner && list != null)
              OutlinedButton.icon(
                icon: const Icon(Icons.key_rounded),
                label: Text(hasKey ? tr('Update key online') : tr('Save key online')),
                onPressed: busy ? null : _saveKeyOnline,
              ),
          ]),
          if (backups.isNotEmpty) ...[
            const Gap(),
            Text(tr('Online backups'), style: Theme.of(context).textTheme.titleSmall),
            for (final b in backups)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cloud_done_rounded, color: ZkColors.blue),
                title: Text(fmtWhen(b['created_at'] as String?)),
                subtitle: Text('${fileSize((b['size_bytes'] as num).toInt())}${b['device'] != null ? ' · ${b['device']}' : ''}'),
                trailing: app.can(Perm.restore)
                    ? TextButton(onPressed: busy ? null : () => _cloudRestore(b), child: Text(tr('Restore')))
                    : null,
              ),
          ],
        ]);
      },
    );
  }

  Future<void> _cloudUpload() async {
    final s = svc(context);
    final dir = await s.settings.get('backup_dir') ?? await PlatformInfo.defaultBackupDir();
    await _busy(() => s.cloudBackup.backupNow(dir, device: PlatformInfo.deviceLabel), success: tr('Backup uploaded'));
    _reload();
  }

  Future<void> _saveKeyOnline() async {
    final pass = await askText(context, tr('Your online account password'), keyboard: TextInputType.visiblePassword);
    if (pass == null || !mounted) return;
    await _busy(() => svc(context).cloudBackup.saveKeyOnline(pass), success: tr('Recovery key saved online'));
    _reload();
  }

  Future<void> _cloudRestore(Map<String, dynamic> b) async {
    final dir = p.join((await PlatformInfo.dataDir()).path, 'incoming');
    if (!mounted) return;
    final path = await _busy(() => svc(context).cloudBackup.download(b, dir));
    if (path != null) await _restore(path);
  }

  Widget _driveCard(AppState app) {
    if (!DriveBackup.supported) return const SizedBox.shrink();
    return SectionCard(title: tr('Google Drive'), children: [
      if (!DriveBackup.configured) ...[
        Text(tr('Direct Google Drive backup is not set up in this build yet. '
            'You can still use "Back up and share file" and choose Google Drive to save the backup in your own Drive.')),
      ] else ...[
        Text(tr('Backups go to YOUR own Google Drive, in the folder "Zahi Karigar Backups". '
            'Files are encrypted; Google cannot read them without your recovery key.')),
        if (DriveBackup.account != null) KV(tr('Signed in as'), DriveBackup.account!.email),
        const Gap(),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            icon: const Icon(Icons.cloud_upload),
            label: Text(tr('Back up to Google Drive')),
            onPressed: busy || !app.can(Perm.backup)
                ? null
                : () async {
                    final dir = await svc(context).settings.get('backup_dir') ?? await PlatformInfo.defaultBackupDir();
                    final f = await _backupTo(dir);
                    if (f == null || !mounted) return;
                    await _busy(() => DriveBackup.upload(f), success: tr('Uploaded to Google Drive'));
                    _reload();
                  },
          ),
          if (app.can(Perm.restore))
            OutlinedButton.icon(
              icon: const Icon(Icons.cloud_download),
              label: Text(tr('Restore from Google Drive')),
              onPressed: busy ? null : _restoreFromDrive,
            ),
          if (DriveBackup.account != null)
            TextButton(
              onPressed: () async {
                await guard(context, DriveBackup.signOut);
                _reload();
              },
              child: Text(tr('Sign out of Google')),
            ),
        ]),
      ],
    ]);
  }

  Future<void> _restoreFromDrive() async {
    final files = await _busy(DriveBackup.list);
    if (files == null || !mounted) return;
    if (files.isEmpty) {
      toast(context, tr('No backups found in your Google Drive'));
      return;
    }
    final pick = await showDialog<DriveFileInfo>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(tr('Choose a backup')), children: [
        for (final f in files)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, f),
            child: ListTile(
                title: Text(f.name), subtitle: Text(f.created?.toLocal().toString().substring(0, 16) ?? '')),
          ),
      ]),
    );
    if (pick == null || !mounted) return;
    final dir = p.join((await PlatformInfo.dataDir()).path, 'incoming');
    final path = await _busy(() => DriveBackup.download(pick, dir));
    if (path != null) await _restore(path);
  }

  Future<void> _restoreFromFile() async {
    final dir = p.join((await PlatformInfo.dataDir()).path, 'incoming');
    if (!mounted) return;
    final path = await guard(context, () => pickFileCopy(destDir: dir));
    if (path == null) return;
    if (!path.endsWith(BackupService.ext)) {
      if (mounted) toast(context, tr('Choose a Zahi Karigar backup file (.zkbak)'), error: true);
      return;
    }
    await _restore(path);
  }

  Future<void> _restore(String file) async {
    String? key;
    var pv = await _busyPreview(file, null);
    if (pv == null && mounted) {
      // Maybe the backup was made with another recovery key (another device).
      key = await askText(context, tr('Recovery key of that backup'), hint: 'XXXXX-XXXXX-XXXXX-XXXXX');
      if (key == null) return;
      pv = await _busyPreview(file, key);
    }
    if (pv == null || !mounted) return;
    final h = pv.header;
    final typed = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Restore this backup?')),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            KV(tr('Business'), '${h['business']}'),
            KV(tr('Made on'), '${h['created_at']}'.replaceFirst('T', ' ').substring(0, 16)),
            KV(tr('Last entry in it'), pv!.lastActivity.replaceFirst('T', ' ')),
            KV(tr('Check'), pv.integrityOk ? tr('OK') : tr('FAILED')),
            const Divider(),
            for (final e in pv.counts.entries) KV(tr(e.key), '${e.value}'),
            const Divider(),
            Text(tr('All current data will be replaced. A safety backup is made first.'),
                style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            const Gap(),
            Text(tr('Type RESTORE to confirm')),
            TextField(controller: typed, autofocus: true),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: pv.integrityOk ? () => Navigator.pop(c, true) : null,
            child: Text(tr('Restore')),
          ),
        ],
      ),
    );
    try {
      await File(pv.tempDbPath).parent.delete(recursive: true);
    } catch (_) {}
    if (go != true || !mounted) return;
    final app = context.read<AppState>();
    final safety = await _busy(() => app.restoreBackup(file, confirmation: typed.text, key: key));
    if (safety != null && mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Restore finished')),
          content: Text('${tr('Please log in again. Your old data was saved as a safety backup')}:\n$safety'),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('OK')))],
        ),
      );
    }
  }

  Future<BackupPreview?> _busyPreview(String file, String? key) async {
    setState(() => busy = true);
    try {
      return await svc(context).backup.preview(file, key: key);
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
      return null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class _RecoveryKeyCard extends StatefulWidget {
  @override
  State<_RecoveryKeyCard> createState() => _RecoveryKeyCardState();
}

class _RecoveryKeyCardState extends State<_RecoveryKeyCard> {
  String? key;
  @override
  Widget build(BuildContext context) {
    return SectionCard(title: tr('Backup recovery key'), children: [
      Text(tr('Every backup is locked with this key. Without it a backup cannot be opened on a new phone or computer. '
          'Write it on paper and keep it safe. Zahi Tech cannot recover it.')),
      const Gap(),
      if (key == null)
        OutlinedButton.icon(
          icon: const Icon(Icons.key),
          label: Text(tr('Show recovery key')),
          onPressed: () async {
            final ok = await confirm(context, tr('Make sure nobody else can see your screen.'), title: tr('Show recovery key'));
            if (!ok || !context.mounted) return;
            final k = await guard(context, () => svc(context).backup.recoveryKey());
            if (k != null) setState(() => key = k);
          },
        )
      else
        Row(children: [
          Expanded(child: SelectableText(key!, style: const TextStyle(fontSize: 22, fontFamily: 'monospace', letterSpacing: 2))),
          IconButton(
            tooltip: tr('Copy'),
            icon: const Icon(Icons.copy),
            onPressed: () => Clipboard.setData(ClipboardData(text: key!)),
          ),
          IconButton(tooltip: tr('Hide'), icon: const Icon(Icons.visibility_off), onPressed: () => setState(() => key = null)),
        ]),
    ]);
  }
}
