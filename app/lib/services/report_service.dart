import '../core/money.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'ledger_service.dart';

enum ColType { text, money, qty, number }

class ReportCol {
  final String title;
  final ColType type;
  const ReportCol(this.title, [this.type = ColType.text]);
}

/// A generic table that the UI shows and that exports to PDF and CSV.
class Report {
  final String key;
  final String title;
  final String from, to;
  final List<ReportCol> columns;
  final List<List<Object?>> rows;
  final List<Object?>? totals;
  final List<MapEntry<String, int>> summary; // label -> money (paisa)
  final List<String> notes;
  Report({required this.key, required this.title, required this.from, required this.to, required this.columns,
      required this.rows, this.totals, this.summary = const [], this.notes = const []});

  static String cell(Object? v, ColType t) {
    if (v == null) return '';
    switch (t) {
      case ColType.money:
        return Money.format(v as int, symbol: false);
      case ColType.qty:
        return Qty.format(v as int);
      case ColType.number:
        return v is double ? v.toStringAsFixed(1) : '$v';
      case ColType.text:
        return '$v';
    }
  }

  String toCsv() {
    String esc(String s) => s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
    final b = StringBuffer()
      ..writeln(esc(title))
      ..writeln(esc('$from to $to'));
    for (final s in summary) {
      b.writeln('${esc(s.key)},${Money.toInput(s.value)}');
    }
    for (final n in notes) {
      b.writeln(esc(n));
    }
    b.writeln(columns.map((c) => esc(c.title)).join(','));
    for (final r in rows) {
      b.writeln([
        for (var i = 0; i < columns.length; i++)
          esc(columns[i].type == ColType.money && r[i] != null ? Money.toInput(r[i] as int) : cell(r[i], columns[i].type))
      ].join(','));
    }
    if (totals != null && totals!.isNotEmpty) {
      b.writeln([
        for (var i = 0; i < columns.length; i++)
          esc(columns[i].type == ColType.money && totals![i] != null ? Money.toInput(totals![i] as int) : cell(totals![i], columns[i].type))
      ].join(','));
    }
    return b.toString();
  }
}

class ReportService extends Service {
  final LedgerService ledger;
  ReportService(super.ctx, this.ledger);

  static const keys = [
    'sales_daily', 'sales_monthly', 'sales_annual', 'income_expense', 'profit_loss', 'cash_flow',
    'customer_outstanding', 'supplier_outstanding', 'technician_performance', 'job_completion', 'pending_jobs',
    'category_revenue', 'service_profitability', 'inventory', 'low_stock', 'purchases', 'warranty_claims',
    'salary_commission', 'audit',
  ];

  static const financial = {
    'sales_daily', 'sales_monthly', 'sales_annual', 'income_expense', 'profit_loss', 'cash_flow',
    'customer_outstanding', 'supplier_outstanding', 'category_revenue', 'service_profitability', 'inventory',
    'purchases', 'salary_commission',
  };

  Future<Report> build(String key, String from, String to) async {
    require(Perm.reportsView);
    if (financial.contains(key)) require(Perm.reportsFinancial);
    if (key == 'audit') require(Perm.auditView);
    switch (key) {
      case 'sales_daily':
        return _sales(key, 'Daily Sales', from, to, 10);
      case 'sales_monthly':
        return _sales(key, 'Monthly Sales', from, to, 7);
      case 'sales_annual':
        return _sales(key, 'Annual Sales', from, to, 4);
      case 'income_expense':
        return _incomeExpense(from, to);
      case 'profit_loss':
        return profitLoss(from, to);
      case 'cash_flow':
        return cashFlow(from, to);
      case 'customer_outstanding':
        return _outstanding(true, to);
      case 'supplier_outstanding':
        return _outstanding(false, to);
      case 'technician_performance':
        return _technicians(from, to);
      case 'job_completion':
        return _jobCompletion(from, to);
      case 'pending_jobs':
        return _pendingJobs(from, to);
      case 'category_revenue':
        return _categoryRevenue(from, to);
      case 'service_profitability':
        return _serviceProfit(from, to);
      case 'inventory':
        return _inventory(from, to, false);
      case 'low_stock':
        return _inventory(from, to, true);
      case 'purchases':
        return _purchases(from, to);
      case 'warranty_claims':
        return _warrantyClaims(from, to);
      case 'salary_commission':
        return _salary(from, to);
      case 'audit':
        return _audit(from, to);
    }
    throw ArgumentError('Unknown report $key');
  }

  Future<Report> _sales(String key, String title, String from, String to, int len) async {
    final rows = await db.rawQuery('''
      SELECT substr(date,1,$len) AS period,
        SUM(CASE WHEN doc_type = 'invoice' THEN 1 ELSE 0 END) AS invoices,
        SUM(CASE WHEN doc_type = 'invoice' THEN subtotal_minor - discount_minor ELSE 0 END) AS gross,
        SUM(CASE WHEN doc_type = 'credit_note' THEN subtotal_minor - discount_minor ELSE 0 END) AS returns,
        SUM(CASE WHEN doc_type = 'invoice' THEN tax_minor ELSE -tax_minor END) AS tax,
        SUM(CASE WHEN doc_type = 'invoice' THEN total_minor ELSE -total_minor END) AS total
      FROM invoices WHERE status <> 'void' AND date BETWEEN ? AND ? GROUP BY period ORDER BY period''', [from, to]);
    final received = await db.rawQuery('''SELECT substr(date,1,$len) AS period, SUM(CASE WHEN direction='in' THEN amount_minor ELSE -amount_minor END) AS r
      FROM payments WHERE party_type = 'customer' AND voided = 0 AND date BETWEEN ? AND ? GROUP BY period''', [from, to]);
    final rec = {for (final r in received) r['period']: (r['r'] as num).toInt()};
    final out = [
      for (final r in rows)
        [r['period'], r['invoices'], r['gross'], r['returns'], (r['gross'] as int) - (r['returns'] as int), r['tax'], r['total'], rec[r['period']] ?? 0]
    ];
    return Report(key: key, title: title, from: from, to: to, columns: const [
      ReportCol('Period'), ReportCol('Invoices', ColType.number), ReportCol('Sales', ColType.money), ReportCol('Returns', ColType.money),
      ReportCol('Net sales', ColType.money), ReportCol('Tax', ColType.money), ReportCol('Billed', ColType.money), ReportCol('Cash received', ColType.money),
    ], rows: out, totals: _sumCols(out, {1, 2, 3, 4, 5, 6, 7}, 'Total'));
  }

  List<Object?> _sumCols(List<List<Object?>> rows, Set<int> cols, String label) {
    if (rows.isEmpty) return [];
    final width = rows.first.length;
    return [
      for (var i = 0; i < width; i++)
        i == 0 ? label : cols.contains(i) ? rows.fold<int>(0, (s, r) => s + ((r[i] as num?)?.toInt() ?? 0)) : null
    ];
  }

  /// Sums (credit - debit) or (debit - credit) per ledger account over a period.
  Future<List<Map<String, Object?>>> _accountTotals(String from, String to, String kind) => db.rawQuery('''
      SELECT a.code, a.name, a.subtype, COALESCE(SUM(l.debit_minor),0) AS dr, COALESCE(SUM(l.credit_minor),0) AS cr
      FROM ledger_accounts a JOIN journal_lines l ON l.account_id = a.id JOIN journal_entries e ON e.id = l.entry_id
      WHERE a.kind = ? AND e.date BETWEEN ? AND ? GROUP BY a.id ORDER BY a.code''', [kind, from, to]);

  /// Profit = earned revenue (net of discounts and returns) − cost of parts
  /// used − expenses. Owner investment, drawings and transfers are excluded
  /// by construction (they are not income/expense accounts).
  Future<Report> profitLoss(String from, String to) async {
    final inc = await _accountTotals(from, to, 'income');
    final exp = await _accountTotals(from, to, 'expense');
    final rows = <List<Object?>>[];
    var revenue = 0;
    for (final a in inc) {
      final v = (a['cr'] as int) - (a['dr'] as int);
      revenue += v;
      rows.add(['Income', a['name'], v]);
    }
    var cogs = 0, expenses = 0;
    for (final a in exp) {
      final v = (a['dr'] as int) - (a['cr'] as int);
      if (a['subtype'] == 'cogs') {
        cogs += v;
      } else {
        expenses += v;
      }
      rows.add([a['subtype'] == 'cogs' ? 'Cost of parts' : 'Expense', a['name'], -v]);
    }
    final gross = revenue - cogs;
    final net = gross - expenses;
    return Report(key: 'profit_loss', title: 'Profit & Loss', from: from, to: to,
        columns: const [ReportCol('Type'), ReportCol('Account'), ReportCol('Amount', ColType.money)], rows: rows,
        summary: [MapEntry('Net revenue', revenue), MapEntry('Cost of parts used', cogs), MapEntry('Gross profit', gross),
          MapEntry('Expenses', expenses), MapEntry('Net profit', net)]);
  }

  Future<int> netProfit(String from, String to) async => (await profitLoss(from, to)).summary.last.value;

  static const _flowNames = {
    'payment_in': 'Received from customers', 'refund': 'Refunds to customers', 'payment_out': 'Paid to suppliers',
    'expense': 'Expenses', 'other_income': 'Other income', 'owner_investment': 'Owner investment', 'owner_drawing': 'Owner drawings',
    'salary': 'Salaries', 'staff_advance': 'Staff advances', 'transfer': 'Transfers between accounts', 'opening_balance': 'Opening balances',
    'cash_difference': 'Cash short/over',
  };

  Future<Report> cashFlow(String from, String to) async {
    final rows = await db.rawQuery('''
      SELECT e.source_type, COALESCE(SUM(l.debit_minor),0) AS inflow, COALESCE(SUM(l.credit_minor),0) AS outflow
      FROM journal_lines l JOIN ledger_accounts a ON a.id = l.account_id JOIN journal_entries e ON e.id = l.entry_id
      WHERE a.subtype IN ('cash','bank','wallet') AND e.date BETWEEN ? AND ? GROUP BY e.source_type ORDER BY e.source_type''', [from, to]);
    final opening = await _moneyBalance(_prev(from));
    final out = [
      for (final r in rows)
        [_flowNames[(r['source_type'] as String).replaceAll('_reversal', '')] ?? r['source_type'],
          r['inflow'], r['outflow'], (r['inflow'] as int) - (r['outflow'] as int)]
    ];
    final net = out.fold<int>(0, (s, r) => s + (r[3] as int));
    return Report(key: 'cash_flow', title: 'Cash Flow', from: from, to: to, columns: const [
      ReportCol('Source'), ReportCol('Money in', ColType.money), ReportCol('Money out', ColType.money), ReportCol('Net', ColType.money),
    ], rows: out, totals: _sumCols(out, {1, 2, 3}, 'Total'),
        summary: [MapEntry('Opening money', opening), MapEntry('Net change', net), MapEntry('Closing money', opening + net)]);
  }

  Future<int> _moneyBalance(String upTo) async {
    final r = await db.rawQuery(
        "SELECT COALESCE(SUM(l.debit_minor - l.credit_minor),0) b FROM journal_lines l JOIN ledger_accounts a ON a.id = l.account_id "
        "JOIN journal_entries e ON e.id = l.entry_id WHERE a.subtype IN ('cash','bank','wallet') AND e.date <= ?", [upTo]);
    return (r.first['b'] as num).toInt();
  }

  String _prev(String d) {
    final p = d.split('-').map(int.parse).toList();
    final x = DateTime(p[0], p[1], p[2]).subtract(const Duration(days: 1));
    return '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
  }

  Future<Report> _incomeExpense(String from, String to) async {
    final inc = await _accountTotals(from, to, 'income');
    final exp = await _accountTotals(from, to, 'expense');
    final rows = [
      for (final a in inc) ['Income', a['name'], (a['cr'] as int) - (a['dr'] as int), 0],
      for (final a in exp) ['Expense', a['name'], 0, (a['dr'] as int) - (a['cr'] as int)],
    ];
    final ti = rows.fold<int>(0, (s, r) => s + (r[2] as int));
    final te = rows.fold<int>(0, (s, r) => s + (r[3] as int));
    return Report(key: 'income_expense', title: 'Income & Expenses', from: from, to: to,
        columns: const [ReportCol('Type'), ReportCol('Account'), ReportCol('Income', ColType.money), ReportCol('Expense', ColType.money)],
        rows: rows, totals: ['Total', null, ti, te], summary: [MapEntry('Income − Expense', ti - te)]);
  }

  Future<Report> _outstanding(bool customers, String asOf) async {
    final acc = await ledger.accountId(db, customers ? '1100' : '2000');
    final rows = await db.rawQuery('''
      SELECT p.code, p.name, p.phone, SUM(l.debit_minor - l.credit_minor) AS bal
      FROM journal_lines l JOIN journal_entries e ON e.id = l.entry_id
      JOIN ${customers ? 'customers' : 'suppliers'} p ON p.id = l.party_id
      WHERE l.account_id = ? AND l.party_type = ? AND e.date <= ? GROUP BY p.id HAVING bal ${customers ? '> 0' : '< 0'} ORDER BY ABS(bal) DESC''',
        [acc, customers ? 'customer' : 'supplier', asOf]);
    final out = [for (final r in rows) [r['code'], r['name'], r['phone'], customers ? r['bal'] : -(r['bal'] as int)]];
    return Report(key: customers ? 'customer_outstanding' : 'supplier_outstanding',
        title: customers ? 'Customer Outstanding Balances' : 'Supplier Outstanding Balances', from: asOf, to: asOf,
        columns: const [ReportCol('Code'), ReportCol('Name'), ReportCol('Phone'), ReportCol('Balance', ColType.money)],
        rows: out, totals: _sumCols(out, {3}, 'Total'));
  }

  Future<Report> _technicians(String from, String to) async {
    final staffAcc = await db.rawQuery('''
      SELECT s.code, s.name,
        (SELECT COUNT(*) FROM jobs j WHERE j.technician_id = s.id AND j.booking_date BETWEEN ? AND ?) AS assigned,
        (SELECT COUNT(*) FROM jobs j WHERE j.technician_id = s.id AND j.status IN ('completed','delivered') AND j.completed_date BETWEEN ? AND ?) AS done,
        (SELECT COALESCE(SUM(j.labour_minor),0) FROM jobs j WHERE j.technician_id = s.id AND j.status IN ('completed','delivered') AND j.completed_date BETWEEN ? AND ?) AS labour,
        (SELECT AVG(julianday(j.completed_date) - julianday(j.booking_date)) FROM jobs j WHERE j.technician_id = s.id AND j.status IN ('completed','delivered') AND j.completed_date BETWEEN ? AND ?) AS days
      FROM staff s ORDER BY done DESC''', [from, to, from, to, from, to, from, to]);
    final rows = [for (final r in staffAcc) [r['code'], r['name'], r['assigned'], r['done'], r['labour'], (r['days'] as num?)?.toDouble()]];
    return Report(key: 'technician_performance', title: 'Technician Performance', from: from, to: to, columns: const [
      ReportCol('Code'), ReportCol('Name'), ReportCol('Assigned', ColType.number), ReportCol('Completed', ColType.number),
      ReportCol('Labour earned', ColType.money), ReportCol('Avg days', ColType.number),
    ], rows: rows);
  }

  Future<Report> _jobCompletion(String from, String to) async {
    final rows = await db.rawQuery(
        'SELECT status, COUNT(*) c FROM jobs WHERE booking_date BETWEEN ? AND ? GROUP BY status ORDER BY c DESC', [from, to]);
    final total = rows.fold<int>(0, (s, r) => s + (r['c'] as int));
    final avg = await db.rawQuery(
        "SELECT AVG(julianday(completed_date) - julianday(booking_date)) d FROM jobs WHERE completed_date BETWEEN ? AND ?", [from, to]);
    return Report(key: 'job_completion', title: 'Job Completion', from: from, to: to,
        columns: const [ReportCol('Status'), ReportCol('Jobs', ColType.number), ReportCol('Share %', ColType.number)],
        rows: [for (final r in rows) [r['status'], r['c'], total == 0 ? 0.0 : (r['c'] as int) * 100 / total]],
        totals: ['Total', total, 100.0],
        notes: ['Average days to complete: ${((avg.first['d'] as num?) ?? 0).toStringAsFixed(1)}']);
  }

  Future<Report> _pendingJobs(String from, String to) async {
    final rows = await db.rawQuery('''
      SELECT j.job_no, j.booking_date, j.expected_date, c.name, j.status, s.name AS tech, j.estimated_minor
      FROM jobs j JOIN customers c ON c.id = j.customer_id LEFT JOIN staff s ON s.id = j.technician_id
      WHERE j.status NOT IN ('completed','delivered','cancelled') ORDER BY j.expected_date IS NULL, j.expected_date, j.booking_date''');
    return Report(key: 'pending_jobs', title: 'Pending Jobs', from: from, to: to, columns: const [
      ReportCol('Job'), ReportCol('Booked'), ReportCol('Due'), ReportCol('Customer'), ReportCol('Status'), ReportCol('Technician'),
      ReportCol('Estimate', ColType.money),
    ], rows: [for (final r in rows) [r['job_no'], r['booking_date'], r['expected_date'], r['name'], r['status'], r['tech'], r['estimated_minor']]]);
  }

  Future<Report> _categoryRevenue(String from, String to) async {
    final rows = await db.rawQuery('''
      SELECT COALESCE(sc.name_en, 'Counter sales / no category') AS cat, COUNT(DISTINCT i.id) AS n,
        SUM(CASE WHEN i.doc_type = 'invoice' THEN i.subtotal_minor - i.discount_minor ELSE -(i.subtotal_minor - i.discount_minor) END) AS rev
      FROM invoices i LEFT JOIN jobs j ON j.id = i.job_id LEFT JOIN service_categories sc ON sc.id = j.category_id
      WHERE i.status <> 'void' AND i.date BETWEEN ? AND ? GROUP BY cat ORDER BY rev DESC''', [from, to]);
    final out = [for (final r in rows) [r['cat'], r['n'], r['rev']]];
    return Report(key: 'category_revenue', title: 'Category-wise Revenue', from: from, to: to,
        columns: const [ReportCol('Category'), ReportCol('Documents', ColType.number), ReportCol('Revenue', ColType.money)],
        rows: out, totals: _sumCols(out, {1, 2}, 'Total'));
  }

  Future<Report> _serviceProfit(String from, String to) async {
    final rows = await db.rawQuery('''
      SELECT COALESCE(sc.name_en, 'Counter sales / no category') AS cat,
        SUM(CASE WHEN i.doc_type = 'invoice' THEN 1 ELSE -1 END * ii.total_minor) AS sales,
        SUM(CASE WHEN i.doc_type = 'invoice' THEN 1 ELSE -1 END * CASE WHEN ii.kind = 'part' THEN (ii.qty_milli * ii.unit_cost_minor + 500) / 1000 ELSE 0 END) AS cost
      FROM invoice_items ii JOIN invoices i ON i.id = ii.invoice_id LEFT JOIN jobs j ON j.id = i.job_id
      LEFT JOIN service_categories sc ON sc.id = j.category_id
      WHERE i.status <> 'void' AND i.date BETWEEN ? AND ? GROUP BY cat ORDER BY sales DESC''', [from, to]);
    final out = [
      for (final r in rows)
        [r['cat'], r['sales'], r['cost'], (r['sales'] as int) - (r['cost'] as int),
          (r['sales'] as int) == 0 ? 0.0 : ((r['sales'] as int) - (r['cost'] as int)) * 100 / (r['sales'] as int)]
    ];
    return Report(key: 'service_profitability', title: 'Service-wise Profitability (before discounts and expenses)', from: from, to: to,
        columns: const [ReportCol('Category'), ReportCol('Sales', ColType.money), ReportCol('Parts cost', ColType.money),
          ReportCol('Gross profit', ColType.money), ReportCol('Margin %', ColType.number)],
        rows: out, totals: _sumCols(out, {1, 2, 3}, 'Total'));
  }

  Future<Report> _inventory(String from, String to, bool lowOnly) async {
    final rows = await db.rawQuery('''SELECT sku, name, unit, qty_milli, min_qty_milli, avg_cost_minor, sale_price_minor,
      (qty_milli * avg_cost_minor + 500) / 1000 AS value FROM items WHERE active = 1
      ${lowOnly ? 'AND min_qty_milli > 0 AND qty_milli <= min_qty_milli' : ''} ORDER BY name''');
    final out = [for (final r in rows) [r['sku'], r['name'], r['unit'], r['qty_milli'], r['min_qty_milli'], r['avg_cost_minor'], r['sale_price_minor'], r['value']]];
    return Report(key: lowOnly ? 'low_stock' : 'inventory', title: lowOnly ? 'Low Stock' : 'Inventory Valuation', from: from, to: to,
        columns: const [ReportCol('SKU'), ReportCol('Item'), ReportCol('Unit'), ReportCol('Stock', ColType.qty), ReportCol('Minimum', ColType.qty),
          ReportCol('Avg cost', ColType.money), ReportCol('Sale price', ColType.money), ReportCol('Value', ColType.money)],
        rows: out, totals: _sumCols(out, {7}, 'Total'));
  }

  Future<Report> _purchases(String from, String to) async {
    final rows = await db.rawQuery('''SELECT p.date, p.purchase_no, s.name, p.kind, p.supplier_invoice_no, p.status,
      CASE WHEN p.kind = 'return' THEN -p.total_minor ELSE p.total_minor END AS total
      FROM purchases p JOIN suppliers s ON s.id = p.supplier_id WHERE p.date BETWEEN ? AND ? AND p.status <> 'cancelled' ORDER BY p.date''', [from, to]);
    final out = [for (final r in rows) [r['date'], r['purchase_no'], r['name'], r['kind'], r['supplier_invoice_no'], r['total']]];
    return Report(key: 'purchases', title: 'Purchases', from: from, to: to, columns: const [
      ReportCol('Date'), ReportCol('No.'), ReportCol('Supplier'), ReportCol('Type'), ReportCol('Supplier bill'), ReportCol('Amount', ColType.money),
    ], rows: out, totals: _sumCols(out, {5}, 'Total'));
  }

  Future<Report> _warrantyClaims(String from, String to) async {
    final rows = await db.rawQuery('''SELECT wc.date, w.certificate_no, c.name, w.description, wc.issue, wc.status, j.job_no
      FROM warranty_claims wc JOIN warranties w ON w.id = wc.warranty_id JOIN customers c ON c.id = w.customer_id
      LEFT JOIN jobs j ON j.id = wc.job_id WHERE wc.date BETWEEN ? AND ? ORDER BY wc.date''', [from, to]);
    return Report(key: 'warranty_claims', title: 'Warranty Claims', from: from, to: to, columns: const [
      ReportCol('Date'), ReportCol('Certificate'), ReportCol('Customer'), ReportCol('Item'), ReportCol('Issue'), ReportCol('Status'), ReportCol('Repeat job'),
    ], rows: [for (final r in rows) r.values.toList()]);
  }

  Future<Report> _salary(String from, String to) async {
    final rows = await db.rawQuery('''SELECT sp.date, s.name, sp.kind, sp.period, sp.gross_minor, sp.commission_minor,
      sp.advance_deducted_minor, sp.net_minor FROM salary_payments sp JOIN staff s ON s.id = sp.staff_id
      WHERE sp.voided = 0 AND sp.date BETWEEN ? AND ? ORDER BY sp.date''', [from, to]);
    final out = [for (final r in rows) r.values.toList()];
    return Report(key: 'salary_commission', title: 'Salary & Commission', from: from, to: to, columns: const [
      ReportCol('Date'), ReportCol('Staff'), ReportCol('Type'), ReportCol('Month'), ReportCol('Salary', ColType.money),
      ReportCol('Commission', ColType.money), ReportCol('Advance deducted', ColType.money), ReportCol('Paid', ColType.money),
    ], rows: out, totals: _sumCols(out, {4, 5, 6, 7}, 'Total'));
  }

  Future<Report> _audit(String from, String to) async {
    final rows = await db.rawQuery(
        "SELECT at, user_name, action, entity, entity_id, details FROM audit_log WHERE substr(at,1,10) BETWEEN ? AND ? ORDER BY id DESC LIMIT 2000",
        [from, to]);
    return Report(key: 'audit', title: 'Audit Activity', from: from, to: to, columns: const [
      ReportCol('Time (UTC)'), ReportCol('User'), ReportCol('Action'), ReportCol('Record'), ReportCol('Id'), ReportCol('Details'),
    ], rows: [for (final r in rows) r.values.toList()]);
  }
}

