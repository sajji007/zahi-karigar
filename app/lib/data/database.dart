import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';

import '../core/clock.dart';
import 'schema.dart';
import 'seed.dart';

/// Opens the SQLite database, backs it up before schema migrations, runs the
/// migrations atomically and seeds default data.
class AppDatabase {
  final Database db;
  final String path;
  AppDatabase._(this.db, this.path);

  static const appVersion = '1.3.0';

  /// [factory] is sqflite's factory on Android or the FFI factory on Windows
  /// and in tests. Pass [inMemoryDatabasePath] for tests.
  static Future<AppDatabase> open(DatabaseFactory factory, String path,
      {Clock? clock, String? preMigrationBackupDir, List<List<String>>? migrationsForTest}) async {
    clock ??= SystemClock();
    final steps = migrationsForTest ?? migrations;
    final latest = steps.length;
    final db = await factory.openDatabase(path,
        options: OpenDatabaseOptions(
          singleInstance: false,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys = ON');
            if (path != inMemoryDatabasePath) {
              await db.rawQuery('PRAGMA journal_mode = WAL');
            }
          },
        ));
    final current = (await db.rawQuery('PRAGMA user_version')).first.values.first as int;
    if (current > latest) {
      await db.close();
      throw StateError('Database was created by a newer version of Zahi Karigar '
          '(schema $current > $latest). Install the latest version; your data is untouched.');
    }
    if (current < latest) {
      String? safetyCopy;
      if (current > 0 && path != inMemoryDatabasePath) {
        safetyCopy = await _copyBeforeMigration(db, path, current, preMigrationBackupDir, clock);
      }
      try {
        await db.transaction((txn) async {
          for (var v = current; v < latest; v++) {
            for (final stmt in steps[v]) {
              await txn.execute(stmt);
            }
          }
          await txn.execute('PRAGMA user_version = $latest');
          await txn.insert('app_versions', {
            'app_version': appVersion,
            'schema_version': latest,
            'installed_at': clock!.stamp(),
            'note': current == 0 ? 'fresh install' : 'migrated from schema $current'
                '${safetyCopy == null ? '' : ' (backup: ${p.basename(safetyCopy)})'}',
          });
        });
      } catch (e) {
        // The transaction rolled back, so the schema is still at [current].
        await db.close();
        throw MigrationFailure(current, e, safetyCopy);
      }
    }
    await seedIfNeeded(db, clock);
    return AppDatabase._(db, path);
  }

  static Future<String> _copyBeforeMigration(
      Database db, String path, int fromVersion, String? dir, Clock clock) async {
    final targetDir = dir ?? p.join(p.dirname(path), 'pre_migration_backups');
    await Directory(targetDir).create(recursive: true);
    final stamp = clock.nowUtc().toIso8601String().replaceAll(':', '-').split('.').first;
    final target = p.join(targetDir, 'zahi_karigar_schema${fromVersion}_$stamp.db');
    // VACUUM INTO produces a consistent single-file copy even in WAL mode.
    await db.execute('VACUUM INTO ?', [target]);
    return target;
  }

  Future<void> close() => db.close();
}

class MigrationFailure implements Exception {
  final int fromVersion;
  final Object cause;
  final String? backupPath;
  MigrationFailure(this.fromVersion, this.cause, this.backupPath);
  @override
  String toString() => 'Database upgrade failed (schema $fromVersion). No data was changed. '
      '${backupPath != null ? 'A safety copy is at $backupPath. ' : ''}Cause: $cause';
}
