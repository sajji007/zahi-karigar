import '../core/errors.dart';
import '../core/ids.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'ledger_service.dart';

class CustomerService extends Service {
  final LedgerService ledger;
  CustomerService(super.ctx, this.ledger);

  static const types = ['home', 'business', 'industrial'];

  /// Customers with the same phone or exactly the same name (case-insensitive).
  Future<List<Map<String, Object?>>> findDuplicates(String name, String? phone, {String? excludeId}) async {
    final norm = normalizePhone(phone);
    final rows = await db.rawQuery(
        'SELECT * FROM customers WHERE ((phone_norm = ? AND ? <> \'\') OR LOWER(TRIM(name)) = LOWER(TRIM(?))) '
        'AND id <> ? ORDER BY archived, name',
        [norm, norm, name, excludeId ?? '']);
    return rows;
  }

  Future<String> create({
    required String name,
    String? phone,
    String? whatsapp,
    String type = 'home',
    String? notes,
    String? address,
    String? city,
    bool allowDuplicate = false,
    int openingBalanceMinor = 0,
  }) async {
    requireWritable(Perm.customersCreate);
    if (name.trim().isEmpty) throw ValidationException('Customer name is required');
    if (!types.contains(type)) throw ValidationException('Invalid customer type');
    if (phone != null && phone.trim().isNotEmpty && normalizePhone(phone).length < 7) {
      throw ValidationException('Phone number looks wrong');
    }
    if (!allowDuplicate) {
      final d = await findDuplicates(name, phone);
      if (d.isNotEmpty) throw DuplicateCustomerException(d);
    }
    final id = newId();
    await db.transaction((t) async {
      final code = await nextNumber(t, 'customer');
      await t.insert('customers', {
        'id': id, 'code': code, 'name': name.trim(), 'phone': Service.str(phone),
        'phone_norm': normalizePhone(phone), 'whatsapp': Service.str(whatsapp) ?? Service.str(phone),
        'customer_type': type, 'notes': Service.str(notes), 'archived': 0, 'created_at': now, 'updated_at': now,
      });
      if (address != null && address.trim().isNotEmpty) {
        await t.insert('customer_addresses', {
          'id': newId(), 'customer_id': id, 'label': 'Main', 'address': address.trim(), 'city': Service.str(city),
          'is_default': 1, 'created_at': now,
        });
      }
      if (openingBalanceMinor != 0) {
        final amt = openingBalanceMinor.abs();
        await ledger.post(t, date: clock.today(), sourceType: 'opening_balance', sourceId: id,
            memo: 'Opening balance', lines: openingBalanceMinor > 0
                ? [JLine.dr('1100', amt, partyType: 'customer', partyId: id), JLine.cr('3900', amt)]
                : [JLine.dr('3900', amt), JLine.cr('1100', amt, partyType: 'customer', partyId: id)]);
      }
      await audit(t, 'customer.create', 'customer', id, {'code': code, 'name': name});
    });
    return id;
  }

  Future<void> update(String id, {required String name, String? phone, String? whatsapp, required String type, String? notes,
      bool allowDuplicate = false}) async {
    requireWritable(Perm.customersEdit);
    if (name.trim().isEmpty) throw ValidationException('Customer name is required');
    if (!allowDuplicate) {
      final d = await findDuplicates(name, phone, excludeId: id);
      if (d.isNotEmpty) throw DuplicateCustomerException(d);
    }
    await db.transaction((t) async {
      await t.update('customers', {
        'name': name.trim(), 'phone': Service.str(phone), 'phone_norm': normalizePhone(phone),
        'whatsapp': Service.str(whatsapp) ?? Service.str(phone), 'customer_type': type, 'notes': Service.str(notes),
        'updated_at': now,
      }, where: 'id = ?', whereArgs: [id]);
      await audit(t, 'customer.update', 'customer', id, {'name': name});
    });
  }

  Future<void> setArchived(String id, bool archived) async {
    requireWritable(Perm.customersArchive);
    await db.update('customers', {'archived': archived ? 1 : 0, 'updated_at': now}, where: 'id = ?', whereArgs: [id]);
    await audit(db, archived ? 'customer.archive' : 'customer.unarchive', 'customer', id);
  }

  Future<bool> hasFinancialRecords(String id) async {
    final r = await db.rawQuery('''SELECT
      (SELECT COUNT(*) FROM jobs WHERE customer_id = ?) +
      (SELECT COUNT(*) FROM invoices WHERE customer_id = ?) +
      (SELECT COUNT(*) FROM payments WHERE party_type = 'customer' AND party_id = ?) +
      (SELECT COUNT(*) FROM quotations WHERE customer_id = ?) +
      (SELECT COUNT(*) FROM journal_lines WHERE party_type = 'customer' AND party_id = ?) AS c''', [id, id, id, id, id]);
    return (r.first['c'] as int) > 0;
  }

  /// Deletes only customers with no jobs, invoices, payments or ledger lines.
  /// Customers with records must be archived instead.
  Future<void> delete(String id) async {
    requireWritable(Perm.customersArchive);
    if (await hasFinancialRecords(id)) {
      throw BusinessException('This customer has jobs or payments. Archive the customer instead of deleting.');
    }
    await db.transaction((t) async {
      await t.delete('customer_addresses', where: 'customer_id = ?', whereArgs: [id]);
      await t.delete('equipment', where: 'customer_id = ?', whereArgs: [id]);
      await t.delete('customers', where: 'id = ?', whereArgs: [id]);
      await audit(t, 'customer.delete', 'customer', id);
    });
  }

  Future<List<Map<String, Object?>>> search(String query, {bool includeArchived = false, int limit = 200}) async {
    require(Perm.customersView);
    final q = query.trim();
    final norm = normalizePhone(q);
    final where = <String>[];
    final args = <Object?>[];
    if (!includeArchived) where.add('c.archived = 0');
    if (q.isNotEmpty) {
      where.add('(c.name LIKE ? OR c.code LIKE ? OR c.phone LIKE ?${norm.length >= 3 ? ' OR c.phone_norm LIKE ?' : ''})');
      args.addAll(['%$q%', '%$q%', '%$q%', if (norm.length >= 3) '%$norm%']);
    }
    final acc = await ledger.accountId(db, '1100');
    return db.rawQuery(
        'SELECT c.*, COALESCE((SELECT SUM(l.debit_minor - l.credit_minor) FROM journal_lines l '
        'WHERE l.account_id = ? AND l.party_type = \'customer\' AND l.party_id = c.id), 0) AS balance_minor '
        'FROM customers c ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY c.name LIMIT $limit',
        [acc, ...args]);
  }

  Future<Map<String, Object?>?> get(String id) async {
    require(Perm.customersView);
    final r = await db.query('customers', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  Future<List<Map<String, Object?>>> addresses(String customerId) =>
      db.query('customer_addresses', where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'is_default DESC, created_at');

  Future<String> addAddress(String customerId, String address, {String? label, String? city, bool makeDefault = false}) async {
    requireWritable(Perm.customersEdit);
    if (address.trim().isEmpty) throw ValidationException('Address is required');
    final id = newId();
    await db.transaction((t) async {
      final count = (await t.rawQuery('SELECT COUNT(*) c FROM customer_addresses WHERE customer_id = ?', [customerId])).first['c'] as int;
      if (makeDefault || count == 0) {
        await t.update('customer_addresses', {'is_default': 0}, where: 'customer_id = ?', whereArgs: [customerId]);
      }
      await t.insert('customer_addresses', {
        'id': id, 'customer_id': customerId, 'label': Service.str(label), 'address': address.trim(),
        'city': Service.str(city), 'is_default': (makeDefault || count == 0) ? 1 : 0, 'created_at': now,
      });
      await audit(t, 'customer.address_add', 'customer', customerId);
    });
    return id;
  }

  Future<void> removeAddress(String addressId) async {
    requireWritable(Perm.customersEdit);
    final used = await db.rawQuery('SELECT COUNT(*) c FROM jobs WHERE address_id = ?', [addressId]);
    if ((used.first['c'] as int) > 0) throw BusinessException('Address is used by a job and cannot be removed');
    await db.delete('customer_addresses', where: 'id = ?', whereArgs: [addressId]);
  }

  Future<List<Map<String, Object?>>> jobs(String customerId) => db.query('jobs',
      where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'booking_date DESC, created_at DESC');

  Future<List<Map<String, Object?>>> payments(String customerId) => db.query('payments',
      where: "party_type = 'customer' AND party_id = ?", whereArgs: [customerId], orderBy: 'date DESC, created_at DESC');

  Future<int> balance(String customerId) => ledger.customerBalance(customerId);

  Future<List<Map<String, Object?>>> statement(String customerId, {String? from, String? to}) {
    require(Perm.customersView);
    return ledger.partyStatement('1100', 'customer', customerId, from: from, to: to);
  }

  // ---- Equipment (service history) ----
  Future<List<Map<String, Object?>>> equipment(String customerId) =>
      db.query('equipment', where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'name');

  Future<String> saveEquipment({String? id, required String customerId, required String name, String? brand, String? model,
      String? serial, String? installDate, int? serviceIntervalDays, String? nextServiceDate, String? notes}) async {
    requireWritable(Perm.customersEdit);
    if (name.trim().isEmpty) throw ValidationException('Equipment name is required');
    final eid = id ?? newId();
    final data = {
      'customer_id': customerId, 'name': name.trim(), 'brand': Service.str(brand), 'model': Service.str(model),
      'serial_no': Service.str(serial), 'install_date': Service.str(installDate), 'service_interval_days': serviceIntervalDays,
      'next_service_date': Service.str(nextServiceDate), 'notes': Service.str(notes), 'updated_at': now,
    };
    if (id == null) {
      await db.insert('equipment', {...data, 'id': eid, 'created_at': now});
    } else {
      await db.update('equipment', data, where: 'id = ?', whereArgs: [id]);
    }
    await audit(db, 'equipment.save', 'equipment', eid);
    return eid;
  }
}

class DuplicateCustomerException extends BusinessException {
  final List<Map<String, Object?>> matches;
  DuplicateCustomerException(this.matches) : super('A customer with this name or phone already exists');
}

class CategoryService extends Service {
  CategoryService(super.ctx);

  Future<List<Map<String, Object?>>> list({bool activeOnly = false, String? parentId, bool all = false}) {
    final where = <String>[];
    final args = <Object?>[];
    if (activeOnly) where.add('active = 1');
    if (!all) {
      if (parentId == null) {
        where.add('parent_id IS NULL');
      } else {
        where.add('parent_id = ?');
        args.add(parentId);
      }
    }
    return db.query('service_categories',
        where: where.isEmpty ? null : where.join(' AND '), whereArgs: args, orderBy: 'sort_order, name_en');
  }

  Future<String> save({String? id, required String nameEn, String? nameUr, String? parentId, bool active = true}) async {
    requireWritable(Perm.settings);
    if (nameEn.trim().isEmpty) throw ValidationException('Category name is required');
    final cid = id ?? newId();
    if (id == null) {
      final max = (await db.rawQuery('SELECT COALESCE(MAX(sort_order),0)+1 m FROM service_categories')).first['m'];
      await db.insert('service_categories', {
        'id': cid, 'parent_id': parentId, 'name_en': nameEn.trim(), 'name_ur': Service.str(nameUr),
        'active': active ? 1 : 0, 'sort_order': max, 'created_at': now, 'updated_at': now,
      });
    } else {
      await db.update('service_categories',
          {'name_en': nameEn.trim(), 'name_ur': Service.str(nameUr), 'active': active ? 1 : 0, 'updated_at': now},
          where: 'id = ?', whereArgs: [id]);
    }
    await audit(db, 'category.save', 'category', cid, {'name': nameEn, 'active': active});
    return cid;
  }
}

class SupplierService extends Service {
  final LedgerService ledger;
  SupplierService(super.ctx, this.ledger);

  Future<String> save({String? id, required String name, String? contactPerson, String? phone, String? whatsapp,
      String? address, String? city, String? notes, int openingBalanceMinor = 0}) async {
    requireWritable(Perm.suppliersManage);
    if (name.trim().isEmpty) throw ValidationException('Supplier name is required');
    final sid = id ?? newId();
    await db.transaction((t) async {
      final data = {
        'name': name.trim(), 'contact_person': Service.str(contactPerson), 'phone': Service.str(phone),
        'whatsapp': Service.str(whatsapp) ?? Service.str(phone), 'address': Service.str(address),
        'city': Service.str(city), 'notes': Service.str(notes), 'updated_at': now,
      };
      if (id == null) {
        await t.insert('suppliers', {...data, 'id': sid, 'code': await nextNumber(t, 'supplier'), 'archived': 0, 'created_at': now});
        if (openingBalanceMinor > 0) {
          // We owe the supplier this amount from before.
          await ledger.post(t, date: clock.today(), sourceType: 'opening_balance', sourceId: sid, memo: 'Opening balance',
              lines: [JLine.dr('3900', openingBalanceMinor), JLine.cr('2000', openingBalanceMinor, partyType: 'supplier', partyId: sid)]);
        }
      } else {
        await t.update('suppliers', data, where: 'id = ?', whereArgs: [id]);
      }
      await audit(t, 'supplier.save', 'supplier', sid, {'name': name});
    });
    return sid;
  }

  Future<void> setArchived(String id, bool archived) async {
    requireWritable(Perm.suppliersManage);
    await db.update('suppliers', {'archived': archived ? 1 : 0, 'updated_at': now}, where: 'id = ?', whereArgs: [id]);
    await audit(db, 'supplier.archive', 'supplier', id, {'archived': archived});
  }

  Future<List<Map<String, Object?>>> list({String query = '', bool includeArchived = false}) async {
    require(Perm.suppliersView);
    final acc = await ledger.accountId(db, '2000');
    final q = query.trim();
    return db.rawQuery(
        'SELECT s.*, COALESCE((SELECT SUM(l.credit_minor - l.debit_minor) FROM journal_lines l WHERE l.account_id = ? '
        "AND l.party_type = 'supplier' AND l.party_id = s.id),0) AS balance_minor FROM suppliers s "
        'WHERE (? = 1 OR s.archived = 0) AND (s.name LIKE ? OR COALESCE(s.phone,\'\') LIKE ? OR s.code LIKE ?) ORDER BY s.name',
        [acc, includeArchived ? 1 : 0, '%$q%', '%$q%', '%$q%']);
  }

  Future<Map<String, Object?>?> get(String id) async {
    final r = await db.query('suppliers', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  Future<List<Map<String, Object?>>> statement(String supplierId, {String? from, String? to}) async {
    require(Perm.suppliersView);
    // Present as "we owe" positive.
    final rows = await ledger.partyStatement('2000', 'supplier', supplierId, from: from, to: to);
    return rows.map((r) => {...r, 'balance_minor': -(r['balance_minor'] as int)}).toList();
  }
}
