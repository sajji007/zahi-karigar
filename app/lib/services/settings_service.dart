import 'dart:convert';

import '../core/permissions.dart';
import 'base.dart';

/// Business profile and preferences stored as key/value pairs.
class SettingsService extends Service {
  SettingsService(super.ctx);

  static const businessKeys = [
    'business_name', 'owner_name', 'mobile', 'whatsapp', 'address', 'city', 'category_id',
    'logo_path', 'working_hours', 'language', 'mode', 'invoice_footer', 'invoice_terms',
    'default_tax_bp', 'quotation_validity_days', 'thermal_width', 'theme', 'auto_lock_minutes',
    'backup_dir', 'backup_keep', 'auto_backup', 'ntn', 'default_warranty_days', 'paper', 'tagline', 'invoice_due_days',
  ];

  Future<String?> get(String key) async {
    final r = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<Map<String, String>> all() async => {
        for (final r in await db.query('settings')) r['key'] as String: (r['value'] as String?) ?? ''
      };

  /// Internal write used during setup and by system tasks (no permission check).
  Future<void> putSystem(String key, String? value) async {
    await db.rawInsert('INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)', [key, value]);
  }

  Future<void> put(String key, String? value) async {
    requireWritable(Perm.settings);
    await putSystem(key, value);
    await audit(db, 'settings.update', 'settings', key, {'value': key.contains('password') ? '***' : value});
  }

  /// [system] is only for first-time setup (before anyone has logged in).
  Future<void> putMany(Map<String, String?> values, {bool system = false}) async {
    if (!system || await isSetupDone()) requireWritable(Perm.settings);
    await db.transaction((t) async {
      for (final e in values.entries) {
        await t.rawInsert('INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)', [e.key, e.value]);
      }
      await audit(t, 'settings.update', 'settings', null, {'keys': values.keys.toList()});
    });
  }

  Future<bool> isSetupDone() async => (await get('setup_done')) == '1';

  /// Individual technician mode hides staff, roles, suppliers and payroll.
  Future<bool> isIndividual() async => (await get('mode')) == 'individual';

  Future<Map<String, Object?>> getJson(String key) async {
    final v = await get(key);
    return v == null ? {} : (jsonDecode(v) as Map<String, Object?>);
  }
}
