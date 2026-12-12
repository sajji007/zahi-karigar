import '../core/errors.dart';
import '../core/ids.dart';
import '../core/permissions.dart';
import 'base.dart';

/// Appointments (visits / workshop slots). Times are stored as local
/// Asia/Karachi 'yyyy-MM-ddTHH:mm' strings so they sort and compare simply.
class BookingService extends Service {
  BookingService(super.ctx);

  static final _fmt = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$');

  /// Other appointments of the same technician that overlap [start, end).
  Future<List<Map<String, Object?>>> conflicts(String? technicianId, String start, String end, {String? excludeId}) async {
    if (technicianId == null) return [];
    return db.rawQuery(
        "SELECT a.*, c.name AS customer_name FROM appointments a LEFT JOIN customers c ON c.id = a.customer_id "
        "WHERE a.technician_id = ? AND a.status = 'scheduled' AND a.id <> ? AND a.start_at < ? AND a.end_at > ?",
        [technicianId, excludeId ?? '', end, start]);
  }

  Future<String> save({String? id, String? jobId, String? customerId, String? technicianId, required String title,
      required String start, required String end, String? location, int reminderMinutes = 60, String? notes, bool ignoreConflicts = false}) async {
    requireWritable(Perm.bookingsManage);
    if (!_fmt.hasMatch(start) || !_fmt.hasMatch(end)) throw ValidationException('Invalid time');
    if (end.compareTo(start) <= 0) throw ValidationException('End time must be after start time');
    if (title.trim().isEmpty) throw ValidationException('Title is required');
    if (!ignoreConflicts) {
      final c = await conflicts(technicianId, start, end, excludeId: id);
      if (c.isNotEmpty) throw BookingConflict(c);
    }
    final aid = id ?? newId();
    await db.transaction((t) async {
      final data = {
        'job_id': jobId, 'customer_id': customerId, 'technician_id': technicianId, 'title': title.trim(), 'start_at': start,
        'end_at': end, 'location': Service.str(location), 'reminder_minutes': reminderMinutes, 'notes': Service.str(notes), 'updated_at': now,
      };
      if (id == null) {
        await t.insert('appointments', {...data, 'id': aid, 'status': 'scheduled', 'created_at': now});
      } else {
        await t.update('appointments', data, where: 'id = ?', whereArgs: [id]);
      }
      if (jobId != null) {
        final j = (await t.query('jobs', where: 'id = ?', whereArgs: [jobId])).first;
        final upd = <String, Object?>{'scheduled_at': start, 'updated_at': now};
        if (j['status'] == 'new') {
          upd['status'] = 'scheduled';
          await t.insert('job_status_history', {'job_id': jobId, 'from_status': 'new', 'to_status': 'scheduled', 'at': now, 'user_id': userId});
        }
        await t.update('jobs', upd, where: 'id = ?', whereArgs: [jobId]);
      }
      await audit(t, id == null ? 'booking.create' : 'booking.reschedule', 'appointment', aid, {'start': start});
    });
    return aid;
  }

  Future<void> setStatus(String id, String status) async {
    requireWritable(Perm.bookingsManage);
    if (!['scheduled', 'done', 'cancelled', 'no_show'].contains(status)) throw ValidationException('Invalid status');
    await db.update('appointments', {'status': status, 'updated_at': now}, where: 'id = ?', whereArgs: [id]);
    await audit(db, 'booking.status', 'appointment', id, {'status': status});
  }

  Future<List<Map<String, Object?>>> range(String fromDate, String toDate, {String? technicianId}) => db.rawQuery(
      'SELECT a.*, c.name AS customer_name, c.phone AS customer_phone, s.name AS technician_name, j.job_no FROM appointments a '
      'LEFT JOIN customers c ON c.id = a.customer_id LEFT JOIN staff s ON s.id = a.technician_id LEFT JOIN jobs j ON j.id = a.job_id '
      'WHERE substr(a.start_at,1,10) BETWEEN ? AND ? AND (? IS NULL OR a.technician_id = ?) ORDER BY a.start_at',
      [fromDate, toDate, technicianId, technicianId]);

  String _nowLocal() {
    final n = clock.nowLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}-${two(n.month)}-${two(n.day)}T${two(n.hour)}:${two(n.minute)}';
  }

  Future<List<Map<String, Object?>>> upcoming({int limit = 20}) => db.rawQuery(
      "SELECT a.*, c.name AS customer_name, s.name AS technician_name FROM appointments a LEFT JOIN customers c ON c.id = a.customer_id "
      "LEFT JOIN staff s ON s.id = a.technician_id WHERE a.status = 'scheduled' AND a.start_at >= ? ORDER BY a.start_at LIMIT $limit",
      [_nowLocal()]);

  Future<List<Map<String, Object?>>> overdue() => db.rawQuery(
      "SELECT a.*, c.name AS customer_name, s.name AS technician_name FROM appointments a LEFT JOIN customers c ON c.id = a.customer_id "
      "LEFT JOIN staff s ON s.id = a.technician_id WHERE a.status = 'scheduled' AND a.end_at < ? ORDER BY a.start_at",
      [_nowLocal()]);

  /// Free/busy for a technician on a date.
  Future<List<Map<String, Object?>>> technicianDay(String technicianId, String date) => range(date, date, technicianId: technicianId);
}

class BookingConflict extends BusinessException {
  final List<Map<String, Object?>> clashes;
  BookingConflict(this.clashes) : super('This technician already has ${clashes.length} booking(s) at that time');
}
