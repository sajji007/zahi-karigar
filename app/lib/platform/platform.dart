import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zahi_license/zahi_license.dart';

import '../core/ids.dart';

/// Everything that differs between Android and Windows lives here.
class PlatformInfo {
  PlatformInfo._();

  static bool get isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  static bool get isAndroid => Platform.isAndroid;
  /// Short name of this device kind, shown next to online backups.
  static String get deviceLabel => isAndroid ? 'Android' : Platform.isWindows ? 'Windows' : Platform.operatingSystem;
  static String get edition => isAndroid ? 'Zahi Karigar Mobile' : 'Zahi Karigar Pro';

  static DatabaseFactory databaseFactory() {
    if (isDesktop) {
      sqfliteFfiInit();
      return databaseFactoryFfi;
    }
    return sqflite.databaseFactory;
  }

  /// Private app folder: AppData\Roaming\pk.zahitech\... on Windows,
  /// the app's internal storage on Android.
  static Future<Directory> dataDir() async {
    final d = isAndroid ? await getApplicationDocumentsDirectory() : await getApplicationSupportDirectory();
    await d.create(recursive: true);
    return d;
  }

  static Future<String> databasePath() async => p.join((await dataDir()).path, 'zahi_karigar.db');

  static Future<String> photosDir() async {
    final d = Directory(p.join((await dataDir()).path, 'photos'));
    await d.create(recursive: true);
    return d.path;
  }

  static Future<String> exportsDir() async {
    Directory? base;
    if (isDesktop) {
      base = await getDownloadsDirectory();
    } else {
      base = await getExternalStorageDirectory();
    }
    base ??= await dataDir();
    final d = Directory(p.join(base.path, 'Zahi Karigar'));
    await d.create(recursive: true);
    return d.path;
  }

  /// Default backup folder. Windows prefers E:\ZahiKarigar Backups.
  static Future<String> defaultBackupDir() async {
    if (Platform.isWindows) {
      if (Directory('E:\\').existsSync()) return 'E:\\ZahiKarigar Backups';
      final docs = await getApplicationDocumentsDirectory();
      return p.join(docs.path, 'ZahiKarigar Backups');
    }
    if (isAndroid) {
      final ext = await getExternalStorageDirectory();
      return p.join((ext ?? await dataDir()).path, 'Backups');
    }
    return p.join((await dataDir()).path, 'Backups');
  }

  /// Device code shown to Zahi Tech for activation.
  /// Windows: the machine id (survives reinstalling the app).
  /// Android: an install id kept in a file OUTSIDE the database, so a backup
  /// restored on another phone does not carry this phone's licence.
  static Future<String> deviceCode() async {
    final info = DeviceInfoPlugin();
    String raw;
    if (Platform.isWindows) {
      final w = await info.windowsInfo;
      raw = 'win:${w.deviceId}:${w.computerName}';
    } else if (Platform.isLinux) {
      final l = await info.linuxInfo;
      raw = 'linux:${l.machineId ?? l.id}';
    } else {
      final f = File(p.join((await getApplicationSupportDirectory()).path, '.install_id'));
      if (!await f.exists()) {
        await f.parent.create(recursive: true);
        await f.writeAsString(newId());
      }
      final a = await info.androidInfo;
      raw = 'android:${(await f.readAsString()).trim()}:${a.brand}:${a.model}';
    }
    return deviceCodeFrom(raw);
  }
}

/// Lets the user pick a file and copies it into [destDir] (works with
/// Android content:// files too). Returns the copied file path or null.
Future<String?> pickFileCopy({required String destDir, bool imagesOnly = false, List<String>? extensions}) async {
  final f = await FilePicker.pickFile(
      type: imagesOnly ? FileType.image : (extensions == null ? FileType.any : FileType.custom), allowedExtensions: extensions);
  if (f == null) return null;
  final bytes = await f.xFile.readAsBytes();
  await Directory(destDir).create(recursive: true);
  final out = File(p.join(destDir, '${DateTime.now().millisecondsSinceEpoch}_${p.basename(f.name)}'));
  await out.writeAsBytes(bytes, flush: true);
  return out.path;
}
