import 'package:sqflite_common/sqlite_api.dart';

import '../core/clock.dart';
import '../core/errors.dart';
import '../core/ids.dart';
import '../core/permissions.dart';
import 'base.dart';

class WarrantyService extends Service {
  WarrantyService(super.ctx);

  /// Creates service and part warranties for invoice lines that carry
  /// warranty days. Called inside the invoice transaction.
  Future<void> createForInvoice(DatabaseExecutor t, String invoiceId) async {
    final inv = (await t.query('invoices', where: 'id = ?', whereArgs: [invoiceId])).first;
    final job = inv['job_id'] == null ? null : (await t.query('jobs', where: 'id = ?', whereArgs: [inv['job_id']])).first;
    final items = await t.query('invoice_items', where: 'invoice_id = ? AND warranty_days > 0', whereArgs: [invoiceId]);
    final start = inv['date'] as String;
    for (final it in items) {
      final days = it['warranty_days'] as int;
      await t.insert('warranties', {
        'id': newId(), 'customer_id': inv['customer_id'], 'job_id': inv['job_id'], 'invoice_id': invoiceId,
        'equipment_id': job?['equipment_id'], 'kind': it['kind'] == 'part' ? 'part' : 'service',
        'description': it['description'], 'start_date': start, 'end_date': addDays(start, days), 'status': 'active',
        'certificate_no': await nextNumber(t, 'warranty'), 'created_at': now,
      });
    }
  }

  Future<String> addManual({required String customerId, required String kind, required String description,
      required String startDate, required int days, String? jobId, String? equipmentId}) async {
    requireWritable(Perm.warrantyManage);
    if (days <= 0) throw ValidationException('Warranty days must be more than zero');
    final id = newId();
    await db.transaction((t) async {
      await t.insert('warranties', {
        'id': id, 'customer_id': customerId, 'job_id': jobId, 'equipment_id': equipmentId, 'kind': kind,
        'description': description, 'start_date': startDate, 'end_date': addDays(startDate, days), 'status': 'active',
        'certificate_no': await nextNumber(t, 'warranty'), 'created_at': now,
      });
      await audit(t, 'warranty.add', 'warranty', id);
    });
    return id;
  }

  Future<List<Map<String, Object?>>> list({String filter = 'active', String? customerId}) {
    final today = clock.today();
    final w = <String>["w.status <> 'void'"];
    final a = <Object?>[];
    if (filter == 'active') {
      w.add('w.end_date >= ?');
      a.add(today);
    } else if (filter == 'expiring') {
      w.add('w.end_date >= ? AND w.end_date <= ?');
      a.addAll([today, addDays(today, 30)]);
    } else if (filter == 'expired') {
      w.add('w.end_date < ?');
      a.add(today);
    }
    if (customerId != null) {
      w.add('w.customer_id = ?');
      a.add(customerId);
    }
    return db.rawQuery(
        'SELECT w.*, c.name AS customer_name, c.phone AS customer_phone, j.job_no, i.invoice_no, '
        '(SELECT COUNT(*) FROM warranty_claims wc WHERE wc.warranty_id = w.id) AS claims '
        'FROM warranties w JOIN customers c ON c.id = w.customer_id LEFT JOIN jobs j ON j.id = w.job_id '
        'LEFT JOIN invoices i ON i.id = w.invoice_id WHERE ${w.join(' AND ')} ORDER BY w.end_date',
        a);
  }

  Future<bool> isValid(String warrantyId, {String? onDate}) async {
    final w = (await db.query('warranties', where: 'id = ?', whereArgs: [warrantyId])).first;
    final d = onDate ?? clock.today();
    return w['status'] != 'void' && (w['start_date'] as String).compareTo(d) <= 0 && (w['end_date'] as String).compareTo(d) >= 0;
  }

  /// Records a warranty claim and optionally opens a repeat-repair job with
  /// zero labour linked to the original job.
  Future<String> claim(String warrantyId, {required String issue, bool openRepeatJob = true}) async {
    requireWritable(Perm.warrantyManage);
    if (issue.trim().isEmpty) throw ValidationException('Describe the problem');
    if (!await isValid(warrantyId)) throw BusinessException('Warranty has expired or is not valid');
    final id = newId();
    await db.transaction((t) async {
      final w = (await t.query('warranties', where: 'id = ?', whereArgs: [warrantyId])).first;
      String? jobId;
      if (openRepeatJob) {
        jobId = newId();
        final orig = w['job_id'] == null ? null : (await t.query('jobs', where: 'id = ?', whereArgs: [w['job_id']])).first;
        await t.insert('jobs', {
          'id': jobId, 'job_no': await nextNumber(t, 'job'), 'customer_id': w['customer_id'],
          'category_id': orig?['category_id'], 'service_type': 'Warranty claim', 'job_type': orig?['job_type'] ?? 'workshop',
          'equipment_id': w['equipment_id'] ?? orig?['equipment_id'], 'equipment_name': orig?['equipment_name'] ?? w['description'],
          'brand': orig?['brand'], 'model': orig?['model'], 'serial_no': orig?['serial_no'],
          'reported_fault': issue, 'status': 'new', 'priority': 'high', 'booking_date': clock.today(),
          'repeat_of_job_id': w['job_id'], 'warranty_claim_id': id, 'created_by': userId, 'created_at': now, 'updated_at': now,
        });
        await t.insert('job_status_history', {'job_id': jobId, 'to_status': 'new', 'at': now, 'user_id': userId, 'note': 'Warranty claim'});
      }
      await t.insert('warranty_claims', {
        'id': id, 'warranty_id': warrantyId, 'date': clock.today(), 'issue': issue.trim(), 'status': 'open',
        'job_id': jobId, 'created_by': userId, 'created_at': now,
      });
      await audit(t, 'warranty.claim', 'warranty', warrantyId, {'claim': id, 'job': jobId});
    });
    return id;
  }

  Future<void> resolveClaim(String claimId, String resolution, {bool rejected = false}) async {
    requireWritable(Perm.warrantyManage);
    await db.update('warranty_claims', {'resolution': resolution, 'status': rejected ? 'rejected' : 'resolved'},
        where: 'id = ?', whereArgs: [claimId]);
    await audit(db, 'warranty.claim_resolved', 'warranty_claim', claimId, {'rejected': rejected});
  }

  Future<List<Map<String, Object?>>> claims({String? warrantyId}) => db.rawQuery(
      'SELECT wc.*, w.description, w.certificate_no, c.name AS customer_name, j.job_no FROM warranty_claims wc '
      'JOIN warranties w ON w.id = wc.warranty_id JOIN customers c ON c.id = w.customer_id LEFT JOIN jobs j ON j.id = wc.job_id '
      '${warrantyId == null ? '' : 'WHERE wc.warranty_id = ?'} ORDER BY wc.date DESC',
      [if (warrantyId != null) warrantyId]);

  /// Equipment due for its next service within [days].
  Future<List<Map<String, Object?>>> maintenanceDue({int days = 7}) => db.rawQuery(
      'SELECT e.*, c.name AS customer_name, c.phone AS customer_phone, c.whatsapp FROM equipment e '
      'JOIN customers c ON c.id = e.customer_id WHERE e.next_service_date IS NOT NULL AND e.next_service_date <= ? '
      'ORDER BY e.next_service_date',
      [addDays(clock.today(), days)]);

  /// Service history of one piece of equipment (all jobs on it).
  Future<List<Map<String, Object?>>> equipmentHistory(String equipmentId) =>
      db.query('jobs', where: 'equipment_id = ?', whereArgs: [equipmentId], orderBy: 'booking_date DESC');
}
