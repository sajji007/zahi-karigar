import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/clock.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/report_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';
import '../doc_actions.dart';

const reportNames = {
  'sales_daily': 'Daily sales', 'sales_monthly': 'Monthly sales', 'sales_annual': 'Annual sales', 'income_expense': 'Income and expenses',
  'profit_loss': 'Profit and loss', 'cash_flow': 'Cash flow', 'customer_outstanding': 'Customer outstanding (receivables)',
  'supplier_outstanding': 'Supplier outstanding (payables)', 'technician_performance': 'Technician performance',
  'job_completion': 'Job completion', 'pending_jobs': 'Pending jobs', 'category_revenue': 'Revenue by service category',
  'service_profitability': 'Service profitability', 'inventory': 'Stock and valuation', 'low_stock': 'Low stock',
  'purchases': 'Purchases', 'warranty_claims': 'Warranty claims', 'salary_commission': 'Salary and commission', 'audit': 'Audit log',
};

const reportIcons = {
  'sales_daily': Icons.today, 'sales_monthly': Icons.calendar_month, 'sales_annual': Icons.calendar_today, 'income_expense': Icons.compare_arrows,
  'profit_loss': Icons.trending_up, 'cash_flow': Icons.waterfall_chart, 'customer_outstanding': Icons.person_search,
  'supplier_outstanding': Icons.local_shipping, 'technician_performance': Icons.engineering, 'job_completion': Icons.task_alt,
  'pending_jobs': Icons.pending_actions, 'category_revenue': Icons.category, 'service_profitability': Icons.insights,
  'inventory': Icons.inventory, 'low_stock': Icons.warning_amber, 'purchases': Icons.shopping_cart, 'warranty_claims': Icons.verified,
  'salary_commission': Icons.badge, 'audit': Icons.policy,
};

/// Report groups: title, colour, reports.
const _groups = <(String, Color, List<String>)>[
  ('Sales', ZkColors.orange, ['sales_daily', 'sales_monthly', 'sales_annual', 'category_revenue', 'service_profitability']),
  ('Money', ZkColors.green2, ['profit_loss', 'income_expense', 'cash_flow', 'customer_outstanding', 'supplier_outstanding']),
  ('Work', ZkColors.blue, ['pending_jobs', 'job_completion', 'technician_performance', 'warranty_claims']),
  ('Stock and staff', Color(0xFF7C4DFF), ['inventory', 'low_stock', 'purchases', 'salary_commission', 'audit']),
];

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final keys = ReportService.keys.where((k) {
      if (k == 'audit') return app.can(Perm.auditView);
      if (ReportService.financial.contains(k)) return app.can(Perm.reportsFinancial);
      return true;
    }).toList();
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Reports'))),
      body: LayoutBuilder(
        builder: (c, box) {
          final cols = box.maxWidth >= 900 ? 3 : box.maxWidth >= 600 ? 2 : 1;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 28), children: [
            for (final (name, color, list) in _groups)
              if (list.any(keys.contains)) ...[
                SectionTitle(tr(name)),
                Wrap(spacing: 12, children: [
                  for (final k in list.where(keys.contains))
                    SizedBox(
                      width: (box.maxWidth - 24 - 12 * (cols - 1)) / cols - .01,
                      child: RowCard(
                        dense: true,
                        leading: SoftIcon(reportIcons[k] ?? Icons.bar_chart_rounded, color: color, size: 42),
                        title: Text(label(reportNames, k)),
                        trailing: Icon(Icons.chevron_right_rounded, color: ZkColors.of(context).sub),
                        onTap: () => openPage(context, ReportView(reportKey: k)),
                      ),
                    ),
                ]),
              ],
          ]);
        },
      ),
    );
  }
}

class ReportView extends StatefulWidget {
  final String reportKey;
  const ReportView({super.key, required this.reportKey});
  @override
  State<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends State<ReportView> {
  late String from, to;
  String preset = 'month';

  @override
  void initState() {
    super.initState();
    _apply('month');
  }

  void _apply(String p) {
    final today = parseDateKey(svc(context).ctx.clock.today());
    preset = p;
    switch (p) {
      case 'today':
        from = to = Clock.dateKey(today);
      case 'month':
        from = Clock.dateKey(DateTime(today.year, today.month, 1));
        to = Clock.dateKey(today);
      case 'last_month':
        from = Clock.dateKey(DateTime(today.year, today.month - 1, 1));
        to = Clock.dateKey(DateTime(today.year, today.month, 0));
      case 'year':
        from = Clock.dateKey(DateTime(today.year, 1, 1));
        to = Clock.dateKey(today);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = svc(context);
    return Scaffold(
      appBar: ZkAppBar(title: Text(label(reportNames, widget.reportKey))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final p in {'today': 'Today', 'month': 'This month', 'last_month': 'Last month', 'year': 'This year'}.entries)
              ChoiceChip(label: Text(tr(p.value)), selected: preset == p.key, onSelected: (_) => setState(() => _apply(p.key))),
            ActionChip(
              avatar: const Icon(Icons.date_range, size: 18),
              label: Text(from == to ? niceDate(from) : '${niceDate(from)} – ${niceDate(to)}'),
              onPressed: () async {
                final a = await pickDateKey(context, initial: from);
                if (a == null || !context.mounted) return;
                final b = await pickDateKey(context, initial: to);
                if (b == null || !mounted) return;
                setState(() {
                  preset = 'custom';
                  from = a.compareTo(b) <= 0 ? a : b;
                  to = a.compareTo(b) <= 0 ? b : a;
                });
              },
            ),
          ]),
        ),
        Expanded(
          child: AsyncView<Report>(
            reloadToken: '$from|$to',
            load: () => s.reports.build(widget.reportKey, from, to),
            builder: (c, r) => ListView(padding: const EdgeInsets.all(8), children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.picture_as_pdf),
                  label: Text(tr('Print / PDF')),
                  onPressed: () => showDocActions(context, fileName: '${r.key}_${r.from}_${r.to}', make: (d) async => d.report(r)),
                ),
                if (s.ctx.session!.can(Perm.export))
                  OutlinedButton.icon(
                    icon: const Icon(Icons.table_view),
                    label: Text(tr('Export CSV')),
                    onPressed: () => exportTextFile(context, '${r.key}_${r.from}_${r.to}.csv', r.toCsv()),
                  ),
              ]),
              const Gap(),
              if (r.summary.isNotEmpty)
                SectionCard(children: [for (final e in r.summary) KV(tr(e.key), Money.format(e.value), bold: e == r.summary.last)]),
              for (final n in r.notes) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(tr(n), style: Theme.of(context).textTheme.bodySmall)),
              if (r.rows.isEmpty)
                EmptyState(tr('No data for these dates'))
              else
                Card(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowHeight: 44,
                      columns: [
                        for (final col in r.columns)
                          DataColumn(label: Text(tr(col.title), style: const TextStyle(fontWeight: FontWeight.bold)), numeric: col.type != ColType.text),
                      ],
                      rows: [
                        for (final row in r.rows)
                          DataRow(cells: [for (var i = 0; i < r.columns.length; i++) DataCell(Text(Report.cell(row[i], r.columns[i].type)))]),
                        if (r.totals != null && r.totals!.isNotEmpty)
                          DataRow(cells: [
                            for (var i = 0; i < r.columns.length; i++)
                              DataCell(Text(i == 0 && r.totals![i] == null ? tr('Total') : Report.cell(r.totals![i], r.columns[i].type),
                                  style: const TextStyle(fontWeight: FontWeight.bold))),
                          ]),
                      ],
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
