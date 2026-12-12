import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Google OAuth "Web application" client id of the Zahi Tech Google Cloud
/// project, passed at build time:
///   flutter build apk --dart-define=ZK_GOOGLE_SERVER_CLIENT_ID=xxxx.apps.googleusercontent.com
/// A client id is not a secret. It identifies the app, not a Drive account:
/// every customer signs in with their OWN Google account and backups go to
/// their own Drive. See docs/GOOGLE_DRIVE_SETUP.md.
const _serverClientId = String.fromEnvironment('ZK_GOOGLE_SERVER_CLIENT_ID');

/// drive.file: the app can only see files it created itself.
const _scopes = [drive.DriveApi.driveFileScope];
const folderName = 'Zahi Karigar Backups';

class _BearerClient extends http.BaseClient {
  final String token;
  final http.Client _inner = http.Client();
  _BearerClient(this.token);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['Authorization'] = 'Bearer $token';
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

class DriveFileInfo {
  final String id;
  final String name;
  final int? size;
  final DateTime? created;
  DriveFileInfo(this.id, this.name, this.size, this.created);
}

/// Manual backup to the customer's own Google Drive (Android).
///
/// NOT VERIFIED ON A DEVICE: needs a Google Cloud OAuth client registered
/// for the app's package name and signing certificate. Without it the
/// screen shows "not set up" and the share-to-Drive option still works.
class DriveBackup {
  DriveBackup._();
  static bool get supported => Platform.isAndroid;
  static bool get configured => _serverClientId.isNotEmpty;
  static bool _initDone = false;
  static GoogleSignInAccount? account;

  static Future<void> _init() async {
    if (_initDone) return;
    await GoogleSignIn.instance.initialize(serverClientId: _serverClientId);
    _initDone = true;
  }

  static void _check() {
    if (!supported) throw StateError('Google Drive backup is available in the Android app');
    if (!configured) throw StateError('Google Drive is not set up in this build');
  }

  static Future<GoogleSignInAccount> signIn() async {
    _check();
    await _init();
    account = await GoogleSignIn.instance.authenticate(scopeHint: _scopes);
    return account!;
  }

  static Future<void> signOut() async {
    if (!supported || !configured) return;
    await _init();
    await GoogleSignIn.instance.signOut();
    account = null;
  }

  static Future<(drive.DriveApi, http.Client)> _api() async {
    final a = account ?? await signIn();
    final auth = await a.authorizationClient.authorizeScopes(_scopes);
    final c = _BearerClient(auth.accessToken);
    return (drive.DriveApi(c), c as http.Client);
  }

  static Future<String> _folder(drive.DriveApi api) async {
    final r = await api.files.list(
        q: "mimeType='application/vnd.google-apps.folder' and name='$folderName' and trashed=false",
        spaces: 'drive',
        $fields: 'files(id,name)');
    final found = r.files ?? const [];
    if (found.isNotEmpty) return found.first.id!;
    final f = await api.files.create(
        drive.File()
          ..name = folderName
          ..mimeType = 'application/vnd.google-apps.folder',
        $fields: 'id');
    return f.id!;
  }

  /// Uploads one encrypted .zkbak file. Returns the Drive file id.
  static Future<String> upload(String path) async {
    final (api, c) = await _api();
    try {
      final folder = await _folder(api);
      final file = File(path);
      final res = await api.files.create(
        drive.File()
          ..name = p.basename(path)
          ..parents = [folder],
        uploadMedia: drive.Media(file.openRead(), await file.length()),
        $fields: 'id,name',
      );
      return res.id!;
    } finally {
      c.close();
    }
  }

  static Future<List<DriveFileInfo>> list() async {
    final (api, c) = await _api();
    try {
      final folder = await _folder(api);
      final r = await api.files.list(
          q: "'$folder' in parents and trashed=false",
          orderBy: 'createdTime desc',
          spaces: 'drive',
          $fields: 'files(id,name,size,createdTime)');
      return [
        for (final f in r.files ?? const <drive.File>[])
          DriveFileInfo(f.id!, f.name ?? '', int.tryParse(f.size ?? ''), f.createdTime),
      ];
    } finally {
      c.close();
    }
  }

  /// Downloads a backup into [destDir] and returns the local path. The file
  /// is only restored after the normal preview and typed confirmation.
  static Future<String> download(DriveFileInfo f, String destDir) async {
    final (api, c) = await _api();
    try {
      final media = await api.files.get(f.id, downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
      await Directory(destDir).create(recursive: true);
      final out = File(p.join(destDir, p.basename(f.name)));
      final sink = out.openWrite();
      await media.stream.pipe(sink);
      return out.path;
    } finally {
      c.close();
    }
  }
}
