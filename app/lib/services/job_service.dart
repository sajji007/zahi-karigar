import 'package:sqflite_common/sqlite_api.dart';

import '../core/clock.dart';
import '../core/errors.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'inventory_service.dart';
import 'ledger_service.dart';

class JobStatus {
  static const newJob = 'new';
  static const scheduled = 'scheduled';
  static const assigned = 'assigned';
  static const inspection = 'inspection';
  static const quotationPending = 'quotation_pending';
  static const approvalPending = 'approval_pending';
  static const inProgress = 'in_progress';
  static const waitingParts = 'waiting_parts';
  static const completed = 'completed';
  static const delivered = 'delivered';
  static const cancelled = 'cancelled';

  static const all = [newJob, scheduled, assigned, inspection, quotationPending, approvalPending, inProgress,
      waitingParts, completed, delivered, cancelled];
  static const open = [newJob, scheduled, assigned, inspection, quotationPending, approvalPending, inProgress, waitingParts];
  static const closed = [completed, delivered, cancelled];

  /// Allowed moves. Any open status can move to any other open status,
  /// to completed, or to cancelled. Completed can go to delivered or be
  /// reopened to in_progress. Delivered and cancelled are final.
  static bool canMove(String from, String to) {
    if (from == to) return false;
    if (from == delivered || from == cancelled) return false;
    if (from == completed) return to == delivered || to == inProgress;
    if (to == delivered) return false;
    return true;
  }
}

class JobType {
  static const visit = 'visit';
  static const workshop = 'workshop';
  static const remote = 'remote';
  static const all = [visit, workshop, remote];
}

class JobInput {
  String customerId;
  String? categoryId, serviceType, addressId, locationText, equipmentId, equipmentName, brand, model, serialNo;
  String? reportedFault, inspectionNotes, requiredWork, customerInstructions, technicianId;
  String? scheduledAt, expectedDate, quotationId;
  String jobType;
  String priority;
  int estimatedMinor, labourMinor, transportMinor, discountMinor, warrantyDays;
  String? bookingDate;
  JobInput({required this.customerId, this.jobType = JobType.workshop, this.priority = 'normal', this.categoryId,
      this.serviceType, this.addressId, this.locationText, this.equipmentId, this.equipmentName, this.brand, this.model,
      this.serialNo, this.reportedFault, this.inspectionNotes, this.requiredWork, this.customerInstructions,
      this.technicianId, this.scheduledAt, this.expectedDate, this.quotationId, this.estimatedMinor = 0,
      this.labourMinor = 0, this.transportMinor = 0, this.discountMinor = 0, this.warrantyDays = 0, this.bookingDate});

  Map<String, Object?> toRow() => {
        'customer_id': customerId, 'category_id': categoryId, 'service_type': Service.str(serviceType), 'job_type': jobType,
        'address_id': addressId, 'location_text': Service.str(locationText), 'equipment_id': equipmentId,
        'equipment_name': Service.str(equipmentName), 'brand': Service.str(brand), 'model': Service.str(model),
        'serial_no': Service.str(serialNo), 'reported_fault': Service.str(reportedFault),
        'inspection_notes': Service.str(inspectionNotes), 'required_work': Service.str(requiredWork),
        'customer_instructions': Service.str(customerInstructions), 'estimated_minor': estimatedMinor,
        'labour_minor': labourMinor, 'transport_minor': transportMinor, 'discount_minor': discountMinor,
        'technician_id': technicianId, 'priority': priority, 'scheduled_at': scheduledAt, 'expected_date': expectedDate,
        'warranty_days': warrantyDays, 'quotation_id': quotationId,
      };

  void validate() {
    if (!JobType.all.contains(jobType)) throw ValidationException('Invalid job type');
    for (final v in [estimatedMinor, labourMinor, transportMinor, discountMinor, warrantyDays]) {
      if (v < 0) throw ValidationException('Amounts cannot be negative');
    }
  }
}

class JobTotals {
  final int labour, parts, transport, discount, advance, invoiced;
  JobTotals(this.labour, this.parts, this.transport, this.discount, this.advance, this.invoiced);
  int get total => labour + parts + transport - discount;
  int get remaining => total - advance;
}

class JobService extends Service {
  final LedgerService ledger;
  final InventoryService inventory;
  JobService(super.ctx, this.ledger, this.inventory);

  Future<Map<String, Object?>> _job(DatabaseExecutor ex, String id) async {
    final r = await ex.query('jobs', where: 'id = ?', whereArgs: [id]);
    if (r.isEmpty) throw BusinessException('Job not found');
    return r.first;
  }

  /// Technicians may only see and edit jobs assigned to them unless they
  /// have the "view all jobs" permission.
  void _checkScope(Map<String, Object?> job) {
    if (session.can(Perm.jobsViewOthers)) return;
    final staff = session.staffId;
    if (staff == null || job['technician_id'] != staff) throw PermissionDenied(Perm.jobsViewOthers);
  }

  Future<String> create(JobInput input, {DatabaseExecutor? ex}) async {
    requireWritable(Perm.jobsCreate);
    input.validate();
    if (input.technicianId != null) require(Perm.jobsAssign);
    Future<String> run(DatabaseExecutor t) async {
      final c = await t.query('customers', where: 'id = ? AND archived = 0', whereArgs: [input.customerId]);
      if (c.isEmpty) throw BusinessException('Customer not found or archived');
      final id = newId();
      final no = await nextNumber(t, 'job', width: 6);
      final status = input.technicianId != null
          ? JobStatus.assigned
          : input.scheduledAt != null
              ? JobStatus.scheduled
              : JobStatus.newJob;
      await t.insert('jobs', {
        ...input.toRow(),
        'id': id, 'job_no': no, 'status': status, 'booking_date': input.bookingDate ?? clock.today(),
        'created_by': userId, 'created_at': now, 'updated_at': now,
      });
      await t.insert('job_status_history', {'job_id': id, 'to_status': status, 'at': now, 'user_id': userId, 'note': 'Job created'});
      await audit(t, 'job.create', 'job', id, {'no': no});
      return id;
    }

    return ex != null ? run(ex) : db.transaction(run);
  }

  Future<void> update(String id, JobInput input) async {
    requireWritable(Perm.jobsEdit);
    input.validate();
    await db.transaction((t) async {
      final j = await _job(t, id);
      _checkScope(j);
      if (j['status'] == JobStatus.delivered || j['status'] == JobStatus.cancelled) {
        throw BusinessException('Delivered or cancelled jobs cannot be edited');
      }
      if (j['invoice_id'] != null) {
        final inv = await t.query('invoices', where: "id = ? AND status <> 'void'", whereArgs: [j['invoice_id']]);
        final money = ['labour_minor', 'transport_minor', 'discount_minor'];
        if (inv.isNotEmpty && money.any((k) => input.toRow()[k] != j[k])) {
          throw BusinessException('Job is already invoiced. Void the invoice to change charges.');
        }
      }
      if (input.technicianId != j['technician_id']) require(Perm.jobsAssign);
      final row = input.toRow();
      row['customer_id'] = j['customer_id']; // customer of a job cannot change
      await t.update('jobs', {...row, 'updated_at': now}, where: 'id = ?', whereArgs: [id]);
      await audit(t, 'job.update', 'job', id);
    });
  }

  Future<void> changeStatus(String id, String to, {String? note, String? cancelReason}) async {
    requireWritable(to == JobStatus.cancelled ? Perm.jobsCancel : Perm.jobsEdit);
    if (!JobStatus.all.contains(to)) throw ValidationException('Unknown status');
    await db.transaction((t) async {
      final j = await _job(t, id);
      _checkScope(j);
      final from = j['status'] as String;
      if (!JobStatus.canMove(from, to)) throw BusinessException('Cannot change job from $from to $to');
      final upd = <String, Object?>{'status': to, 'updated_at': now};
      if (to == JobStatus.completed) upd['completed_date'] = clock.today();
      if (to == JobStatus.inProgress && from == JobStatus.completed) upd['completed_date'] = null;
      if (to == JobStatus.delivered) upd['delivered_date'] = clock.today();
      if (to == JobStatus.cancelled) {
        if (cancelReason == null || cancelReason.trim().isEmpty) throw ValidationException('Cancel reason is required');
        if (j['invoice_id'] != null) {
          final inv = await t.query('invoices', where: "id = ? AND status <> 'void'", whereArgs: [j['invoice_id']]);
          if (inv.isNotEmpty) throw BusinessException('Job has invoice ${inv.first['invoice_no']}. Void it or issue a credit note first.');
        }
        upd['cancel_reason'] = cancelReason.trim();
        // Every part still issued goes back into stock.
        final issued = await t.query('job_parts', where: "job_id = ? AND status = 'issued'", whereArgs: [id]);
        for (final p in issued) {
          await _returnPart(t, p, j['job_no'] as String);
        }
      }
      await t.update('jobs', upd, where: 'id = ?', whereArgs: [id]);
      await t.insert('job_status_history', {
        'job_id': id, 'from_status': from, 'to_status': to, 'at': now, 'user_id': userId,
        'note': Service.str(cancelReason) ?? Service.str(note),
      });
      if (to == JobStatus.completed && j['equipment_id'] != null) {
        final eq = (await t.query('equipment', where: 'id = ?', whereArgs: [j['equipment_id']])).first;
        final interval = eq['service_interval_days'] as int?;
        if (interval != null && interval > 0) {
          await t.update('equipment', {'next_service_date': addDays(clock.today(), interval), 'updated_at': now},
              where: 'id = ?', whereArgs: [j['equipment_id']]);
        }
      }
      await audit(t, 'job.status', 'job', id, {'from': from, 'to': to});
    });
  }

  Future<void> assign(String id, String? technicianId) async {
    requireWritable(Perm.jobsAssign);
    await db.transaction((t) async {
      final j = await _job(t, id);
      if (JobStatus.closed.contains(j['status'])) throw BusinessException('Job is closed');
      if (technicianId != null) {
        final s = await t.query('staff', where: "id = ? AND status = 'active'", whereArgs: [technicianId]);
        if (s.isEmpty) throw BusinessException('Technician is not active');
      }
      final upd = <String, Object?>{'technician_id': technicianId, 'updated_at': now};
      final from = j['status'] as String;
      if (technicianId != null && (from == JobStatus.newJob || from == JobStatus.scheduled)) {
        upd['status'] = JobStatus.assigned;
        await t.insert('job_status_history',
            {'job_id': id, 'from_status': from, 'to_status': JobStatus.assigned, 'at': now, 'user_id': userId});
      }
      await t.update('jobs', upd, where: 'id = ?', whereArgs: [id]);
      await audit(t, 'job.assign', 'job', id, {'technician': technicianId});
    });
  }

  /// Issues a part to a job. Stock parts are deducted immediately and their
  /// cost is booked as cost-of-parts. Non-stock parts (bought outside) are
  /// recorded with the cost entered.
  Future<String> issuePart(String jobId,
      {String? itemId, String? description, required int qtyMilli, int? unitPriceMinor, int unitCostMinor = 0,
      bool allowNegative = false, int? warrantyDays}) async {
    requireWritable(Perm.jobsEdit);
    if (qtyMilli <= 0) throw ValidationException('Quantity must be more than zero');
    return db.transaction((t) async {
      final j = await _job(t, jobId);
      _checkScope(j);
      if (JobStatus.closed.contains(j['status'])) throw BusinessException('Cannot add parts to a closed job');
      if (j['invoice_id'] != null) {
        final inv = await t.query('invoices', where: "id = ? AND status <> 'void'", whereArgs: [j['invoice_id']]);
        if (inv.isNotEmpty) throw BusinessException('Job is already invoiced');
      }
      var desc = description;
      var price = unitPriceMinor;
      var cost = unitCostMinor;
      var wDays = warrantyDays ?? 0;
      final id = newId();
      if (itemId != null) {
        final it = await inventory.item(t, itemId);
        desc ??= it['name'] as String;
        price ??= it['sale_price_minor'] as int;
        wDays = warrantyDays ?? (it['warranty_days'] as int);
        final (_, c) = await inventory.move(t, itemId, MoveType.jobIssue, qtyMilli,
            refType: 'job_part', refId: id, note: j['job_no'] as String, allowNegative: allowNegative);
        cost = c;
      }
      if (desc == null || desc.trim().isEmpty) throw ValidationException('Part description is required');
      if (price == null || price < 0) throw ValidationException('Enter the part price');
      await t.insert('job_parts', {
        'id': id, 'job_id': jobId, 'item_id': itemId, 'description': desc.trim(), 'qty_milli': qtyMilli,
        'unit_price_minor': price, 'unit_cost_minor': cost, 'status': 'issued', 'issued_at': now, 'warranty_days': wDays,
      });
      // Stock parts: move their cost from stock to cost-of-parts now.
      // Parts bought outside for this job are recorded as an expense entry
      // by the user (cash paid to the shop), so nothing is posted here.
      final value = Qty.lineTotal(qtyMilli, cost);
      if (value > 0 && itemId != null) {
        await ledger.post(t, date: clock.today(), sourceType: 'job_part', sourceId: id,
            memo: 'Part for ${j['job_no']}: $desc', lines: [JLine.dr('5000', value), JLine.cr('1200', value)]);
      }
      await audit(t, 'job.part_issue', 'job', jobId, {'part': id, 'qty': Qty.format(qtyMilli)});
      return id;
    });
  }

  Future<void> _returnPart(DatabaseExecutor t, Map<String, Object?> p, String jobNo) async {
    if (p['item_id'] != null) {
      await inventory.move(t, p['item_id'] as String, MoveType.jobReturn, p['qty_milli'] as int,
          unitCost: p['unit_cost_minor'] as int, refType: 'job_part', refId: p['id'] as String, note: 'Return from $jobNo');
      final value = Qty.lineTotal(p['qty_milli'] as int, p['unit_cost_minor'] as int);
      if (value > 0) {
        await ledger.post(t, date: clock.today(), sourceType: 'job_part_return', sourceId: p['id'] as String,
            memo: 'Part returned from $jobNo: ${p['description']}', lines: [JLine.dr('1200', value), JLine.cr('5000', value)]);
      }
    }
    await t.update('job_parts', {'status': 'returned', 'returned_at': now}, where: 'id = ?', whereArgs: [p['id']]);
  }

  /// Returns an unused part from a job back to stock (reverses its cost).
  Future<void> returnPart(String jobPartId) async {
    requireWritable(Perm.jobsEdit);
    await db.transaction((t) async {
      final p = (await t.query('job_parts', where: 'id = ?', whereArgs: [jobPartId])).first;
      if (p['status'] != 'issued') throw BusinessException('Part already returned');
      final j = await _job(t, p['job_id'] as String);
      _checkScope(j);
      if (j['invoice_id'] != null) {
        final inv = await t.query('invoices', where: "id = ? AND status <> 'void'", whereArgs: [j['invoice_id']]);
        if (inv.isNotEmpty) throw BusinessException('Job is invoiced. Use a credit note to return parts.');
      }
      await _returnPart(t, p, j['job_no'] as String);
      await audit(t, 'job.part_return', 'job', p['job_id'] as String, {'part': jobPartId});
    });
  }

  Future<void> addPhoto(String jobId, String kind, String filePath, {String? caption}) async {
    requireWritable(Perm.jobsEdit);
    if (kind != 'before' && kind != 'after') throw ValidationException('Photo must be before or after');
    await db.insert('job_photos', {'id': newId(), 'job_id': jobId, 'kind': kind, 'file_path': filePath, 'caption': caption, 'created_at': now});
    await audit(db, 'job.photo', 'job', jobId, {'kind': kind});
  }

  Future<List<Map<String, Object?>>> photos(String jobId) => db.query('job_photos', where: 'job_id = ?', whereArgs: [jobId], orderBy: 'created_at');

  Future<JobTotals> totals(String jobId, {DatabaseExecutor? ex}) async {
    final e = ex ?? db;
    final j = await _job(e, jobId);
    final parts = (await e.rawQuery(
            "SELECT COALESCE(SUM((qty_milli * unit_price_minor + 500) / 1000),0) s FROM job_parts WHERE job_id = ? AND status = 'issued'",
            [jobId]))
        .first['s'] as int;
    final adv = (await e.rawQuery(
            "SELECT COALESCE(SUM(amount_minor),0) s FROM payments WHERE job_id = ? AND voided = 0 AND direction = 'in'", [jobId]))
        .first['s'] as int;
    var invoiced = 0;
    if (j['invoice_id'] != null) {
      final inv = await e.query('invoices', where: "id = ? AND status <> 'void'", whereArgs: [j['invoice_id']]);
      if (inv.isNotEmpty) invoiced = inv.first['total_minor'] as int;
    }
    return JobTotals(j['labour_minor'] as int, parts, j['transport_minor'] as int, j['discount_minor'] as int, adv, invoiced);
  }

  Future<Map<String, Object?>> get(String id) async {
    require(Perm.jobsView);
    final r = await db.rawQuery(
        'SELECT j.*, c.name AS customer_name, c.phone AS customer_phone, c.whatsapp AS customer_whatsapp, c.code AS customer_code, '
        's.name AS technician_name, s.phone AS technician_phone, sc.name_en AS category_name, sc.name_ur AS category_name_ur, '
        'a.address AS address_text, i.invoice_no, i.status AS invoice_status '
        'FROM jobs j JOIN customers c ON c.id = j.customer_id LEFT JOIN staff s ON s.id = j.technician_id '
        'LEFT JOIN service_categories sc ON sc.id = j.category_id LEFT JOIN customer_addresses a ON a.id = j.address_id '
        'LEFT JOIN invoices i ON i.id = j.invoice_id WHERE j.id = ?',
        [id]);
    if (r.isEmpty) throw BusinessException('Job not found');
    _checkScope(r.first);
    return r.first;
  }

  Future<List<Map<String, Object?>>> parts(String jobId) =>
      db.query('job_parts', where: 'job_id = ?', whereArgs: [jobId], orderBy: 'issued_at');

  Future<List<Map<String, Object?>>> history(String jobId) => db.rawQuery(
      'SELECT h.*, u.display_name FROM job_status_history h LEFT JOIN users u ON u.id = h.user_id WHERE h.job_id = ? ORDER BY h.id',
      [jobId]);

  /// filter: all, open, today, overdue, completed, delivered, cancelled, or a status key.
  Future<List<Map<String, Object?>>> list({String filter = 'open', String query = '', String? technicianId, String? from, String? to}) async {
    require(Perm.jobsView);
    final today = clock.today();
    final w = <String>[];
    final a = <Object?>[];
    switch (filter) {
      case 'all':
        break;
      case 'open':
        w.add("j.status NOT IN ('completed','delivered','cancelled')");
      case 'today':
        w.add("(j.booking_date = ? OR substr(COALESCE(j.scheduled_at,''),1,10) = ? OR j.expected_date = ?)");
        a.addAll([today, today, today]);
      case 'overdue':
        w.add("j.status NOT IN ('completed','delivered','cancelled') AND j.expected_date IS NOT NULL AND j.expected_date < ?");
        a.add(today);
      default:
        w.add('j.status = ?');
        a.add(filter);
    }
    if (query.trim().isNotEmpty) {
      final q = '%${query.trim()}%';
      w.add('(j.job_no LIKE ? OR c.name LIKE ? OR c.phone LIKE ? OR j.equipment_name LIKE ? OR j.serial_no LIKE ?)');
      a.addAll([q, q, q, q, q]);
    }
    final tech = session.can(Perm.jobsViewOthers) ? technicianId : (session.staffId ?? '__none__');
    if (tech != null) {
      w.add('j.technician_id = ?');
      a.add(tech);
    }
    if (from != null) {
      w.add('j.booking_date >= ?');
      a.add(from);
    }
    if (to != null) {
      w.add('j.booking_date <= ?');
      a.add(to);
    }
    return db.rawQuery(
        'SELECT j.*, c.name AS customer_name, c.phone AS customer_phone, s.name AS technician_name, sc.name_en AS category_name, '
        'sc.name_ur AS category_name_ur FROM jobs j JOIN customers c ON c.id = j.customer_id LEFT JOIN staff s ON s.id = j.technician_id '
        'LEFT JOIN service_categories sc ON sc.id = j.category_id ${w.isEmpty ? '' : 'WHERE ${w.join(' AND ')}'} '
        'ORDER BY CASE j.priority WHEN \'urgent\' THEN 0 WHEN \'high\' THEN 1 ELSE 2 END, j.booking_date DESC, j.created_at DESC LIMIT 500',
        a);
  }
}
