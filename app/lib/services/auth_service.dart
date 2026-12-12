import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../core/errors.dart';
import '../core/ids.dart';
import '../core/permissions.dart';
import 'base.dart';

/// PBKDF2-HMAC-SHA256 password hashing (salted, iterated, constant-time compare).
class PasswordHasher {
  final int iterations;
  PasswordHasher({this.iterations = 60000});

  Future<String> hash(String secret) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final h = await _derive(secret, salt, iterations);
    return 'pbkdf2-sha256\$$iterations\$${base64Encode(salt)}\$${base64Encode(h)}';
  }

  Future<bool> verify(String secret, String stored) async {
    final parts = stored.split('\$');
    if (parts.length != 4 || parts[0] != 'pbkdf2-sha256') return false;
    final it = int.parse(parts[1]);
    final salt = base64Decode(parts[2]);
    final expected = base64Decode(parts[3]);
    final actual = await _derive(secret, salt, it);
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }

  static Future<List<int>> _derive(String secret, List<int> salt, int iterations) async {
    final algo = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
    final key = await algo.deriveKey(secretKey: SecretKey(utf8.encode(secret)), nonce: salt);
    return key.extractBytes();
  }
}

class AuthService extends Service {
  final PasswordHasher hasher;
  AuthService(super.ctx, {PasswordHasher? hasher}) : hasher = hasher ?? PasswordHasher();

  static const maxAttempts = 5;
  static const lockMinutes = 5;

  Future<bool> hasAnyUser() async =>
      ((await db.rawQuery('SELECT COUNT(*) c FROM users')).first['c'] as int) > 0;

  static void validatePassword(String password) {
    if (password.length < 8) throw ValidationException('Password must be at least 8 characters');
  }

  static void validatePin(String pin) {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) throw ValidationException('PIN must be 4 to 6 digits');
  }

  /// Creates the first Owner account during setup. Only allowed when no user exists.
  Future<String> createOwner({required String username, required String displayName, required String password, String? pin}) async {
    if (await hasAnyUser()) throw BusinessException('Owner already exists');
    validatePassword(password);
    if (pin != null) validatePin(pin);
    final role = await db.query('roles', where: 'code = ?', whereArgs: ['owner']);
    final id = newId();
    final ph = await hasher.hash(password);
    final pinH = pin == null ? null : await hasher.hash(pin);
    await db.transaction((t) async {
      await t.insert('users', {
        'id': id, 'username': username.trim(), 'display_name': displayName.trim(), 'password_hash': ph,
        'pin_hash': pinH, 'role_id': role.first['id'], 'active': 1, 'created_at': now, 'updated_at': now,
      });
      await audit(t, 'user.create_owner', 'user', id, {'username': username});
    });
    return id;
  }

  Future<Set<String>> effectivePermissions(String userId) async {
    final u = await db.query('users', where: 'id = ?', whereArgs: [userId]);
    if (u.isEmpty) return {};
    final perms = (await db.query('role_permissions', where: 'role_id = ?', whereArgs: [u.first['role_id']]))
        .map((r) => r['permission'] as String)
        .toSet();
    final overrides = await db.query('user_permission_overrides', where: 'user_id = ?', whereArgs: [userId]);
    for (final o in overrides) {
      if (o['allowed'] == 1) {
        perms.add(o['permission'] as String);
      } else {
        perms.remove(o['permission'] as String);
      }
    }
    final role = await db.query('roles', where: 'id = ?', whereArgs: [u.first['role_id']]);
    if (role.first['code'] == 'owner') perms.addAll(Perm.all); // owner can never lock themselves out
    return perms;
  }

  Future<Session> _sessionFor(Map<String, Object?> u) async {
    final role = await db.query('roles', where: 'id = ?', whereArgs: [u['role_id']]);
    return Session(
      userId: u['id'] as String,
      userName: u['display_name'] as String,
      roleCode: role.first['code'] as String? ?? 'custom',
      permissions: await effectivePermissions(u['id'] as String),
      staffId: u['staff_id'] as String?,
    );
  }

  Future<Session> _attempt(Map<String, Object?> u, Future<bool> Function() check) async {
    if (u['active'] != 1) throw BusinessException('This user is disabled');
    final locked = u['locked_until'] as String?;
    if (locked != null && locked.compareTo(now) > 0) {
      throw BusinessException('Too many wrong attempts. Try again after $lockMinutes minutes.');
    }
    if (!await check()) {
      final attempts = (u['failed_attempts'] as int) + 1;
      await db.update(
          'users',
          {
            'failed_attempts': attempts >= maxAttempts ? 0 : attempts,
            'locked_until': attempts >= maxAttempts
                ? clock.nowUtc().add(const Duration(minutes: lockMinutes)).toIso8601String()
                : null,
          },
          where: 'id = ?',
          whereArgs: [u['id']]);
      await audit(db, 'auth.failed', 'user', u['id'] as String);
      throw BusinessException('Wrong username, password or PIN');
    }
    await db.update('users', {'failed_attempts': 0, 'locked_until': null, 'last_login_at': now},
        where: 'id = ?', whereArgs: [u['id']]);
    final s = await _sessionFor(u);
    ctx.session = s;
    await audit(db, 'auth.login', 'user', u['id'] as String);
    return s;
  }

  Future<Session> login(String username, String password) async {
    final u = await db.query('users', where: 'username = ?', whereArgs: [username.trim()]);
    if (u.isEmpty) throw BusinessException('Wrong username, password or PIN');
    return _attempt(u.first, () => hasher.verify(password, u.first['password_hash'] as String));
  }

  Future<Session> loginWithPin(String userId, String pin) async {
    final u = await db.query('users', where: 'id = ?', whereArgs: [userId]);
    if (u.isEmpty || u.first['pin_hash'] == null) throw BusinessException('PIN not set for this user');
    return _attempt(u.first, () => hasher.verify(pin, u.first['pin_hash'] as String));
  }

  /// Re-reads permissions (after the owner edits a role).
  Future<void> refreshSession() async {
    final s = ctx.session;
    if (s == null || s.userId == 'system') return;
    final u = await db.query('users', where: 'id = ?', whereArgs: [s.userId]);
    if (u.isNotEmpty) ctx.session = await _sessionFor(u.first);
  }

  void logout() => ctx.session = null;

  /// Names shown on the login screen (no hashes, no permissions needed).
  Future<List<Map<String, Object?>>> loginUsers() => db.rawQuery(
      'SELECT id, username, display_name, pin_hash IS NOT NULL AS has_pin FROM users WHERE active = 1 ORDER BY display_name');

  Future<List<Map<String, Object?>>> users() async => db.rawQuery(
      'SELECT u.id, u.username, u.display_name, u.active, u.staff_id, u.last_login_at, u.pin_hash IS NOT NULL AS has_pin, '
      'r.name AS role_name, r.id AS role_id, r.code AS role_code FROM users u JOIN roles r ON r.id = u.role_id ORDER BY u.display_name');

  Future<String> createUser({required String username, required String displayName, required String password,
      required String roleId, String? pin, String? staffId}) async {
    requireWritable(Perm.usersManage);
    validatePassword(password);
    if (pin != null && pin.isNotEmpty) validatePin(pin);
    final exists = await db.query('users', where: 'username = ?', whereArgs: [username.trim()]);
    if (exists.isNotEmpty) throw ValidationException('Username already taken');
    final id = newId();
    final ph = await hasher.hash(password);
    final pinH = (pin == null || pin.isEmpty) ? null : await hasher.hash(pin);
    await db.transaction((t) async {
      await t.insert('users', {
        'id': id, 'username': username.trim(), 'display_name': displayName.trim(), 'password_hash': ph,
        'pin_hash': pinH, 'role_id': roleId, 'staff_id': staffId, 'active': 1, 'created_at': now, 'updated_at': now,
      });
      await audit(t, 'user.create', 'user', id, {'username': username, 'role_id': roleId});
    });
    return id;
  }

  Future<void> updateUser(String id, {String? displayName, String? roleId, bool? active, String? staffId}) async {
    requireWritable(Perm.usersManage);
    final u = await db.query('users', where: 'id = ?', whereArgs: [id]);
    if (u.isEmpty) throw BusinessException('User not found');
    if (active == false || roleId != null) await _protectLastOwner(id, roleId: roleId, deactivating: active == false);
    await db.transaction((t) async {
      await t.update('users', {
        if (displayName != null) 'display_name': displayName,
        if (roleId != null) 'role_id': roleId,
        if (active != null) 'active': active ? 1 : 0,
        if (staffId != null) 'staff_id': staffId,
        'updated_at': now,
      }, where: 'id = ?', whereArgs: [id]);
      await audit(t, 'user.update', 'user', id, {'role_id': roleId, 'active': active});
    });
  }

  Future<void> _protectLastOwner(String userId, {String? roleId, bool deactivating = false}) async {
    final ownerRole = (await db.query('roles', where: 'code = ?', whereArgs: ['owner'])).first['id'];
    final u = (await db.query('users', where: 'id = ?', whereArgs: [userId])).first;
    if (u['role_id'] != ownerRole) return;
    if (!deactivating && (roleId == null || roleId == ownerRole)) return;
    final owners = await db.rawQuery('SELECT COUNT(*) c FROM users WHERE role_id = ? AND active = 1', [ownerRole]);
    if ((owners.first['c'] as int) <= 1) throw BusinessException('At least one active Owner is required');
  }

  /// Changes own password (needs current password) or, for user managers,
  /// resets another user's password.
  Future<void> setPassword(String targetUserId, String newPassword, {String? currentPassword}) async {
    validatePassword(newPassword);
    if (targetUserId == session.userId) {
      final u = (await db.query('users', where: 'id = ?', whereArgs: [targetUserId])).first;
      if (currentPassword == null || !await hasher.verify(currentPassword, u['password_hash'] as String)) {
        throw BusinessException('Current password is wrong');
      }
    } else {
      require(Perm.usersManage);
    }
    final h = await hasher.hash(newPassword);
    await db.update('users', {'password_hash': h, 'updated_at': now}, where: 'id = ?', whereArgs: [targetUserId]);
    await audit(db, 'user.password_changed', 'user', targetUserId);
  }

  Future<void> setPin(String targetUserId, String? pin) async {
    if (targetUserId != session.userId) require(Perm.usersManage);
    if (pin != null) validatePin(pin);
    final h = pin == null ? null : await hasher.hash(pin);
    await db.update('users', {'pin_hash': h, 'updated_at': now}, where: 'id = ?', whereArgs: [targetUserId]);
    await audit(db, pin == null ? 'user.pin_removed' : 'user.pin_set', 'user', targetUserId);
  }

  // ---- Roles ----
  Future<List<Map<String, Object?>>> roles() => db.query('roles', orderBy: 'is_system DESC, name');

  Future<Set<String>> rolePermissions(String roleId) async =>
      (await db.query('role_permissions', where: 'role_id = ?', whereArgs: [roleId])).map((r) => r['permission'] as String).toSet();

  Future<String> createRole(String name, Set<String> perms) async {
    requireWritable(Perm.rolesManage);
    final id = newId();
    await db.transaction((t) async {
      await t.insert('roles', {'id': id, 'code': null, 'name': name, 'is_system': 0, 'created_at': now});
      for (final p in perms.where(Perm.all.contains)) {
        await t.insert('role_permissions', {'role_id': id, 'permission': p});
      }
      await audit(t, 'role.create', 'role', id, {'name': name});
    });
    return id;
  }

  Future<void> setRolePermissions(String roleId, Set<String> perms) async {
    requireWritable(Perm.rolesManage);
    final role = await db.query('roles', where: 'id = ?', whereArgs: [roleId]);
    if (role.isEmpty) throw BusinessException('Role not found');
    if (role.first['code'] == 'owner') throw BusinessException('Owner always has every permission');
    final before = await rolePermissions(roleId);
    await db.transaction((t) async {
      await t.delete('role_permissions', where: 'role_id = ?', whereArgs: [roleId]);
      for (final p in perms.where(Perm.all.contains)) {
        await t.insert('role_permissions', {'role_id': roleId, 'permission': p});
      }
      await audit(t, 'role.permissions', 'role', roleId, {
        'added': perms.difference(before).toList(),
        'removed': before.difference(perms).toList(),
      });
    });
    await refreshSession();
  }

  Future<void> setUserOverride(String userId, String perm, bool? allowed) async {
    requireWritable(Perm.usersManage);
    if (!Perm.all.contains(perm)) throw ValidationException('Unknown permission');
    await db.transaction((t) async {
      await t.delete('user_permission_overrides', where: 'user_id = ? AND permission = ?', whereArgs: [userId, perm]);
      if (allowed != null) {
        await t.insert('user_permission_overrides', {'user_id': userId, 'permission': perm, 'allowed': allowed ? 1 : 0});
      }
      await audit(t, 'user.permission_override', 'user', userId, {'permission': perm, 'allowed': allowed});
    });
    await refreshSession();
  }

  Future<Map<String, bool>> userOverrides(String userId) async => {
        for (final r in await db.query('user_permission_overrides', where: 'user_id = ?', whereArgs: [userId]))
          r['permission'] as String: r['allowed'] == 1
      };
}
