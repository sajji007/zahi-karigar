import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/payment_service.dart';
import '../../services/staff_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';

const attendanceLabels = {'present': 'Present', 'absent': 'Absent', 'leave': 'Leave', 'half_day': 'Half day'};
const commissionLabels = {'none': 'No commission', 'fixed': 'Fixed amount per completed job', 'percent': '% of labour on completed jobs'};
const staffStatusLabels = {'active': 'Active', 'inactive': 'Inactive', 'archived': 'Archived'};

String monthStart(String month) => '$month-01';
String monthEnd(String month) {
  final p = month.split('-').map(int.parse).toList();
  final last = DateTime(p[0], p[1] + 1, 0).day;
  return '$month-${last.toString().padLeft(2, '0')}';
}

class StaffScreen extends StatefulWidget {
  const StaffScreen({super.key});
  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  int token = 0;
  late String month = svc(context).ctx.clock.today().substring(0, 7);

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: ZkAppBar(title: Text(tr('Staff')), bottom: TabBar(tabs: [Tab(text: tr('Staff')), Tab(text: tr('Performance'))])),
        floatingActionButton: app.can(Perm.staffManage) && !app.readOnly
            ? FloatingActionButton.extended(
                onPressed: () async {
                  await staffForm(context);
                  if (mounted) setState(() => token++);
                },
                icon: const Icon(Icons.person_add),
                label: Text(tr('Add staff')))
            : null,
        body: TabBarView(children: [
          AsyncView<List<Map<String, Object?>>>(
            reloadToken: token,
            load: () => s.staff.list(),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No staff yet. Add your technicians and helpers.'), icon: Icons.badge_outlined)
                : ListView(padding: kListPad, children: [
                    for (final r in rows)
                      RowCard(
                        leading: Initials(r['name'] as String, size: 46),
                        title: Text(r['name'] as String),
                        subtitle: Text('${r['code']} · ${r['specialization'] ?? ''} · ${label(staffStatusLabels, r['status'])}'),
                        trailing: (r['advance_minor'] as int) > 0 && app.can(Perm.payrollManage)
                            ? Text('${tr('Advance')} ${money(r['advance_minor'] as int)}')
                            : null,
                        onTap: () async {
                          await openPage(context, StaffDetail(id: r['id'] as String));
                          if (mounted) setState(() => token++);
                        },
                      ),
                  ]),
          ),
          Column(children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Text(tr('Month')),
                const Gap(),
                OutlinedButton(
                  onPressed: () async {
                    final d = await pickDateKey(context, initial: monthStart(month));
                    if (d != null) setState(() => month = d.substring(0, 7));
                  },
                  child: Text(month),
                ),
              ]),
            ),
            Expanded(
              child: AsyncView<List<Map<String, Object?>>>(
                reloadToken: '$month|$token',
                load: () => s.staff.performance(monthStart(month), monthEnd(month)),
                builder: (c, rows) => ListView(padding: kListPad, children: [
                  for (final r in rows)
                    RowCard(
                      title: Text(r['name'] as String),
                      subtitle: Text('${tr('Assigned')} ${r['assigned']} · ${tr('Completed')} ${r['completed']} · '
                          '${tr('Repeat repairs')} ${r['repeat_repairs']}'
                          '${r['avg_days'] == null ? '' : ' · ${tr('Avg days')} ${(r['avg_days'] as num).toStringAsFixed(1)}'}'),
                      trailing: app.can(Perm.payrollManage)
                          ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text('${tr('Labour')} ${money(r['labour_minor'] as int)}'),
                              Text('${tr('Commission')} ${money(r['commission_minor'] as int)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ])
                          : null,
                    ),
                ]),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

Future<void> staffForm(BuildContext context, {Map<String, Object?>? existing}) async {
  final s = svc(context);
  String? v(String k) => existing?[k] as String?;
  final name = TextEditingController(text: v('name')), phone = TextEditingController(text: v('phone')),
      spec = TextEditingController(text: v('specialization')), joining = TextEditingController(text: v('joining_date')),
      salary = TextEditingController(text: existing == null ? '' : Money.toInput(existing['monthly_salary_minor'] as int)),
      notes = TextEditingController(text: v('notes'));
  var ctype = v('commission_type') ?? CommissionType.none;
  final cval = TextEditingController(
      text: existing == null
          ? ''
          : ctype == CommissionType.percentLabour
              ? '${(existing['commission_value'] as int) / 100}'
              : Money.toInput(existing['commission_value'] as int));
  await openPage<bool>(
    context,
    FormPage(
      title: existing == null ? tr('Add staff') : tr('Edit staff'),
      onSave: () async {
        final value = ctype == CommissionType.none
            ? 0
            : ctype == CommissionType.percentLabour
                ? ((double.tryParse(cval.text) ?? 0) * 100).round()
                : moneyOf(cval);
        return await guard(context, () => s.staff.save(
                id: existing?['id'] as String?, name: name.text, phone: phone.text, specialization: spec.text,
                joiningDate: joining.text.trim().isEmpty ? null : joining.text.trim(), monthlySalaryMinor: moneyOf(salary),
                commissionType: ctype, commissionValue: value, notes: notes.text)) != null;
      },
      fields: (c) => [
        textField(name, tr('Name'), required: true),
        textField(phone, tr('Mobile number'), keyboard: TextInputType.phone),
        textField(spec, tr('Skill (e.g. AC technician, electrician)')),
        textField(joining, tr('Joining date (YYYY-MM-DD)')),
        MoneyField(controller: salary, label: tr('Monthly salary')),
        StatefulBuilder(builder: (c, setS) => Column(children: [
              dropdown<String>(label: tr('Commission'), value: ctype,
                  items: {for (final k in CommissionType.all) k: label(commissionLabels, k)}, onChanged: (x) => setS(() => ctype = x!)),
              if (ctype != CommissionType.none)
                textField(cval, ctype == CommissionType.percentLabour ? tr('Commission %') : tr('Amount per job'),
                    keyboard: const TextInputType.numberWithOptions(decimal: true)),
            ])),
        textField(notes, tr('Notes'), maxLines: 2),
      ],
    ),
  );
}

class StaffDetail extends StatefulWidget {
  final String id;
  const StaffDetail({super.key, required this.id});
  @override
  State<StaffDetail> createState() => _StaffDetailState();
}

class _StaffDetailState extends State<StaffDetail> {
  int token = 0;
  late String month = svc(context).ctx.clock.today().substring(0, 7);
  void refresh() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    final payroll = app.can(Perm.payrollManage) && !app.readOnly;
    return AsyncView<(Map<String, Object?>?, int)>(
      reloadToken: token,
      load: () async => (await s.staff.get(widget.id), app.can(Perm.payrollManage) ? await s.ledger.staffAdvance(widget.id) : 0),
      builder: (c, d) {
        final (st, advance) = d;
        if (st == null) return Scaffold(appBar: ZkAppBar(), body: EmptyState(tr('Not found')));
        return Scaffold(
          appBar: ZkAppBar(title: Text(st['name'] as String), actions: [
            if (app.can(Perm.staffManage) && !app.readOnly) ...[
              IconButton(icon: const Icon(Icons.edit), tooltip: tr('Edit'), onPressed: () async {
                await staffForm(context, existing: st);
                refresh();
              }),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  await guard(context, () => s.staff.setStatus(widget.id, v), success: tr('Saved'));
                  refresh();
                },
                itemBuilder: (_) => [
                  for (final k in staffStatusLabels.keys)
                    if (k != st['status']) PopupMenuItem(value: k, child: Text('${tr('Mark as')} ${label(staffStatusLabels, k)}')),
                ],
              ),
            ],
          ]),
          body: PageList(children: [
            SectionCard(children: [
              KV(tr('Staff ID'), st['code'] as String),
              KV(tr('Mobile'), st['phone'] as String?),
              KV(tr('Skill'), st['specialization'] as String?),
              kvIf(tr('Joining date'), niceDate(st['joining_date'])),
              KV(tr('Status'), label(staffStatusLabels, st['status'])),
              if (app.can(Perm.payrollManage)) ...[
                KV(tr('Monthly salary'), money(st['monthly_salary_minor'] as int)),
                KV(tr('Commission'), label(commissionLabels, st['commission_type'])),
                KV(tr('Advance not yet deducted'), money(advance), bold: true),
              ],
            ]),
            Row(children: [
              Text(tr('Month')),
              const Gap(),
              OutlinedButton(
                onPressed: () async {
                  final x = await pickDateKey(context, initial: monthStart(month));
                  if (x != null) setState(() => month = x.substring(0, 7));
                },
                child: Text(month),
              ),
            ]),
            _attendance(),
            if (payroll)
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(icon: const Icon(Icons.payments), label: Text(tr('Pay salary')), onPressed: () async {
                  await _paySalary(st, advance);
                  refresh();
                }),
                OutlinedButton.icon(icon: const Icon(Icons.request_page), label: Text(tr('Give advance')), onPressed: () async {
                  await _advance();
                  refresh();
                }),
              ]),
            if (app.can(Perm.payrollManage)) _salaryHistory(),
          ]),
        );
      },
    );
  }

  Widget _attendance() {
    final s = svc(context);
    final app = appOf(context);
    return AsyncView<(List<Map<String, Object?>>, Map<String, int>)>(
      reloadToken: '$month|$token',
      load: () async => (await s.staff.attendance(widget.id, month), await s.staff.attendanceSummary(widget.id, month)),
      builder: (c, d) {
        final (rows, sum) = d;
        final today = s.ctx.clock.today();
        final canMark = app.can(Perm.attendanceMark) && !app.readOnly;
        return SectionCard(
          title: tr('Attendance'),
          trailing: canMark && today.startsWith(month)
              ? PopupMenuButton<String>(
                  icon: const Icon(Icons.how_to_reg),
                  tooltip: tr('Mark today'),
                  onSelected: (v) async {
                    await guard(context, () => s.staff.markAttendance(widget.id, today, v), success: tr('Saved'));
                    refresh();
                  },
                  itemBuilder: (_) => [for (final e in attendanceLabels.entries) PopupMenuItem(value: e.key, child: Text(tr(e.value)))],
                )
              : null,
          children: [
            Text([for (final e in attendanceLabels.entries) '${tr(e.value)}: ${sum[e.key] ?? 0}'].join(' · ')),
            const Gap(8),
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final r in rows)
                Tooltip(
                  message: '${r['date']} ${label(attendanceLabels, r['status'])}',
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: r['status'] == 'present' ? Colors.green : r['status'] == 'absent' ? Colors.red : Colors.orange,
                    child: Text((r['date'] as String).substring(8), style: const TextStyle(color: Colors.white, fontSize: 11)),
                  ),
                ),
            ]),
            if (canMark)
              TextButton(
                onPressed: () async {
                  final day = await pickDateKey(context, initial: monthStart(month));
                  if (day == null || !mounted) return;
                  final st = await showDialog<String>(
                      context: context,
                      builder: (c) => SimpleDialog(title: Text(day), children: [
                            for (final e in attendanceLabels.entries)
                              SimpleDialogOption(onPressed: () => Navigator.pop(c, e.key), child: Text(tr(e.value))),
                          ]));
                  if (st == null || !mounted) return;
                  await guard(context, () => s.staff.markAttendance(widget.id, day, st));
                  refresh();
                },
                child: Text(tr('Mark another day')),
              ),
          ],
        );
      },
    );
  }

  Widget _salaryHistory() {
    final s = svc(context);
    return AsyncView<List<Map<String, Object?>>>(
      reloadToken: token,
      load: () => s.staff.salaryHistory(widget.id),
      builder: (c, rows) => SectionCard(title: tr('Salary & advances'), children: [
        if (rows.isEmpty) Text(tr('Nothing paid yet')),
        for (final r in rows)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${r['kind'] == 'advance' ? tr('Advance') : '${tr('Salary')} ${r['period']}'}${r['voided'] == 1 ? ' (${tr('void')})' : ''}'),
            subtitle: Text(r['kind'] == 'advance'
                ? r['date'] as String
                : '${r['date']} · ${tr('Salary')} ${money(r['gross_minor'] as int)} + ${tr('Commission')} ${money(r['commission_minor'] as int)} - ${tr('Advance')} ${money(r['advance_deducted_minor'] as int)}'),
            trailing: Text(money(r['net_minor'] as int)),
            onLongPress: r['voided'] == 1 || appOf(context).readOnly
                ? null
                : () async {
                    final reason = await askText(context, tr('Cancel this payment? Write the reason.'));
                    if (reason != null && context.mounted) {
                      await guard(context, () => s.staff.voidSalaryPayment(r['id'] as String, reason), success: tr('Cancelled'));
                      refresh();
                    }
                  },
          ),
      ]),
    );
  }

  Future<void> _advance() async {
    final s = svc(context);
    final amount = TextEditingController();
    final note = TextEditingController();
    var method = PayMethod.cash;
    await openPage<bool>(
      context,
      FormPage(
        title: tr('Give advance'),
        onSave: () async => await guard(context, () => s.staff.giveAdvance(widget.id, Money.parse(amount.text), method: method, note: note.text), success: tr('Saved')) != null,
        fields: (c) => [
          MoneyField(controller: amount, label: tr('Amount'), required: true, allowZero: false),
          dropdown<String>(label: tr('Paid by'), value: method,
              items: {for (final m in PayMethod.all.where((m) => m != PayMethod.credit)) m: label(payMethodLabels, m)}, onChanged: (v) => method = v!),
          textField(note, tr('Note')),
        ],
      ),
    );
  }

  Future<void> _paySalary(Map<String, Object?> st, int advance) async {
    final s = svc(context);
    final commission = await s.staff.commissionFor(widget.id, monthStart(month), monthEnd(month));
    final already = await s.staff.salaryPaidFor(widget.id, month);
    if (!mounted) return;
    if (already && !await confirm(context, tr('Salary for this month is already paid. Pay again?'))) return;
    if (!mounted) return;
    final gross = TextEditingController(text: Money.toInput(st['monthly_salary_minor'] as int));
    final comm = TextEditingController(text: Money.toInput(commission));
    final deduct = TextEditingController(text: Money.toInput(advance > 0 ? (advance < (st['monthly_salary_minor'] as int) ? advance : st['monthly_salary_minor'] as int) : 0));
    final note = TextEditingController();
    var method = PayMethod.cash;
    await openPage<bool>(
      context,
      FormPage(
        title: '${tr('Pay salary')} · $month',
        onSave: () async => await guard(context, () => s.staff.paySalary(widget.id,
                period: month, grossMinor: moneyOf(gross), commissionMinor: moneyOf(comm), advanceDeductMinor: moneyOf(deduct),
                method: method, note: note.text, allowSecond: already), success: tr('Salary paid')) != null,
        fields: (c) => [
          MoneyField(controller: gross, label: tr('Salary')),
          MoneyField(controller: comm, label: tr('Commission (worked out from completed jobs)')),
          MoneyField(controller: deduct, label: '${tr('Deduct from advance')} (${tr('advance')} ${money(advance)})'),
          dropdown<String>(label: tr('Paid by'), value: method,
              items: {for (final m in PayMethod.all.where((m) => m != PayMethod.credit)) m: label(payMethodLabels, m)}, onChanged: (v) => method = v!),
          textField(note, tr('Note')),
        ],
      ),
    );
  }
}
