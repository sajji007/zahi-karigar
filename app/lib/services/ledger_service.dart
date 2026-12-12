import 'package:sqflite_common/sqlite_api.dart';

import '../core/errors.dart';
import '../core/ids.dart';
import 'base.dart';

class JLine {
  final String accountCode;
  final int debit;
  final int credit;
  final String? partyType;
  final String? partyId;
  final String? memo;
  /// Use an explicit ledger account id instead of a code (for user-created
  /// cash/bank/wallet accounts and expense categories).
  final String? accountId;
  const JLine.dr(this.accountCode, int amount, {this.partyType, this.partyId, this.memo, this.accountId})
      : debit = amount,
        credit = 0;
  const JLine.cr(this.accountCode, int amount, {this.partyType, this.partyId, this.memo, this.accountId})
      : debit = 0,
        credit = amount;
}

/// Double-entry journal. Every money event posts a balanced entry; nothing
/// is ever edited or deleted — corrections are posted as reversals.
class LedgerService extends Service {
  LedgerService(super.ctx);

  final Map<String, String> _idByCode = {};

  Future<String> accountId(DatabaseExecutor ex, String code) async {
    final cached = _idByCode[code];
    if (cached != null) return cached;
    final rows = await ex.query('ledger_accounts', columns: ['id'], where: 'code = ?', whereArgs: [code]);
    if (rows.isEmpty) throw StateError('Ledger account $code missing');
    return _idByCode[code] = rows.first['id'] as String;
  }

  Future<String?> lastClosedDate(DatabaseExecutor ex) async {
    final r = await ex.rawQuery('SELECT MAX(date) AS d FROM daily_closings');
    return r.first['d'] as String?;
  }

  /// Posts a balanced journal entry inside [ex] (the caller's transaction).
  /// Returns the entry id. If [idempotencyKey] was already used, returns the
  /// existing entry id instead of posting twice.
  Future<String> post(DatabaseExecutor ex,
      {required String date,
      required String sourceType,
      String? sourceId,
      String? memo,
      required List<JLine> lines,
      String? idempotencyKey,
      String? reversesId}) async {
    if (idempotencyKey != null) {
      final dup = await ex.query('journal_entries', columns: ['id'], where: 'idempotency_key = ?', whereArgs: [idempotencyKey]);
      if (dup.isNotEmpty) return dup.first['id'] as String;
    }
    final effective = lines.where((l) => l.debit != 0 || l.credit != 0).toList();
    if (effective.isEmpty) throw ValidationException('Nothing to post');
    var dr = 0, cr = 0;
    for (final l in effective) {
      if (l.debit < 0 || l.credit < 0) throw ValidationException('Negative journal amount');
      dr += l.debit;
      cr += l.credit;
    }
    if (dr != cr) throw StateError('Unbalanced journal: debit $dr != credit $cr');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) throw ValidationException('Invalid date $date');
    final closed = await lastClosedDate(ex);
    if (closed != null && date.compareTo(closed) <= 0 && reversesId == null) {
      if (!(ctx.session?.can('finance.backdate') ?? false)) {
        throw BusinessException('The day $date is already closed. Use a later date.');
      }
    }
    final id = newId();
    await ex.insert('journal_entries', {
      'id': id,
      'entry_no': await nextNumber(ex, 'journal', width: 6),
      'date': date,
      'source_type': sourceType,
      'source_id': sourceId,
      'memo': memo,
      'reverses_id': reversesId,
      'idempotency_key': idempotencyKey,
      'created_by': userId,
      'created_at': now,
    });
    for (final l in effective) {
      await ex.insert('journal_lines', {
        'entry_id': id,
        'account_id': l.accountId ?? await accountId(ex, l.accountCode),
        'party_type': l.partyType,
        'party_id': l.partyId,
        'debit_minor': l.debit,
        'credit_minor': l.credit,
        'memo': l.memo,
      });
    }
    return id;
  }

  /// Posts the mirror image of [entryId]. Reversing twice is rejected.
  Future<String> reverse(DatabaseExecutor ex, String entryId, {required String date, String? memo}) async {
    final e = await ex.query('journal_entries', where: 'id = ?', whereArgs: [entryId]);
    if (e.isEmpty) throw StateError('Journal $entryId not found');
    if (e.first['reversed_by_id'] != null) throw BusinessException('Entry already reversed');
    final lines = await ex.query('journal_lines', where: 'entry_id = ?', whereArgs: [entryId]);
    final rev = lines
        .map((l) => (l['debit_minor'] as int) > 0
            ? JLine.cr('', l['debit_minor'] as int,
                accountId: l['account_id'] as String, partyType: l['party_type'] as String?, partyId: l['party_id'] as String?)
            : JLine.dr('', l['credit_minor'] as int,
                accountId: l['account_id'] as String, partyType: l['party_type'] as String?, partyId: l['party_id'] as String?))
        .toList();
    final id = await post(ex,
        date: date,
        sourceType: '${e.first['source_type']}_reversal',
        sourceId: e.first['source_id'] as String?,
        memo: memo ?? 'Reversal of ${e.first['entry_no']}',
        lines: rev,
        reversesId: entryId);
    await ex.update('journal_entries', {'reversed_by_id': id}, where: 'id = ?', whereArgs: [entryId]);
    return id;
  }

  /// Debit-minus-credit balance of one account, optionally up to a date.
  Future<int> balanceById(DatabaseExecutor ex, String accId, {String? upTo, String? partyType, String? partyId}) async {
    final where = <String>['l.account_id = ?'];
    final args = <Object?>[accId];
    if (upTo != null) {
      where.add('e.date <= ?');
      args.add(upTo);
    }
    if (partyType != null) {
      where.add('l.party_type = ? AND l.party_id = ?');
      args.addAll([partyType, partyId]);
    }
    final r = await ex.rawQuery(
        'SELECT COALESCE(SUM(l.debit_minor - l.credit_minor),0) AS b FROM journal_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id WHERE ${where.join(' AND ')}',
        args);
    return (r.first['b'] as num).toInt();
  }

  Future<int> balance(DatabaseExecutor ex, String code, {String? upTo, String? partyType, String? partyId}) async =>
      balanceById(ex, await accountId(ex, code), upTo: upTo, partyType: partyType, partyId: partyId);

  /// Customer balance: positive = customer owes us, negative = advance/credit.
  Future<int> customerBalance(String customerId, {DatabaseExecutor? ex}) =>
      balance(ex ?? db, '1100', partyType: 'customer', partyId: customerId);

  /// Supplier balance: positive = we owe the supplier.
  Future<int> supplierBalance(String supplierId, {DatabaseExecutor? ex}) async =>
      -await balance(ex ?? db, '2000', partyType: 'supplier', partyId: supplierId);

  /// Outstanding staff advance (positive = staff owes us).
  Future<int> staffAdvance(String staffId, {DatabaseExecutor? ex}) =>
      balance(ex ?? db, '1300', partyType: 'staff', partyId: staffId);

  /// Integrity check: total debits must equal total credits.
  Future<bool> isBalanced() async {
    final r = await db.rawQuery('SELECT COALESCE(SUM(debit_minor),0) d, COALESCE(SUM(credit_minor),0) c FROM journal_lines');
    return r.first['d'] == r.first['c'];
  }

  /// Statement lines for a party with running balance.
  Future<List<Map<String, Object?>>> partyStatement(String accountCode, String partyType, String partyId,
      {String? from, String? to}) async {
    final acc = await accountId(db, accountCode);
    final args = <Object?>[acc, partyType, partyId];
    var extra = '';
    if (to != null) {
      extra += ' AND e.date <= ?';
      args.add(to);
    }
    final rows = await db.rawQuery(
        'SELECT e.date, e.entry_no, e.source_type, e.source_id, COALESCE(l.memo, e.memo) AS memo, '
        'l.debit_minor, l.credit_minor FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id '
        'WHERE l.account_id = ? AND l.party_type = ? AND l.party_id = ?$extra ORDER BY e.date, e.created_at, l.id',
        args);
    var run = 0;
    final out = <Map<String, Object?>>[];
    var opening = 0;
    for (final r in rows) {
      run += (r['debit_minor'] as int) - (r['credit_minor'] as int);
      if (from != null && (r['date'] as String).compareTo(from) < 0) {
        opening = run;
        continue;
      }
      out.add({...r, 'balance_minor': run});
    }
    if (from != null) out.insert(0, {'date': from, 'memo': 'Opening balance', 'debit_minor': 0, 'credit_minor': 0, 'balance_minor': opening});
    return out;
  }
}
