import '../core/clock.dart';
import '../core/permissions.dart';
import 'accounts_service.dart';
import 'base.dart';
import 'inventory_service.dart';
import 'invoice_service.dart';
import 'job_service.dart';
import 'ledger_service.dart';

class DashboardData {
  final int todaysJobs, pendingJobs, completedToday, overdueJobs, upcomingBookings;
  final int? receivedToday, expensesToday, outstanding, availableCash, monthProfit;
  final int lowStock, warrantyReminders, maintenanceDue;
  final List<Map<String, Object?>> nextBookings;
  /// Money received from customers on each of the last 7 days, oldest first. Null without finance access.
  final List<(String, int)>? week;
  DashboardData({required this.todaysJobs, required this.pendingJobs, required this.completedToday, required this.overdueJobs,
      required this.upcomingBookings, this.receivedToday, this.expensesToday, this.outstanding, this.availableCash,
      this.monthProfit, required this.lowStock, required this.warrantyReminders, required this.maintenanceDue,
      required this.nextBookings, this.week});
}

/// Figures for the home screen. Money figures are only returned to users who
/// may see finance; technicians see their own work only.
class DashboardService extends Service {
  final LedgerService ledger;
  final AccountsService accounts;
  final InventoryService inventory;
  final InvoiceService invoices;
  DashboardService(super.ctx, this.ledger, this.accounts, this.inventory, this.invoices);

  Future<int> _count(String sql, [List<Object?> args = const []]) async =>
      (await db.rawQuery(sql, args)).first.values.first as int? ?? 0;

  Future<DashboardData> load() async {
    final today = clock.today();
    final s = ctx.session;
    final scoped = s != null && !s.can(Perm.jobsViewOthers) && s.staffId != null;
    final techFilter = scoped ? ' AND technician_id = ?' : '';
    final techArgs = scoped ? [s.staffId] : <Object?>[];
    final open = JobStatus.open.map((e) => "'$e'").join(',');

    final todaysJobs = await _count(
        "SELECT COUNT(*) FROM jobs WHERE status IN ($open) AND (substr(scheduled_at,1,10) = ? OR expected_date = ? OR booking_date = ?)$techFilter",
        [today, today, today, ...techArgs]);
    final pending = await _count('SELECT COUNT(*) FROM jobs WHERE status IN ($open)$techFilter', techArgs);
    final completedToday = await _count(
        "SELECT COUNT(*) FROM jobs WHERE status IN ('completed','delivered') AND completed_date = ?$techFilter", [today, ...techArgs]);
    final overdue = await _count(
        "SELECT COUNT(*) FROM jobs WHERE status IN ($open) AND COALESCE(expected_date, substr(scheduled_at,1,10)) < ?$techFilter",
        [today, ...techArgs]);
    final nowStamp = '${today}T${_hhmm(clock.nowLocal())}';
    final weekAhead = '${addDays(today, 7)}T23:59';
    final upcomingArgs = [nowStamp, weekAhead, ...techArgs];
    final upcoming = await _count(
        "SELECT COUNT(*) FROM appointments WHERE status = 'scheduled' AND start_at >= ? AND start_at <= ?$techFilter", upcomingArgs);
    final next = await db.rawQuery('''
        SELECT a.*, c.name AS customer_name, st.name AS technician_name FROM appointments a
        LEFT JOIN customers c ON c.id = a.customer_id LEFT JOIN staff st ON st.id = a.technician_id
        WHERE a.status = 'scheduled' AND a.start_at >= ? AND a.start_at <= ?${scoped ? ' AND a.technician_id = ?' : ''}
        ORDER BY a.start_at LIMIT 5''', upcomingArgs);

    int? received, expenses, outstanding, cash, profit;
    List<(String, int)>? week;
    if (s == null || s.can(Perm.financeView)) {
      received = await _count('''SELECT COALESCE(SUM(amount_minor),0) FROM payments
          WHERE direction = 'in' AND party_type = 'customer' AND voided = 0 AND date = ?''', [today]);
      final first = addDays(today, -6);
      final byDay = {
        for (final r in await db.rawQuery('''SELECT date, SUM(amount_minor) AS total FROM payments
            WHERE direction = 'in' AND party_type = 'customer' AND voided = 0 AND date BETWEEN ? AND ? GROUP BY date''', [first, today]))
          r['date'] as String: (r['total'] as num).toInt(),
      };
      week = [for (var i = 0; i < 7; i++) (addDays(first, i), byDay[addDays(first, i)] ?? 0)];
      expenses = await _count('''SELECT COALESCE(SUM(l.debit_minor - l.credit_minor),0) FROM journal_lines l
          JOIN ledger_accounts a ON a.id = l.account_id JOIN journal_entries e ON e.id = l.entry_id
          WHERE a.kind = 'expense' AND a.subtype != 'cogs' AND e.date = ?''', [today]);
      outstanding = await _count('''SELECT COALESCE(SUM(l.debit_minor - l.credit_minor),0) FROM journal_lines l
          JOIN ledger_accounts a ON a.id = l.account_id WHERE a.code = '1100' ''');
      cash = await accounts.totalMoney();
      final monthStart = '${today.substring(0, 8)}01';
      profit = await _count('''SELECT COALESCE(SUM(l.credit_minor - l.debit_minor),0) FROM journal_lines l
          JOIN ledger_accounts a ON a.id = l.account_id JOIN journal_entries e ON e.id = l.entry_id
          WHERE a.kind IN ('income','expense') AND e.date BETWEEN ? AND ?''', [monthStart, today]);
    }
    final low = await inventory.lowStockCount();
    final warranty = await _count(
        "SELECT COUNT(*) FROM warranties WHERE status = 'active' AND end_date BETWEEN ? AND ?", [today, addDays(today, 15)]);
    final maint = await _count(
        'SELECT COUNT(*) FROM equipment WHERE next_service_date IS NOT NULL AND next_service_date <= ?', [addDays(today, 7)]);
    return DashboardData(todaysJobs: todaysJobs, pendingJobs: pending, completedToday: completedToday, overdueJobs: overdue,
        upcomingBookings: upcoming, receivedToday: received, expensesToday: expenses, outstanding: outstanding,
        availableCash: cash, monthProfit: profit, lowStock: low, warrantyReminders: warranty, maintenanceDue: maint,
        nextBookings: next, week: week);
  }

  static String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
