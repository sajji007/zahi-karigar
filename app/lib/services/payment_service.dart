import 'package:sqflite_common/sqlite_api.dart';

import '../core/errors.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'ledger_service.dart';

class PayMethod {
  static const cash = 'cash';
  static const bank = 'bank';
  static const jazzcash = 'jazzcash';
  static const easypaisa = 'easypaisa';
  static const credit = 'credit';
  static const other = 'other';
  static const all = [cash, bank, jazzcash, easypaisa, credit, other];
  static const defaultAccountCode = {cash: '1000', bank: '1010', jazzcash: '1020', easypaisa: '1021', other: '1000'};
}

class PossibleDuplicatePayment extends BusinessException {
  final Map<String, Object?> existing;
  PossibleDuplicatePayment(this.existing)
      : super('A payment of ${Money.format(existing['amount_minor'] as int)} for the same party was just recorded '
            '(${existing['receipt_no']}). Is this a second payment?');
}

class PaymentService extends Service {
  final LedgerService ledger;
  PaymentService(super.ctx, this.ledger);

  /// Ledger accounts that hold money (cash, bank, wallets).
  Future<List<Map<String, Object?>>> moneyAccounts({bool activeOnly = true}) => db.query('ledger_accounts',
      where: "subtype IN ('cash','bank','wallet')${activeOnly ? ' AND active = 1' : ''}", orderBy: 'code');

  Future<String> resolveAccount(DatabaseExecutor ex, String method, String? accountId) async {
    if (method == PayMethod.credit) throw ValidationException('"Credit" means not paid yet; record it as an unpaid balance instead');
    if (!PayMethod.all.contains(method)) throw ValidationException('Unknown payment method');
    if (accountId != null) {
      final a = await ex.query('ledger_accounts', where: "id = ? AND subtype IN ('cash','bank','wallet')", whereArgs: [accountId]);
      if (a.isEmpty) throw ValidationException('Choose a cash, bank or wallet account');
      return accountId;
    }
    return ledger.accountId(ex, PayMethod.defaultAccountCode[method]!);
  }

  Future<void> _checkDuplicate(DatabaseExecutor ex, String partyType, String partyId, int amount, String? invoiceId) async {
    final since = clock.nowUtc().subtract(const Duration(minutes: 3)).toIso8601String();
    final r = await ex.rawQuery(
        'SELECT * FROM payments WHERE party_type = ? AND party_id = ? AND amount_minor = ? AND voided = 0 '
        'AND COALESCE(invoice_id,\'\') = ? AND created_at >= ? ORDER BY created_at DESC LIMIT 1',
        [partyType, partyId, amount, invoiceId ?? '', since]);
    if (r.isNotEmpty) throw PossibleDuplicatePayment(r.first);
  }

  Future<int> invoiceBalance(DatabaseExecutor ex, String invoiceId) async {
    final inv = await ex.query('invoices', where: 'id = ?', whereArgs: [invoiceId]);
    if (inv.isEmpty) throw BusinessException('Invoice not found');
    final i = inv.first;
    return (i['total_minor'] as int) - (i['paid_minor'] as int) - (i['credited_minor'] as int);
  }

  Future<void> refreshInvoiceStatus(DatabaseExecutor ex, String invoiceId) async {
    final i = (await ex.query('invoices', where: 'id = ?', whereArgs: [invoiceId])).first;
    if (i['status'] == 'void' || i['doc_type'] != 'invoice') return;
    final total = i['total_minor'] as int, paid = i['paid_minor'] as int, credited = i['credited_minor'] as int;
    final bal = total - paid - credited;
    final status = credited >= total && total > 0
        ? 'credited'
        : bal <= 0
            ? 'paid'
            : paid > 0
                ? 'partially_paid'
                : 'issued';
    await ex.update('invoices', {'status': status, 'updated_at': now}, where: 'id = ?', whereArgs: [invoiceId]);
  }

  /// Money received from a customer: against an invoice, as a job advance,
  /// or on account. Never counted as revenue (revenue is the invoice).
  Future<String> receiveFromCustomer({
    required String customerId,
    required int amountMinor,
    required String method,
    String? accountId,
    String? date,
    String? invoiceId,
    String? jobId,
    String? reference,
    String? note,
    required String idempotencyKey,
    bool confirmDuplicate = false,
    DatabaseExecutor? ex,
  }) async {
    requireWritable(Perm.paymentsReceive);
    if (amountMinor <= 0) throw ValidationException('Amount must be more than zero');
    Future<String> run(DatabaseExecutor t) async {
      final existing = await t.query('payments', where: 'idempotency_key = ?', whereArgs: [idempotencyKey]);
      if (existing.isNotEmpty) return existing.first['id'] as String; // same form submitted twice
      if (!confirmDuplicate) await _checkDuplicate(t, 'customer', customerId, amountMinor, invoiceId);
      final acc = await resolveAccount(t, method, accountId);
      if (invoiceId != null) {
        final inv = (await t.query('invoices', where: 'id = ?', whereArgs: [invoiceId])).first;
        if (inv['customer_id'] != customerId) throw ValidationException('Invoice belongs to another customer');
        if (inv['status'] == 'void') throw BusinessException('Invoice is void');
        final bal = await invoiceBalance(t, invoiceId);
        if (amountMinor > bal) {
          throw ValidationException('Amount is more than the invoice balance (${Money.format(bal)})');
        }
      }
      final d = date ?? clock.today();
      final id = newId();
      final receipt = await nextNumber(t, 'receipt');
      final jid = await ledger.post(t, date: d, sourceType: 'payment_in', sourceId: id,
          memo: 'Receipt $receipt${note == null ? '' : ' - $note'}', idempotencyKey: 'pay:$idempotencyKey',
          lines: [JLine.dr('', amountMinor, accountId: acc), JLine.cr('1100', amountMinor, partyType: 'customer', partyId: customerId)]);
      await t.insert('payments', {
        'id': id, 'receipt_no': receipt, 'direction': 'in', 'party_type': 'customer', 'party_id': customerId,
        'account_id': acc, 'amount_minor': amountMinor, 'method': method, 'reference': Service.str(reference),
        'date': d, 'invoice_id': invoiceId, 'job_id': jobId, 'kind': invoiceId == null ? (jobId == null ? 'on_account' : 'advance') : 'payment',
        'journal_id': jid, 'idempotency_key': idempotencyKey, 'voided': 0, 'note': Service.str(note),
        'created_by': userId, 'created_at': now,
      });
      if (invoiceId != null) {
        await t.rawUpdate('UPDATE invoices SET paid_minor = paid_minor + ? WHERE id = ?', [amountMinor, invoiceId]);
        await refreshInvoiceStatus(t, invoiceId);
      }
      await audit(t, 'payment.receive', 'payment', id, {'receipt': receipt, 'amount': amountMinor, 'invoice': invoiceId, 'job': jobId});
      return id;
    }

    return ex != null ? run(ex) : db.transaction(run);
  }

  /// Applies unallocated customer money (advances / on-account) to an invoice.
  Future<void> allocateToInvoice(DatabaseExecutor t, String paymentId, String invoiceId) async {
    final p = (await t.query('payments', where: 'id = ?', whereArgs: [paymentId])).first;
    if (p['invoice_id'] != null || p['voided'] == 1) return;
    final bal = await invoiceBalance(t, invoiceId);
    final amt = p['amount_minor'] as int;
    if (amt > bal) return; // partial allocation of a single receipt is not split; it stays as customer credit
    await t.update('payments', {'invoice_id': invoiceId}, where: 'id = ?', whereArgs: [paymentId]);
    await t.rawUpdate('UPDATE invoices SET paid_minor = paid_minor + ? WHERE id = ?', [amt, invoiceId]);
    await refreshInvoiceStatus(t, invoiceId);
  }

  /// Cash given back to a customer (after a credit note or overpayment).
  /// Limited to the customer's credit balance.
  Future<String> refundToCustomer({
    required String customerId,
    required int amountMinor,
    required String method,
    String? accountId,
    String? date,
    String? reason,
    required String idempotencyKey,
  }) async {
    requireWritable(Perm.paymentsRefund);
    if (amountMinor <= 0) throw ValidationException('Amount must be more than zero');
    return db.transaction((t) async {
      final existing = await t.query('payments', where: 'idempotency_key = ?', whereArgs: [idempotencyKey]);
      if (existing.isNotEmpty) return existing.first['id'] as String;
      final bal = await ledger.customerBalance(customerId, ex: t);
      final credit = bal < 0 ? -bal : 0;
      if (amountMinor > credit) {
        throw ValidationException('Refund is more than the customer\'s credit (${Money.format(credit)}). '
            'Issue a credit note first.');
      }
      final acc = await resolveAccount(t, method, accountId);
      await _ensureFunds(t, acc, amountMinor);
      final d = date ?? clock.today();
      final id = newId();
      final no = await nextNumber(t, 'voucher');
      final jid = await ledger.post(t, date: d, sourceType: 'refund', sourceId: id, memo: 'Refund $no${reason == null ? '' : ' - $reason'}',
          lines: [JLine.dr('1100', amountMinor, partyType: 'customer', partyId: customerId), JLine.cr('', amountMinor, accountId: acc)]);
      await t.insert('payments', {
        'id': id, 'receipt_no': no, 'direction': 'out', 'party_type': 'customer', 'party_id': customerId, 'account_id': acc,
        'amount_minor': amountMinor, 'method': method, 'date': d, 'kind': 'refund', 'journal_id': jid,
        'idempotency_key': idempotencyKey, 'voided': 0, 'note': Service.str(reason), 'created_by': userId, 'created_at': now,
      });
      await audit(t, 'payment.refund', 'payment', id, {'amount': amountMinor, 'customer': customerId});
      return id;
    });
  }

  Future<String> payToSupplier({
    required String supplierId,
    required int amountMinor,
    required String method,
    String? accountId,
    String? date,
    String? purchaseId,
    String? reference,
    String? note,
    required String idempotencyKey,
    bool confirmDuplicate = false,
    DatabaseExecutor? ex,
  }) async {
    requireWritable(Perm.suppliersManage);
    if (amountMinor <= 0) throw ValidationException('Amount must be more than zero');
    Future<String> run(DatabaseExecutor t) async {
      final existing = await t.query('payments', where: 'idempotency_key = ?', whereArgs: [idempotencyKey]);
      if (existing.isNotEmpty) return existing.first['id'] as String;
      if (!confirmDuplicate) await _checkDuplicate(t, 'supplier', supplierId, amountMinor, null);
      final acc = await resolveAccount(t, method, accountId);
      await _ensureFunds(t, acc, amountMinor);
      final d = date ?? clock.today();
      final id = newId();
      final no = await nextNumber(t, 'voucher');
      final jid = await ledger.post(t, date: d, sourceType: 'payment_out', sourceId: id, memo: 'Supplier payment $no',
          lines: [JLine.dr('2000', amountMinor, partyType: 'supplier', partyId: supplierId), JLine.cr('', amountMinor, accountId: acc)]);
      await t.insert('payments', {
        'id': id, 'receipt_no': no, 'direction': 'out', 'party_type': 'supplier', 'party_id': supplierId, 'account_id': acc,
        'amount_minor': amountMinor, 'method': method, 'reference': Service.str(reference), 'date': d, 'purchase_id': purchaseId,
        'kind': 'payment', 'journal_id': jid, 'idempotency_key': idempotencyKey, 'voided': 0, 'note': Service.str(note),
        'created_by': userId, 'created_at': now,
      });
      await audit(t, 'payment.supplier', 'payment', id, {'amount': amountMinor, 'supplier': supplierId});
      return id;
    }

    return ex != null ? run(ex) : db.transaction(run);
  }

  /// Warns (does not block) when paying out more than the account holds;
  /// cash accounts are blocked because physical cash cannot go negative.
  Future<void> _ensureFunds(DatabaseExecutor t, String accountId, int amount) async {
    final a = (await t.query('ledger_accounts', where: 'id = ?', whereArgs: [accountId])).first;
    if (a['subtype'] != 'cash') return;
    final bal = await ledger.balanceById(t, accountId);
    if (bal < amount) {
      throw BusinessException('${a['name']} has only ${Money.format(bal)}. Record the cash first or use another account.');
    }
  }

  /// Voids a payment by posting a reversal. The original stays for audit.
  Future<void> voidPayment(String paymentId, String reason) async {
    requireWritable(Perm.paymentsVoid);
    if (reason.trim().isEmpty) throw ValidationException('Reason is required');
    await db.transaction((t) async {
      final p = (await t.query('payments', where: 'id = ?', whereArgs: [paymentId])).first;
      if (p['voided'] == 1) throw BusinessException('Payment already voided');
      if (p['direction'] == 'in' && p['party_type'] == 'customer') {
        // Do not let a void leave the customer with a refunded-but-voided state that makes cash negative.
        final acc = p['account_id'] as String;
        final a = (await t.query('ledger_accounts', where: 'id = ?', whereArgs: [acc])).first;
        if (a['subtype'] == 'cash') {
          final bal = await ledger.balanceById(t, acc);
          if (bal < (p['amount_minor'] as int)) {
            throw BusinessException('Cash in hand is lower than this receipt; it may already have been spent.');
          }
        }
      }
      await ledger.reverse(t, p['journal_id'] as String, date: clock.today(), memo: 'Void ${p['receipt_no']}: $reason');
      await t.update('payments', {'voided': 1, 'void_reason': reason}, where: 'id = ?', whereArgs: [paymentId]);
      final inv = p['invoice_id'] as String?;
      if (inv != null) {
        await t.rawUpdate('UPDATE invoices SET paid_minor = paid_minor - ? WHERE id = ?', [p['amount_minor'], inv]);
        await refreshInvoiceStatus(t, inv);
      }
      await audit(t, 'payment.void', 'payment', paymentId, {'reason': reason});
    });
  }

  Future<List<Map<String, Object?>>> list({String? partyType, String? partyId, String? from, String? to, int limit = 500}) {
    final w = <String>['1=1'];
    final a = <Object?>[];
    if (partyType != null) {
      w.add('p.party_type = ? AND p.party_id = ?');
      a.addAll([partyType, partyId]);
    }
    if (from != null) {
      w.add('p.date >= ?');
      a.add(from);
    }
    if (to != null) {
      w.add('p.date <= ?');
      a.add(to);
    }
    return db.rawQuery(
        'SELECT p.*, COALESCE(c.name, s.name) AS party_name, la.name AS account_name, i.invoice_no FROM payments p '
        "LEFT JOIN customers c ON p.party_type = 'customer' AND c.id = p.party_id "
        "LEFT JOIN suppliers s ON p.party_type = 'supplier' AND s.id = p.party_id "
        'LEFT JOIN ledger_accounts la ON la.id = p.account_id LEFT JOIN invoices i ON i.id = p.invoice_id '
        'WHERE ${w.join(' AND ')} ORDER BY p.date DESC, p.created_at DESC LIMIT $limit',
        a);
  }
}
