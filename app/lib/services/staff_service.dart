import '../core/errors.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'ledger_service.dart';
import 'payment_service.dart';

class CommissionType {
  static const none = 'none';
  static const fixedPerJob = 'fixed';
  /// commission_value is basis points of the job's labour (1000 = 10%).
  static const percentLabour = 'percent';
  static const all = [none, fixedPerJob, percentLabour];
}

class StaffService extends Service {
  final LedgerService ledger;
  final PaymentService payments;
  StaffService(super.ctx, this.ledger, this.payments);

  Future<String> save({String? id, required String name, String? phone, String? specialization, String? joiningDate,
      int monthlySalaryMinor = 0, String commissionType = CommissionType.none, int commissionValue = 0, String? notes}) async {
    requireWritable(Perm.staffManage);
    if (name.trim().isEmpty) throw ValidationException('Name is required');
    if (!CommissionType.all.contains(commissionType)) throw ValidationException('Invalid commission type');
    if (monthlySalaryMinor < 0 || commissionValue < 0) throw ValidationException('Amounts cannot be negative');
    if (commissionType == CommissionType.percentLabour && commissionValue > 10000) {
      throw ValidationException('Commission cannot be more than 100%');
    }
    final sid = id ?? newId();
    await db.transaction((t) async {
      final data = {
        'name': name.trim(), 'phone': Service.str(phone), 'specialization': Service.str(specialization),
        'joining_date': Service.str(joiningDate), 'monthly_salary_minor': monthlySalaryMinor, 'commission_type': commissionType,
        'commission_value': commissionValue, 'notes': Service.str(notes), 'updated_at': now,
      };
      if (id == null) {
        await t.insert('staff', {...data, 'id': sid, 'code': await nextNumber(t, 'staff'), 'status': 'active', 'created_at': now});
      } else {
        await t.update('staff', data, where: 'id = ?', whereArgs: [id]);
      }
      await audit(t, 'staff.save', 'staff', sid, {'name': name});
    });
    return sid;
  }

  /// active, inactive or archived. Records are never deleted so past jobs,
  /// salaries and commissions stay intact.
  Future<void> setStatus(String id, String status) async {
    requireWritable(Perm.staffManage);
    if (!['active', 'inactive', 'archived'].contains(status)) throw ValidationException('Invalid status');
    if (status != 'active') {
      final open = await db.rawQuery(
          "SELECT COUNT(*) c FROM jobs WHERE technician_id = ? AND status NOT IN ('completed','delivered','cancelled')", [id]);
      if ((open.first['c'] as int) > 0) throw BusinessException('Reassign this person\'s open jobs first');
    }
    await db.transaction((t) async {
      await t.update('staff', {'status': status, 'updated_at': now}, where: 'id = ?', whereArgs: [id]);
      if (status != 'active') await t.update('users', {'active': 0}, where: 'staff_id = ?', whereArgs: [id]);
      await audit(t, 'staff.status', 'staff', id, {'status': status});
    });
  }

  Future<List<Map<String, Object?>>> list({bool includeArchived = false, bool activeOnly = false}) async {
    require(Perm.staffView);
    final acc = await ledger.accountId(db, '1300');
    return db.rawQuery(
        'SELECT s.*, COALESCE((SELECT SUM(l.debit_minor - l.credit_minor) FROM journal_lines l WHERE l.account_id = ? '
        "AND l.party_type = 'staff' AND l.party_id = s.id),0) AS advance_minor FROM staff s "
        "WHERE ${activeOnly ? "s.status = 'active'" : includeArchived ? '1=1' : "s.status <> 'archived'"} ORDER BY s.name",
        [acc]);
  }

  /// Technicians list for job assignment (no permission needed beyond jobs).
  Future<List<Map<String, Object?>>> technicians() => db.query('staff', where: "status = 'active'", orderBy: 'name');

  Future<Map<String, Object?>?> get(String id) async {
    final r = await db.query('staff', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  Future<void> markAttendance(String staffId, String date, String status, {String? note}) async {
    requireWritable(Perm.attendanceMark);
    if (!['present', 'absent', 'leave', 'half_day'].contains(status)) throw ValidationException('Invalid attendance');
    // Technicians can only mark themselves.
    if (!session.can(Perm.staffManage) && session.staffId != staffId) throw PermissionDenied(Perm.staffManage);
    await db.rawInsert(
        'INSERT INTO attendance(id, staff_id, date, status, note, marked_by, created_at) VALUES(?,?,?,?,?,?,?) '
        'ON CONFLICT(staff_id, date) DO UPDATE SET status = excluded.status, note = excluded.note, marked_by = excluded.marked_by',
        [newId(), staffId, date, status, note, userId, now]);
    await audit(db, 'staff.attendance', 'staff', staffId, {'date': date, 'status': status});
  }

  Future<List<Map<String, Object?>>> attendance(String staffId, String month) => db.query('attendance',
      where: 'staff_id = ? AND substr(date,1,7) = ?', whereArgs: [staffId, month], orderBy: 'date');

  Future<Map<String, int>> attendanceSummary(String staffId, String month) async {
    final rows = await attendance(staffId, month);
    final m = <String, int>{'present': 0, 'absent': 0, 'leave': 0, 'half_day': 0};
    for (final r in rows) {
      m[r['status'] as String] = (m[r['status']] ?? 0) + 1;
    }
    return m;
  }

  /// Salary advance: money given to staff that will be deducted later.
  Future<String> giveAdvance(String staffId, int amountMinor, {required String method, String? accountId, String? note, String? date}) async {
    requireWritable(Perm.payrollManage);
    if (amountMinor <= 0) throw ValidationException('Amount must be more than zero');
    return db.transaction((t) async {
      final acc = await payments.resolveAccount(t, method, accountId);
      final d = date ?? clock.today();
      final id = newId();
      final jid = await ledger.post(t, date: d, sourceType: 'staff_advance', sourceId: id, memo: 'Salary advance${note == null ? '' : ' - $note'}',
          lines: [JLine.dr('1300', amountMinor, partyType: 'staff', partyId: staffId), JLine.cr('', amountMinor, accountId: acc)]);
      await t.insert('salary_payments', {
        'id': id, 'staff_id': staffId, 'kind': 'advance', 'date': d, 'net_minor': amountMinor, 'account_id': acc,
        'journal_id': jid, 'note': Service.str(note), 'voided': 0, 'created_by': userId, 'created_at': now,
      });
      await audit(t, 'staff.advance', 'staff', staffId, {'amount': amountMinor});
      return id;
    });
  }

  /// Commission earned on jobs completed in [from]..[to] (inclusive).
  Future<int> commissionFor(String staffId, String from, String to) async {
    final s = (await db.query('staff', where: 'id = ?', whereArgs: [staffId])).first;
    final type = s['commission_type'] as String;
    final value = s['commission_value'] as int;
    if (type == CommissionType.none) return 0;
    final jobs = await db.rawQuery(
        "SELECT labour_minor FROM jobs WHERE technician_id = ? AND status IN ('completed','delivered') "
        'AND completed_date BETWEEN ? AND ?',
        [staffId, from, to]);
    if (type == CommissionType.fixedPerJob) return value * jobs.length;
    return jobs.fold<int>(0, (s, j) => s + Money.percentBp(j['labour_minor'] as int, value));
  }

  Future<bool> salaryPaidFor(String staffId, String period) async {
    final r = await db.query('salary_payments', where: "staff_id = ? AND kind = 'salary' AND period = ? AND voided = 0", whereArgs: [staffId, period]);
    return r.isNotEmpty;
  }

  /// Pays salary for a month: gross + commission − advance deducted = net cash.
  Future<String> paySalary(String staffId, {required String period, required int grossMinor, int commissionMinor = 0,
      int advanceDeductMinor = 0, required String method, String? accountId, String? note, String? date, bool allowSecond = false}) async {
    requireWritable(Perm.payrollManage);
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(period)) throw ValidationException('Period must be like 2026-12');
    if (grossMinor < 0 || commissionMinor < 0 || advanceDeductMinor < 0) throw ValidationException('Amounts cannot be negative');
    final net = grossMinor + commissionMinor - advanceDeductMinor;
    if (net < 0) throw ValidationException('Advance deduction is more than the salary');
    if (grossMinor + commissionMinor == 0) throw ValidationException('Nothing to pay');
    if (!allowSecond && await salaryPaidFor(staffId, period)) {
      throw BusinessException('Salary for $period is already paid. Void it first or confirm a second payment.');
    }
    return db.transaction((t) async {
      final adv = await ledger.staffAdvance(staffId, ex: t);
      if (advanceDeductMinor > adv) throw ValidationException('Only ${Money.format(adv)} advance is outstanding');
      final acc = await payments.resolveAccount(t, method, accountId);
      final d = date ?? clock.today();
      final id = newId();
      final jid = await ledger.post(t, date: d, sourceType: 'salary', sourceId: id, memo: 'Salary $period', lines: [
        if (grossMinor > 0) JLine.dr('5100', grossMinor, partyType: 'staff', partyId: staffId),
        if (commissionMinor > 0) JLine.dr('5110', commissionMinor, partyType: 'staff', partyId: staffId),
        if (advanceDeductMinor > 0) JLine.cr('1300', advanceDeductMinor, partyType: 'staff', partyId: staffId),
        if (net > 0) JLine.cr('', net, accountId: acc),
      ]);
      await t.insert('salary_payments', {
        'id': id, 'staff_id': staffId, 'kind': 'salary', 'period': period, 'date': d, 'gross_minor': grossMinor,
        'commission_minor': commissionMinor, 'advance_deducted_minor': advanceDeductMinor, 'net_minor': net,
        'account_id': acc, 'journal_id': jid, 'note': Service.str(note), 'voided': 0, 'created_by': userId, 'created_at': now,
      });
      await audit(t, 'staff.salary', 'staff', staffId, {'period': period, 'net': net});
      return id;
    });
  }

  Future<void> voidSalaryPayment(String id, String reason) async {
    requireWritable(Perm.payrollManage);
    await db.transaction((t) async {
      final p = (await t.query('salary_payments', where: 'id = ?', whereArgs: [id])).first;
      if (p['voided'] == 1) throw BusinessException('Already voided');
      await ledger.reverse(t, p['journal_id'] as String, date: clock.today(), memo: 'Void salary: $reason');
      await t.update('salary_payments', {'voided': 1, 'note': '${p['note'] ?? ''} [VOID: $reason]'}, where: 'id = ?', whereArgs: [id]);
      await audit(t, 'staff.salary_void', 'staff', p['staff_id'] as String, {'reason': reason});
    });
  }

  Future<List<Map<String, Object?>>> salaryHistory(String staffId) =>
      db.query('salary_payments', where: 'staff_id = ?', whereArgs: [staffId], orderBy: 'date DESC, created_at DESC');

  /// Performance for a period: jobs assigned/completed, labour earned, average days to complete.
  Future<List<Map<String, Object?>>> performance(String from, String to) async {
    require(Perm.staffView);
    final rows = await db.rawQuery('''
      SELECT s.id, s.name, s.code, s.status,
        (SELECT COUNT(*) FROM jobs j WHERE j.technician_id = s.id AND j.booking_date BETWEEN ? AND ?) AS assigned,
        (SELECT COUNT(*) FROM jobs j WHERE j.technician_id = s.id AND j.status IN ('completed','delivered') AND j.completed_date BETWEEN ? AND ?) AS completed,
        (SELECT COALESCE(SUM(j.labour_minor),0) FROM jobs j WHERE j.technician_id = s.id AND j.status IN ('completed','delivered') AND j.completed_date BETWEEN ? AND ?) AS labour_minor,
        (SELECT AVG(julianday(j.completed_date) - julianday(j.booking_date)) FROM jobs j WHERE j.technician_id = s.id AND j.status IN ('completed','delivered') AND j.completed_date BETWEEN ? AND ?) AS avg_days,
        (SELECT COUNT(*) FROM jobs j WHERE j.repeat_of_job_id IN (SELECT id FROM jobs x WHERE x.technician_id = s.id) AND j.booking_date BETWEEN ? AND ?) AS repeat_repairs
      FROM staff s ORDER BY completed DESC, s.name''', [from, to, from, to, from, to, from, to, from, to]);
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      out.add({...r, 'commission_minor': await commissionFor(r['id'] as String, from, to)});
    }
    return out;
  }
}
