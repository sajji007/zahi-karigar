import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import '../core/clock.dart';
import '../core/errors.dart';

/// The logged-in user. Permission checks happen in services, not just the UI.
class Session {
  final String userId;
  final String userName;
  final String roleCode;
  final Set<String> permissions;
  final String? staffId;
  Session({required this.userId, required this.userName, required this.roleCode,
      required this.permissions, this.staffId});

  bool can(String perm) => permissions.contains(perm);

  Session copyWithout(String perm) => Session(userId: userId, userName: userName, roleCode: roleCode,
      permissions: {...permissions}..remove(perm), staffId: staffId);

  /// Used only by background jobs (automatic backups, startup checks).
  factory Session.system(Set<String> perms) =>
      Session(userId: 'system', userName: 'System', roleCode: 'system', permissions: perms);
}

/// Shared context handed to every service.
class AppContext {
  final Database db;
  final Clock clock;
  Session? session;

  /// Returns a reason string when writes are blocked (expired licence,
  /// clock tampering), or null when the app may write.
  String? Function() writeBlockReason;

  AppContext(this.db, {Clock? clock, this.session, String? Function()? writeBlockReason})
      : clock = clock ?? SystemClock(),
        writeBlockReason = writeBlockReason ?? (() => null);
}

abstract class Service {
  final AppContext ctx;
  Service(this.ctx);

  Database get db => ctx.db;
  Clock get clock => ctx.clock;
  String get now => clock.stamp();
  String? get userId => ctx.session?.userId;

  Session get session {
    final s = ctx.session;
    if (s == null) throw BusinessException('Please log in first');
    return s;
  }

  void require(String perm) {
    if (!session.can(perm)) throw PermissionDenied(perm);
  }

  /// Every mutating service call must pass through this.
  void requireWritable(String perm) {
    require(perm);
    final reason = ctx.writeBlockReason();
    if (reason != null) throw ReadOnlyModeException(reason);
  }

  Future<void> audit(DatabaseExecutor ex, String action, String entity, String? entityId,
      [Map<String, Object?>? details]) async {
    await ex.insert('audit_log', {
      'at': now,
      'user_id': ctx.session?.userId,
      'user_name': ctx.session?.userName,
      'action': action,
      'entity': entity,
      'entity_id': entityId,
      'details': details == null ? null : jsonEncode(details),
    });
  }

  /// Allocates the next human-readable number (e.g. JOB-000123) atomically
  /// inside the caller's transaction.
  Future<String> nextNumber(DatabaseExecutor ex, String sequence, {int width = 5}) async {
    final rows = await ex.query('sequences', where: 'name = ?', whereArgs: [sequence]);
    if (rows.isEmpty) throw StateError('Unknown sequence $sequence');
    final prefix = rows.first['prefix'] as String;
    final next = rows.first['next_value'] as int;
    await ex.update('sequences', {'next_value': next + 1}, where: 'name = ?', whereArgs: [sequence]);
    return '$prefix${next.toString().padLeft(width, '0')}';
  }

  static String? str(Object? v) {
    final s = v?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }
}

String normalizePhone(String? phone) {
  if (phone == null) return '';
  var d = phone.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('0092')) d = d.substring(4);
  if (d.startsWith('92') && d.length == 12) d = d.substring(2);
  if (d.startsWith('0') && d.length == 11) d = d.substring(1);
  return d;
}

/// Pakistani mobile in international format for wa.me links: 923001234567.
String? whatsappNumber(String? phone) {
  final n = normalizePhone(phone);
  if (n.length == 10 && n.startsWith('3')) return '92$n';
  if (n.length >= 10) return n;
  return null;
}

bool isValidPkMobile(String? phone) {
  final n = normalizePhone(phone);
  return n.length == 10 && n.startsWith('3');
}

Map<String, Object?> mutable(Map<String, Object?> row) => Map<String, Object?>.from(row);

String todayOf(Clock c) => c.today();
