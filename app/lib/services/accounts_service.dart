import '../core/errors.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'ledger_service.dart';
import 'payment_service.dart';

/// Cash / bank / wallet accounts, expenses, other income, transfers, owner
/// money and daily closing.
class AccountsService extends Service {
  final LedgerService ledger;
  final PaymentService payments;
  AccountsService(super.ctx, this.ledger, this.payments);

  Future<List<Map<String, Object?>>> moneyAccountsWithBalance() async {
    require(Perm.financeView);
    final accs = await payments.moneyAccounts(activeOnly: false);
    return [for (final a in accs) {...a, 'balance_minor': await ledger.balanceById(db, a['id'] as String)}];
  }

  Future<int> totalMoney() async {
    final r = await db.rawQuery(
        "SELECT COALESCE(SUM(l.debit_minor - l.credit_minor),0) b FROM journal_lines l JOIN ledger_accounts a ON a.id = l.account_id "
        "WHERE a.subtype IN ('cash','bank','wallet')");
    return (r.first['b'] as num).toInt();
  }

  /// Adds a cash, bank or wallet account (e.g. "Meezan Bank", "Shop drawer 2").
  Future<String> addMoneyAccount(String name, String subtype, {int openingBalanceMinor = 0}) async {
    requireWritable(Perm.financeManage);
    if (!['cash', 'bank', 'wallet'].contains(subtype)) throw ValidationException('Invalid account type');
    if (name.trim().isEmpty) throw ValidationException('Name is required');
    final id = newId();
    await db.transaction((t) async {
      final base = subtype == 'cash' ? 1030 : subtype == 'bank' ? 1040 : 1060;
      var code = base;
      while ((await t.query('ledger_accounts', where: 'code = ?', whereArgs: ['$code'])).isNotEmpty) {
        code++;
      }
      if (code >= 1100) throw BusinessException('Too many accounts of this type');
      await t.insert('ledger_accounts', {
        'id': id, 'code': '$code', 'name': name.trim(), 'kind': 'asset', 'subtype': subtype, 'is_system': 0, 'active': 1, 'created_at': now,
      });
      if (openingBalanceMinor != 0) {
        await _opening(t, id, openingBalanceMinor);
      }
      await audit(t, 'account.add', 'ledger_account', id, {'name': name});
    });
    return id;
  }

  Future<void> _opening(dynamic t, String accountId, int amount) async {
    final a = amount.abs();
    await ledger.post(t, date: clock.today(), sourceType: 'opening_balance', sourceId: accountId, memo: 'Opening balance',
        lines: amount > 0 ? [JLine.dr('', a, accountId: accountId), JLine.cr('3900', a)] : [JLine.dr('3900', a), JLine.cr('', a, accountId: accountId)]);
  }

  /// Opening balance for an existing money account (once).
  Future<void> setOpeningBalance(String accountId, int amountMinor) async {
    requireWritable(Perm.financeManage);
    final existing = await db.query('journal_entries', where: "source_type = 'opening_balance' AND source_id = ?", whereArgs: [accountId]);
    if (existing.isNotEmpty) throw BusinessException('Opening balance already set. Use an adjustment instead.');
    await db.transaction((t) async {
      await _opening(t, accountId, amountMinor);
      await audit(t, 'account.opening', 'ledger_account', accountId, {'amount': amountMinor});
    });
  }

  Future<void> renameAccount(String accountId, String name, {bool? active}) async {
    requireWritable(Perm.financeManage);
    await db.update('ledger_accounts', {'name': name.trim(), if (active != null) 'active': active ? 1 : 0}, where: 'id = ?', whereArgs: [accountId]);
    await audit(db, 'account.rename', 'ledger_account', accountId, {'name': name, 'active': active});
  }

  // ---- Expense categories (customisable) ----
  Future<List<Map<String, Object?>>> expenseCategories({bool activeOnly = true}) => db.query('ledger_accounts',
      where: "kind = 'expense' AND subtype IN ('expense_category')${activeOnly ? ' AND active = 1' : ''}", orderBy: 'name');

  Future<String> saveExpenseCategory({String? id, required String name, String? nameUr, bool active = true}) async {
    requireWritable(Perm.financeManage);
    if (name.trim().isEmpty) throw ValidationException('Name is required');
    if (id != null) {
      await db.update('ledger_accounts', {'name': name.trim(), 'name_ur': Service.str(nameUr), 'active': active ? 1 : 0},
          where: "id = ? AND subtype = 'expense_category'", whereArgs: [id]);
      await audit(db, 'expense_category.update', 'ledger_account', id);
      return id;
    }
    final nid = newId();
    await db.transaction((t) async {
      var code = 5300;
      while ((await t.query('ledger_accounts', where: 'code = ?', whereArgs: ['$code'])).isNotEmpty) {
        code++;
      }
      await t.insert('ledger_accounts', {
        'id': nid, 'code': '$code', 'name': name.trim(), 'name_ur': Service.str(nameUr), 'kind': 'expense',
        'subtype': 'expense_category', 'is_system': 0, 'active': 1, 'created_at': now,
      });
      await audit(t, 'expense_category.add', 'ledger_account', nid, {'name': name});
    });
    return nid;
  }

  Future<String> recordExpense({required String categoryAccountId, required int amountMinor, required String method,
      String? accountId, String? date, String? note, String? jobId, required String idempotencyKey}) async {
    requireWritable(Perm.expensesCreate);
    if (amountMinor <= 0) throw ValidationException('Amount must be more than zero');
    return db.transaction((t) async {
      final cat = await t.query('ledger_accounts', where: "id = ? AND kind = 'expense'", whereArgs: [categoryAccountId]);
      if (cat.isEmpty) throw ValidationException('Choose an expense category');
      final acc = await payments.resolveAccount(t, method, accountId);
      await _checkCash(t, acc, amountMinor);
      final id = await ledger.post(t, date: date ?? clock.today(), sourceType: 'expense', sourceId: jobId,
          memo: '${cat.first['name']}${note == null || note.isEmpty ? '' : ' - $note'}', idempotencyKey: 'exp:$idempotencyKey',
          lines: [JLine.dr('', amountMinor, accountId: categoryAccountId), JLine.cr('', amountMinor, accountId: acc)]);
      await audit(t, 'expense.create', 'journal', id, {'amount': amountMinor, 'category': cat.first['name']});
      return id;
    });
  }

  Future<String> recordOtherIncome({required int amountMinor, required String method, String? accountId, String? date,
      required String note, required String idempotencyKey}) async {
    requireWritable(Perm.financeManage);
    if (amountMinor <= 0) throw ValidationException('Amount must be more than zero');
    return db.transaction((t) async {
      final acc = await payments.resolveAccount(t, method, accountId);
      final id = await ledger.post(t, date: date ?? clock.today(), sourceType: 'other_income', memo: note,
          idempotencyKey: 'inc:$idempotencyKey', lines: [JLine.dr('', amountMinor, accountId: acc), JLine.cr('4090', amountMinor)]);
      await audit(t, 'income.create', 'journal', id, {'amount': amountMinor});
      return id;
    });
  }

  /// Moves money between own accounts. Never affects profit.
  Future<String> transfer({required String fromAccountId, required String toAccountId, required int amountMinor,
      String? date, String? note, required String idempotencyKey}) async {
    requireWritable(Perm.financeManage);
    if (fromAccountId == toAccountId) throw ValidationException('Choose two different accounts');
    if (amountMinor <= 0) throw ValidationException('Amount must be more than zero');
    return db.transaction((t) async {
      await _checkCash(t, fromAccountId, amountMinor);
      final id = await ledger.post(t, date: date ?? clock.today(), sourceType: 'transfer', memo: note ?? 'Transfer',
          idempotencyKey: 'trf:$idempotencyKey',
          lines: [JLine.dr('', amountMinor, accountId: toAccountId), JLine.cr('', amountMinor, accountId: fromAccountId)]);
      await audit(t, 'transfer.create', 'journal', id, {'amount': amountMinor});
      return id;
    });
  }

  /// Owner puts own money in (investment) or takes money out (drawings).
  /// Neither is business income or expense.
  Future<String> ownerMoney({required bool investment, required int amountMinor, required String method, String? accountId,
      String? date, String? note, required String idempotencyKey}) async {
    requireWritable(Perm.financeManage);
    if (amountMinor <= 0) throw ValidationException('Amount must be more than zero');
    return db.transaction((t) async {
      final acc = await payments.resolveAccount(t, method, accountId);
      if (!investment) await _checkCash(t, acc, amountMinor);
      final id = await ledger.post(t, date: date ?? clock.today(), sourceType: investment ? 'owner_investment' : 'owner_drawing',
          memo: note ?? (investment ? 'Owner investment' : 'Owner drawing'), idempotencyKey: 'own:$idempotencyKey',
          lines: investment
              ? [JLine.dr('', amountMinor, accountId: acc), JLine.cr('3000', amountMinor)]
              : [JLine.dr('3100', amountMinor), JLine.cr('', amountMinor, accountId: acc)]);
      await audit(t, investment ? 'owner.investment' : 'owner.drawing', 'journal', id, {'amount': amountMinor});
      return id;
    });
  }

  Future<void> _checkCash(dynamic t, String accountId, int amount) async {
    final a = (await t.query('ledger_accounts', where: 'id = ?', whereArgs: [accountId])).first;
    if (a['subtype'] != 'cash') return;
    final bal = await ledger.balanceById(t, accountId);
    if (bal < amount) throw BusinessException('${a['name']} has only ${Money.format(bal)}');
  }

  /// Reverses an expense / income / transfer / owner entry.
  Future<void> voidEntry(String journalId, String reason) async {
    requireWritable(Perm.financeManage);
    if (reason.trim().isEmpty) throw ValidationException('Reason is required');
    await db.transaction((t) async {
      final e = (await t.query('journal_entries', where: 'id = ?', whereArgs: [journalId])).first;
      const allowed = ['expense', 'other_income', 'transfer', 'owner_investment', 'owner_drawing'];
      if (!allowed.contains(e['source_type'])) {
        throw BusinessException('This entry belongs to an invoice, payment or stock record. Void it from there.');
      }
      await ledger.reverse(t, journalId, date: clock.today(), memo: 'Void ${e['entry_no']}: $reason');
      await audit(t, 'journal.void', 'journal', journalId, {'reason': reason});
    });
  }

  /// Daily cashbook: every movement of one money account on [date] with
  /// opening and closing balance.
  Future<Map<String, Object?>> cashbook(String accountId, String date) async {
    require(Perm.financeView);
    final prev = await ledger.balanceById(db, accountId, upTo: _dayBefore(date));
    final rows = await db.rawQuery(
        'SELECT e.id AS journal_id, e.entry_no, e.source_type, e.memo, e.created_at, l.debit_minor, l.credit_minor, e.reversed_by_id '
        'FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id WHERE l.account_id = ? AND e.date = ? ORDER BY e.created_at, l.id',
        [accountId, date]);
    final inflow = rows.fold<int>(0, (s, r) => s + (r['debit_minor'] as int));
    final outflow = rows.fold<int>(0, (s, r) => s + (r['credit_minor'] as int));
    return {'opening': prev, 'in': inflow, 'out': outflow, 'closing': prev + inflow - outflow, 'lines': rows};
  }

  String _dayBefore(String d) {
    final p = d.split('-').map(int.parse).toList();
    final dt = DateTime(p[0], p[1], p[2]).subtract(const Duration(days: 1));
    return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  /// Closes the day for a money account: records counted cash and posts any
  /// shortage/excess. After closing, that date is locked for new entries.
  Future<String> closeDay(String accountId, String date, int countedMinor) async {
    requireWritable(Perm.dailyClose);
    if (date.compareTo(clock.today()) > 0) throw ValidationException('Cannot close a future date');
    return db.transaction((t) async {
      final existing = await t.query('daily_closings', where: 'date = ? AND account_id = ?', whereArgs: [date, accountId]);
      if (existing.isNotEmpty) throw BusinessException('This day is already closed for this account');
      final system = await ledger.balanceById(t, accountId, upTo: date);
      final diff = countedMinor - system;
      String? jid;
      if (diff != 0) {
        jid = await ledger.post(t, date: date, sourceType: 'cash_difference', memo: diff < 0 ? 'Cash short at closing' : 'Cash over at closing',
            lines: diff < 0
                ? [JLine.dr('5290', -diff), JLine.cr('', -diff, accountId: accountId)]
                : [JLine.dr('', diff, accountId: accountId), JLine.cr('5290', diff)]);
      }
      final id = newId();
      await t.insert('daily_closings', {
        'id': id, 'date': date, 'account_id': accountId, 'system_balance_minor': system, 'counted_minor': countedMinor,
        'difference_minor': diff, 'journal_id': jid, 'closed_by': userId, 'created_at': now,
      });
      await audit(t, 'day.close', 'daily_closing', id, {'date': date, 'difference': diff});
      return id;
    });
  }

  Future<List<Map<String, Object?>>> closings() => db.rawQuery(
      'SELECT d.*, a.name AS account_name, u.display_name AS closed_by_name FROM daily_closings d '
      'JOIN ledger_accounts a ON a.id = d.account_id LEFT JOIN users u ON u.id = d.closed_by ORDER BY d.date DESC LIMIT 200');

  /// Recent expense / income / transfer / owner entries for the Khata screen.
  Future<List<Map<String, Object?>>> recentEntries({String? from, String? to, String? type}) => db.rawQuery(
      'SELECT e.*, (SELECT SUM(debit_minor) FROM journal_lines WHERE entry_id = e.id) AS amount_minor FROM journal_entries e '
      "WHERE e.source_type IN ('expense','other_income','transfer','owner_investment','owner_drawing','cash_difference') "
      'AND (? IS NULL OR e.source_type = ?) AND (? IS NULL OR e.date >= ?) AND (? IS NULL OR e.date <= ?) '
      'ORDER BY e.date DESC, e.created_at DESC LIMIT 300',
      [type, type, from, from, to, to]);
}
