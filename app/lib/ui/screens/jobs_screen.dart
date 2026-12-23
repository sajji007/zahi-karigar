import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../platform/platform.dart';
import '../../core/errors.dart';
import '../../services/booking_service.dart';
import '../../services/job_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';
import '../doc_actions.dart';
import '../line_editor.dart';
import 'customers_screen.dart';
import 'invoices_screen.dart';

const jobFilters = {
  'open': 'Open', 'today': 'Today', 'overdue': 'Overdue', 'completed': 'Completed', 'delivered': 'Delivered',
  'cancelled': 'Cancelled', 'all': 'All',
};

class JobsScreen extends StatefulWidget {
  final String initialFilter;
  const JobsScreen({super.key, this.initialFilter = 'open'});
  @override
  State<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends State<JobsScreen> {
  late String filter = widget.initialFilter;
  String q = '';
  int token = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final today = app.s.ctx.clock.today();
    // On phones the round + in the bottom bar already makes a new job.
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Jobs'))),
      floatingActionButton: wide && app.can(Perm.jobsCreate) && !app.readOnly
          ? FloatingActionButton.extended(
              onPressed: () async {
                await openNewJob(context);
                if (mounted) setState(() => token++);
              },
              icon: const Icon(Icons.add_task_rounded),
              label: Text(tr('New job')))
          : null,
      body: Column(children: [
        SearchBox(hint: tr('Search job no, customer, phone or serial'), onChanged: (v) => setState(() => q = v)),
        FilterRow<String>(
          options: {for (final f in jobFilters.entries) f.key: tr(f.value)},
          selected: filter,
          onPick: (f) => setState(() => filter = f),
        ),
        Expanded(
          child: AsyncView<List<Map<String, Object?>>>(
            reloadToken: '$filter|$q|$token',
            load: () => app.s.jobs.list(filter: filter, query: q),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No jobs here'), icon: Icons.home_repair_service_rounded)
                : CardList(
                    count: rows.length,
                    builder: (c, i) => JobCard(rows[i], today: today, onTap: () async {
                      await openPage(context, JobDetail(id: rows[i]['id'] as String));
                      if (mounted) setState(() => token++);
                    }),
                  ),
          ),
        ),
      ]),
    );
  }
}

/// New job flow: choose customer, then fill the job form, then open it.
Future<void> openNewJob(BuildContext context, {Map<String, Object?>? customer}) async {
  final cust = customer ?? await pickCustomer(context);
  if (cust == null || !context.mounted) return;
  final id = await openJobForm(context, customerId: cust['id'] as String);
  if (id != null && context.mounted) await openPage(context, JobDetail(id: id));
}

Future<String?> openJobForm(BuildContext context, {required String customerId, Map<String, Object?>? existing}) async {
  final s = svc(context);
  final cats = await s.categories.list(activeOnly: true, all: true);
  final addrs = await s.customers.addresses(customerId);
  final eqs = await s.customers.equipment(customerId);
  final techs = s.ctx.session!.can(Perm.jobsAssign) ? await s.staff.technicians() : <Map<String, Object?>>[];
  final warrantyDefault = int.tryParse(await s.settings.get('default_warranty_days') ?? '') ?? 0;
  if (!context.mounted) return null;
  String? v(String k) => existing?[k] as String?;
  final c = {
    for (final k in ['service_type', 'location_text', 'equipment_name', 'brand', 'model', 'serial_no', 'reported_fault',
      'inspection_notes', 'required_work', 'customer_instructions', 'expected_date', 'scheduled_at'])
      k: TextEditingController(text: v(k)),
  };
  final est = TextEditingController(text: existing == null ? '' : Money.toInput(existing['estimated_minor'] as int));
  final labour = TextEditingController(text: existing == null ? '' : Money.toInput(existing['labour_minor'] as int));
  final transport = TextEditingController(text: existing == null ? '' : Money.toInput(existing['transport_minor'] as int));
  final discount = TextEditingController(text: existing == null ? '' : Money.toInput(existing['discount_minor'] as int));
  final warranty = TextEditingController(text: '${existing?['warranty_days'] ?? warrantyDefault}');
  var jobType = v('job_type') ?? JobType.workshop;
  var priority = v('priority') ?? 'normal';
  String? categoryId = v('category_id');
  String? addressId = v('address_id') ?? (addrs.isEmpty ? null : addrs.first['id'] as String);
  String? equipmentId = v('equipment_id');
  String? techId = v('technician_id');
  String? result;

  final ok = await openPage<bool>(
    context,
    FormPage(
      title: existing == null ? tr('New job') : '${tr('Edit job')} ${existing['job_no']}',
      onSave: () async {
        final input = JobInput(
          customerId: customerId, jobType: jobType, priority: priority, categoryId: categoryId,
          serviceType: c['service_type']!.text, addressId: jobType == JobType.visit ? addressId : null,
          locationText: c['location_text']!.text, equipmentId: equipmentId, equipmentName: c['equipment_name']!.text,
          brand: c['brand']!.text, model: c['model']!.text, serialNo: c['serial_no']!.text,
          reportedFault: c['reported_fault']!.text, inspectionNotes: c['inspection_notes']!.text,
          requiredWork: c['required_work']!.text, customerInstructions: c['customer_instructions']!.text,
          technicianId: techId, scheduledAt: c['scheduled_at']!.text.trim().isEmpty ? null : c['scheduled_at']!.text.trim(),
          expectedDate: c['expected_date']!.text.trim().isEmpty ? null : c['expected_date']!.text.trim(),
          estimatedMinor: moneyOf(est), labourMinor: moneyOf(labour), transportMinor: moneyOf(transport),
          discountMinor: moneyOf(discount), warrantyDays: int.tryParse(warranty.text) ?? 0,
        );
        result = await guard(context, () async {
          if (existing == null) return s.jobs.create(input);
          await s.jobs.update(existing['id'] as String, input);
          return existing['id'] as String;
        });
        return result != null;
      },
      fields: (ctx) => [
        StatefulBuilder(builder: (ctx, setS) {
          final cat = cats.where((k) => k['id'] == categoryId).firstOrNull;
          final problems = (cat == null ? null : jobProblems[serviceKey(cat['name_en'] as String)]) ?? generalProblems;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ContactRow([
              for (final t in JobType.all)
                ChoiceTile(
                    t == JobType.visit ? Icons.home_rounded : t == JobType.workshop ? Icons.storefront_rounded : Icons.support_agent_rounded,
                    label(jobTypeLabels, t), selected: jobType == t, onTap: () => setS(() => jobType = t)),
            ]),
            if (jobType == JobType.visit) ...[
              const Gap(14),
              if (addrs.isNotEmpty) ...[
                dropdown<String>(label: tr('Visit address'), value: addressId,
                    items: {for (final a in addrs) a['id'] as String: a['address'] as String}, onChanged: (x) => setS(() => addressId = x)),
                const Gap(14),
              ],
              textField(c['location_text']!, tr('Location / landmark')),
            ],
            const Gap(14),
            dropdown<String>(label: tr('Service category'), value: categoryId,
                items: {for (final k in cats) k['id'] as String: trName(k, en: 'name_en', ur: 'name_ur')}, onChanged: (x) => setS(() => categoryId = x)),
            if (eqs.isNotEmpty) ...[
              const Gap(14),
              dropdown<String>(label: tr('Customer equipment (optional)'), value: equipmentId,
                  items: {for (final e in eqs) e['id'] as String: [e['name'], e['brand'], e['model']].whereType<String>().join(' · ')},
                  onChanged: (x) {
                    equipmentId = x;
                    final e = eqs.firstWhere((e) => e['id'] == x);
                    c['equipment_name']!.text = (e['name'] ?? '') as String;
                    c['brand']!.text = (e['brand'] ?? '') as String;
                    c['model']!.text = (e['model'] ?? '') as String;
                    c['serial_no']!.text = (e['serial_no'] ?? '') as String;
                  }),
            ],
            const Gap(14),
            textField(c['equipment_name']!, tr('Equipment / item')),
            const Gap(14),
            textField(c['reported_fault']!, tr('Problem reported by customer'), maxLines: 2),
            const Gap(10),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final x in problems)
                ActionChip(
                  avatar: const Icon(Icons.add_rounded, size: 18, color: ZkColors.orange),
                  label: Text(tr(x)),
                  onPressed: () {
                    final f = c['reported_fault']!;
                    if (f.text.contains(tr(x))) return;
                    f.text = f.text.trim().isEmpty ? tr(x) : '${f.text.trim()}${L10n.isUrdu ? '،' : ','} ${tr(x)}';
                  },
                ),
            ]),
          ]);
        }),
        _DateField(controller: c['expected_date']!, label: tr('Expected completion date'), today: s.ctx.clock.today()),
        MoneyField(controller: labour, label: tr('Labour charges')),
        if (techs.isNotEmpty)
          dropdown<String?>(label: tr('Technician'), value: techId,
              items: {null: tr('Not assigned'), for (final t in techs) t['id'] as String: t['name'] as String}, onChanged: (x) => techId = x),
        MoreFields(
          startOpen: existing != null,
          checks: [
            for (final m in [est, transport, discount]) (_) => m.text.trim().isEmpty || (Money.tryParse(m.text) ?? -1) >= 0 ? null : 'bad',
          ],
          children: [
            _DateField(controller: c['scheduled_at']!, label: tr('Visit / appointment time'), withTime: true),
            dropdown<String>(label: tr('Priority'), value: priority,
                items: {'low': tr('Low'), 'normal': tr('Normal'), 'high': tr('High'), 'urgent': tr('Urgent')}, onChanged: (x) => priority = x!),
            textField(c['service_type']!, tr('Service (e.g. gas filling, motor rewinding)')),
            Row(children: [
              Expanded(child: textField(c['brand']!, tr('Brand'))),
              const Gap(),
              Expanded(child: textField(c['model']!, tr('Model'))),
            ]),
            textField(c['serial_no']!, tr('Serial number')),
            textField(c['inspection_notes']!, tr('Inspection notes'), maxLines: 2),
            textField(c['required_work']!, tr('Work required'), maxLines: 2),
            textField(c['customer_instructions']!, tr('Customer instructions'), maxLines: 2),
            MoneyField(controller: est, label: tr('Estimated cost')),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: MoneyField(controller: transport, label: tr('Transport charges'))),
              const Gap(),
              Expanded(child: MoneyField(controller: discount, label: tr('Discount'))),
            ]),
            textField(warranty, tr('Warranty (days)'), keyboard: TextInputType.number),
          ],
        ),
      ],
    ),
  );
  return ok == true ? result : null;
}

/// Shows a date the easy way ("12 Dec 2026"); [controller] keeps the stored form (2026-12-12).
class _DateField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final bool withTime;
  /// When given, Today and Tomorrow show as one-tap choices.
  final String? today;
  const _DateField({required this.controller, required this.label, this.withTime = false, this.today});
  @override
  State<_DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<_DateField> {
  late final shown = TextEditingController(text: niceDate(widget.controller.text));

  void _set(String v) => setState(() {
        widget.controller.text = v;
        shown.text = niceDate(v);
      });

  @override
  void dispose() {
    shown.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final cur = widget.controller.text.length >= 10 ? widget.controller.text.substring(0, 10) : null;
    final d = await pickDateKey(context, initial: cur);
    if (d == null) return;
    if (!widget.withTime) return _set(d);
    if (!mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 10, minute: 0));
    if (t == null) return;
    _set('${d}T${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextFormField(
          controller: shown,
          readOnly: true,
          decoration: InputDecoration(
            labelText: widget.label,
            suffixIcon: shown.text.isEmpty
                ? const Icon(Icons.event_rounded)
                : IconButton(tooltip: tr('Clear'), icon: const Icon(Icons.close_rounded), onPressed: () => _set('')),
          ),
          onTap: _pick,
        ),
        if (widget.today != null) ...[
          const Gap(8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (name, day) in [(tr('Today'), widget.today!), (tr('Tomorrow'), addDays(widget.today!, 1))])
              ChoiceChip(label: Text(name), selected: widget.controller.text == day, onSelected: (_) => _set(day)),
          ]),
        ],
      ]);
}

class JobDetail extends StatefulWidget {
  final String id;
  const JobDetail({super.key, required this.id});
  @override
  State<JobDetail> createState() => _JobDetailState();
}

class _JobDetailState extends State<JobDetail> {
  int token = 0;
  void refresh() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return AsyncView<Map<String, Object?>>(
      reloadToken: token,
      load: () => s.jobs.get(widget.id),
      builder: (c, j) {
        final status = j['status'] as String;
        final closed = JobStatus.closed.contains(status);
        final canEdit = app.can(Perm.jobsEdit) && !app.readOnly;
        return Scaffold(
          appBar: ZkAppBar(
            title: Text('${j['job_no']}'),
            actions: [
              if (canEdit && !closed)
                IconButton(tooltip: tr('Edit'), icon: const Icon(Icons.edit), onPressed: () async {
                  if (await openJobForm(context, customerId: j['customer_id'] as String, existing: j) != null) refresh();
                }),
              IconButton(
                tooltip: tr('Job card (print / PDF)'),
                icon: const Icon(Icons.print),
                onPressed: () => showDocActions(context,
                    fileName: 'JobCard_${j['job_no']}', make: (d) => d.jobCard(widget.id),
                    whatsappPhone: (j['customer_whatsapp'] ?? j['customer_phone']) as String?, customerId: j['customer_id'] as String),
              ),
              PopupMenuButton<String>(
                onSelected: (v) => _menu(v, j),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'wa_booking', child: Text(tr('WhatsApp: booking confirmation'))),
                  if (j['technician_id'] != null) PopupMenuItem(value: 'wa_tech', child: Text(tr('WhatsApp: technician assigned'))),
                  if (status == JobStatus.completed || status == JobStatus.delivered)
                    PopupMenuItem(value: 'wa_done', child: Text(tr('WhatsApp: job completed'))),
                  if (status == JobStatus.delivered) PopupMenuItem(value: 'wa_feedback', child: Text(tr('WhatsApp: ask for feedback'))),
                  PopupMenuItem(value: 'customer', child: Text(tr('Open customer'))),
                ],
              ),
            ],
          ),
          body: PageList(children: [
            _head(j),
            if (canEdit) _nextStep(j),
            SectionCard(
              title: tr('Details'),
              children: [
                kvIf(tr('Job type'), label(jobTypeLabels, j['job_type'])),
                kvIf(tr('Category'), j['category_name'] == null ? null : (L10n.isUrdu && j['category_name_ur'] != null ? j['category_name_ur'] : j['category_name']) as String),
                kvIf(tr('Service'), j['service_type'] as String?),
                kvIf(tr('Address'), _address(j)),
                kvIf(tr('Equipment'), [j['equipment_name'], j['brand'], j['model']].whereType<String>().join(' · ')),
                kvIf(tr('Serial number'), j['serial_no'] as String?),
                kvIf(tr('Problem'), j['reported_fault'] as String?),
                kvIf(tr('Inspection notes'), j['inspection_notes'] as String?),
                kvIf(tr('Work required'), j['required_work'] as String?),
                kvIf(tr('Customer instructions'), j['customer_instructions'] as String?),
                kvIf(tr('Booked on'), niceDate(j['booking_date'])),
                kvIf(tr('Visit time'), niceDate(j['scheduled_at'])),
                kvIf(tr('Expected completion'), niceDate(j['expected_date'])),
                kvIf(tr('Technician'), (j['technician_name'] ?? tr('Not assigned')) as String),
                if ((j['warranty_days'] as int? ?? 0) > 0) KV(tr('Warranty (days)'), '${j['warranty_days']}'),
                if (j['cancel_reason'] != null) KV(tr('Cancel reason'), j['cancel_reason'] as String),
                if (j['invoice_no'] != null) KV(tr('Invoice'), '${j['invoice_no']} (${label(invoiceStatusLabels, j['invoice_status'])})'),
              ],
            ),
            if (canEdit) _actions(j),
            if (app.canFinance || app.can(Perm.invoicesView)) _money(j),
            _parts(j, canEdit && !closed),
            _photos(j, canEdit),
            _history(),
          ]),
        );
      },
    );
  }

  static String? _address(Map<String, Object?> j) {
    final a = [j['address_text'], j['location_text']].whereType<String>().where((e) => e.trim().isNotEmpty).join(', ');
    return a.isEmpty ? null : a;
  }

  /// Who the job is for, where it stands, and the ways to reach the customer.
  Widget _head(Map<String, Object?> j) {
    final z = ZkColors.of(context);
    final status = j['status'] as String;
    final due = dueInfo(j, svc(context).ctx.clock.today());
    final phone = j['customer_phone'] as String?;
    final address = _address(j);
    final what = [j['equipment_name'] ?? j['service_type'], j['reported_fault']]
        .whereType<String>().where((e) => e.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Raised(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            SoftIcon(jobIcon(j), color: statusColor(status), size: 54),
            const Gap(),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${j['customer_name']}', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: z.ink, fontSize: 18, fontWeight: FontWeight.w800)),
                if (what.isNotEmpty) Text(what, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: z.sub)),
              ]),
            ),
          ]),
          const Gap(10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            Pill(label(jobStatusLabels, status), statusColor(status)),
            if (due != null) Pill(due.$1, due.$2, icon: Icons.schedule_rounded),
          ]),
          if (status != JobStatus.cancelled) ...[const Gap(16), JobSteps(status)],
          const Gap(14),
          ContactRow([
            ContactAction(Icons.call_rounded, ZkColors.blue, tr('Call'), onTap: phone == null ? null : () => callPhone(context, phone)),
            ContactAction(Icons.chat_rounded, ZkColors.green, tr('WhatsApp'),
                onTap: phone == null ? null : () => chatWhatsApp(context, (j['customer_whatsapp'] as String?) ?? phone)),
            ContactAction(Icons.map_rounded, ZkColors.orange, tr('Map'), onTap: address == null ? null : () => openMap(context, address)),
          ]),
        ]),
      ),
    );
  }

  /// One big button for what normally comes next.
  Widget _nextStep(Map<String, Object?> j) {
    final app = appOf(context);
    final s = svc(context);
    final status = j['status'] as String;
    Future<void> move(String to) async {
      await guard(context, () => s.jobs.changeStatus(widget.id, to), success: tr('Status changed'));
      if (mounted) refresh();
    }

    final (String, IconData, Future<void> Function())? step = switch (status) {
      JobStatus.delivered || JobStatus.cancelled => null,
      JobStatus.inProgress || JobStatus.waitingParts => (tr('Work is finished'), Icons.task_alt_rounded, () => move(JobStatus.completed)),
      JobStatus.completed when j['invoice_id'] == null && app.can(Perm.invoicesCreate) => (
          tr('Make the bill'),
          Icons.receipt_long_rounded,
          () async {
            final id = await openInvoiceForm(context, jobId: widget.id);
            if (id != null && mounted) await openPage(context, InvoiceDetail(id: id));
            if (mounted) refresh();
          }
        ),
      JobStatus.completed => (tr('Hand over to customer'), Icons.handshake_rounded, () => move(JobStatus.delivered)),
      _ => (tr('Start work'), Icons.play_arrow_rounded, () => move(JobStatus.inProgress)),
    };
    if (step == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
      child: GradButton(step.$1, icon: step.$2, onPressed: step.$3),
    );
  }

  Widget _actions(Map<String, Object?> j) {
    final s = svc(context);
    final app = appOf(context);
    final status = j['status'] as String;
    final next = [for (final t in JobStatus.all) if (t != status && JobStatus.canMove(status, t)) t];
    return SectionCard(title: tr('More actions'), children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (next.isNotEmpty)
          OutlinedButton.icon(
            icon: const Icon(Icons.swap_horiz),
            label: Text(tr('Change status')),
            onPressed: () async {
              final to = await showDialog<String>(
                  context: context,
                  builder: (c) => SimpleDialog(title: Text(tr('New status')), children: [
                        for (final t in next)
                          if (t != JobStatus.cancelled || app.can(Perm.jobsCancel))
                            SimpleDialogOption(onPressed: () => Navigator.pop(c, t), child: Text(label(jobStatusLabels, t))),
                      ]));
              if (to == null || !mounted) return;
              String? reason;
              if (to == JobStatus.cancelled) {
                reason = await askText(context, tr('Why is the job cancelled?'));
                if (reason == null) return;
              }
              if (!mounted) return;
              final note = to == JobStatus.cancelled ? null : await askText(context, tr('Note (optional)'), required: false);
              if (!mounted) return;
              await guard(context, () => s.jobs.changeStatus(widget.id, to, note: note, cancelReason: reason), success: tr('Status changed'));
              refresh();
            },
          ),
        if (app.can(Perm.jobsAssign) && !JobStatus.closed.contains(status))
          OutlinedButton.icon(
            icon: const Icon(Icons.engineering),
            label: Text(tr('Assign technician')),
            onPressed: () async {
              final techs = await s.staff.technicians();
              if (!mounted) return;
              final pick = await showDialog<String>(
                  context: context,
                  builder: (c) => SimpleDialog(title: Text(tr('Technician')), children: [
                        SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: Text(tr('Not assigned'))),
                        for (final t in techs)
                          SimpleDialogOption(onPressed: () => Navigator.pop(c, t['id'] as String), child: Text(t['name'] as String)),
                      ]));
              if (pick == null || !mounted) return;
              await guard(context, () => s.jobs.assign(widget.id, pick.isEmpty ? null : pick), success: tr('Saved'));
              refresh();
            },
          ),
        if (app.can(Perm.paymentsReceive) && j['invoice_id'] == null && status != JobStatus.cancelled)
          OutlinedButton.icon(
            icon: const Icon(Icons.payments),
            label: Text(tr('Advance payment')),
            onPressed: () async {
              await receivePaymentDialog(context, customer: {'id': j['customer_id'], 'name': j['customer_name']}, jobId: widget.id);
              refresh();
            },
          ),
        // For a finished job the big button above makes the bill.
        if (app.can(Perm.invoicesCreate) && j['invoice_id'] == null && status != JobStatus.cancelled && status != JobStatus.completed)
          OutlinedButton.icon(
            icon: const Icon(Icons.receipt_long),
            label: Text(tr('Make invoice')),
            onPressed: () async {
              final id = await openInvoiceForm(context, jobId: widget.id);
              if (id != null && mounted) {
                await openPage(context, InvoiceDetail(id: id));
              }
              refresh();
            },
          ),
        if (j['invoice_id'] != null)
          OutlinedButton.icon(
            icon: const Icon(Icons.receipt),
            label: Text(tr('Open invoice')),
            onPressed: () async {
              await openPage(context, InvoiceDetail(id: j['invoice_id'] as String));
              refresh();
            },
          ),
        if (app.can(Perm.bookingsManage) && !JobStatus.closed.contains(status))
          OutlinedButton.icon(
            icon: const Icon(Icons.event),
            label: Text(tr('Book visit')),
            onPressed: () async {
              final start = await _askDateTime(context);
              if (start == null || !mounted) return;
              final end = _plusMinutes(start, 60);
              await guard(context, () async {
                try {
                  await s.bookings.save(jobId: widget.id, customerId: j['customer_id'] as String, technicianId: j['technician_id'] as String?,
                      title: '${j['job_no']} ${j['customer_name']}', start: start, end: end, location: (j['address_text'] ?? j['location_text']) as String?);
                } on BookingConflict catch (e) {
                  if (mounted && await confirm(context, '${errorText(e)}\n\n${tr('Book anyway?')}')) {
                    await s.bookings.save(jobId: widget.id, customerId: j['customer_id'] as String, technicianId: j['technician_id'] as String?,
                        title: '${j['job_no']} ${j['customer_name']}', start: start, end: end, ignoreConflicts: true,
                        location: (j['address_text'] ?? j['location_text']) as String?);
                  }
                }
              }, success: tr('Visit booked'));
            },
          ),
      ]),
    ]);
  }

  Widget _money(Map<String, Object?> j) => AsyncView<JobTotals>(
        reloadToken: token,
        load: () => svc(context).jobs.totals(widget.id),
        builder: (c, t) => SectionCard(title: tr('Charges'), children: [
          KV(tr('Labour'), money(t.labour)),
          KV(tr('Parts'), money(t.parts)),
          if (t.transport > 0) KV(tr('Transport'), money(t.transport)),
          if (t.discount > 0) KV(tr('Discount'), '- ${money(t.discount)}'),
          KV(tr('Total'), money(t.total), bold: true),
          if (t.advance > 0) KV(tr('Advance received'), money(t.advance)),
          KV(tr('Remaining'), money(t.remaining), bold: true),
        ]),
      );

  Widget _parts(Map<String, Object?> j, bool canEdit) {
    final s = svc(context);
    final app = appOf(context);
    return AsyncView<List<Map<String, Object?>>>(
      reloadToken: token,
      load: () => s.jobs.parts(widget.id),
      builder: (c, parts) => SectionCard(
        title: tr('Parts used'),
        trailing: canEdit
            ? FilledButton.tonalIcon(icon: const Icon(Icons.add), label: Text(tr('Add part')), onPressed: () async {
                await _addPart();
                refresh();
              })
            : null,
        children: [
          if (parts.isEmpty) Text(tr('No parts used yet')),
          for (final p in parts)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${p['description']}${p['status'] == 'returned' ? ' (${tr('returned')})' : ''}'),
              subtitle: Text('${Qty.format(p['qty_milli'] as int)} × ${money(p['unit_price_minor'] as int)}'
                  '${app.can(Perm.viewCostPrices) ? ' · ${tr('cost')} ${money(p['unit_cost_minor'] as int)}' : ''}'),
              trailing: canEdit && p['status'] == 'issued' && j['invoice_id'] == null
                  ? TextButton(
                      onPressed: () async {
                        if (await confirm(context, tr('Return this part to stock?')) && mounted) {
                          await guard(context, () => s.jobs.returnPart(p['id'] as String));
                          refresh();
                        }
                      },
                      child: Text(tr('Return')))
                  : null,
            ),
        ],
      ),
    );
  }

  Future<void> _addPart() async {
    final s = svc(context);
    final fromStock = await showDialog<bool>(
        context: context,
        builder: (c) => SimpleDialog(title: Text(tr('Add part')), children: [
              SimpleDialogOption(onPressed: () => Navigator.pop(c, true), child: ListTile(leading: const Icon(Icons.inventory_2), title: Text(tr('From my stock')))),
              SimpleDialogOption(onPressed: () => Navigator.pop(c, false), child: ListTile(leading: const Icon(Icons.shopping_bag), title: Text(tr('Bought from outside')))),
            ]));
    if (fromStock == null || !mounted) return;
    Map<String, Object?>? item;
    if (fromStock) {
      item = await pickItem(context);
      if (item == null || !mounted) return;
    }
    final desc = TextEditingController(text: item?['name'] as String?);
    final qty = TextEditingController(text: '1');
    final price = TextEditingController(text: item == null ? '' : Money.toInput(item['sale_price_minor'] as int));
    final cost = TextEditingController();
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(item == null ? tr('Part bought from outside') : item['name'] as String),
        content: SizedBox(
          width: 420,
          child: Form(
            key: key,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (item == null) textField(desc, tr('Description'), required: true),
              if (item != null) Text('${tr('In stock')}: ${Qty.format(item['qty_milli'] as int)} ${item['unit']}'),
              QtyField(controller: qty, label: tr('Quantity')),
              MoneyField(controller: price, label: tr('Price charged to customer (each)'), required: true),
              if (item == null) MoneyField(controller: cost, label: tr('What you paid (each)')),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null, child: Text(tr('Add'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Future<void> issue(bool allowNegative) => s.jobs.issuePart(widget.id,
        itemId: item?['id'] as String?, description: desc.text, qtyMilli: Qty.parse(qty.text),
        unitPriceMinor: Money.parse(price.text), unitCostMinor: moneyOf(cost), allowNegative: allowNegative);
    try {
      await issue(false);
      if (mounted) toast(context, tr('Part added'));
    } catch (e) {
      if (!mounted) return;
      final msg = errorText(e);
      if (e is BusinessException && e.message.startsWith('Not enough stock') && s.ctx.session!.can(Perm.inventoryAllowNegative)) {
        if (await confirm(context, '$msg\n\n${tr('Use it anyway? Stock will go below zero.')}') && mounted) {
          await guard(context, () => issue(true));
        }
      } else {
        toast(context, msg, error: true);
      }
    }
  }

  Widget _photos(Map<String, Object?> j, bool canEdit) {
    final s = svc(context);
    return AsyncView<List<Map<String, Object?>>>(
      reloadToken: token,
      load: () => s.jobs.photos(widget.id),
      builder: (c, photos) => SectionCard(
        title: tr('Photos'),
        trailing: canEdit
            ? PopupMenuButton<String>(
                icon: const Icon(Icons.add_a_photo),
                onSelected: (kind) async {
                  await _addPhoto(kind);
                  refresh();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'before', child: Text(tr('Before repair'))),
                  PopupMenuItem(value: 'after', child: Text(tr('After repair'))),
                  PopupMenuItem(value: 'other', child: Text(tr('Other'))),
                ],
              )
            : null,
        children: [
          if (photos.isEmpty) Text(tr('No photos')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in photos)
              Column(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: File(p['file_path'] as String).existsSync()
                      ? Image.file(File(p['file_path'] as String), width: 120, height: 120, fit: BoxFit.cover)
                      : Container(width: 120, height: 120, color: Colors.black12, child: const Icon(Icons.broken_image)),
                ),
                Text(tr(p['kind'] == 'before' ? 'Before' : p['kind'] == 'after' ? 'After' : 'Other')),
              ]),
          ]),
        ],
      ),
    );
  }

  Future<void> _addPhoto(String kind) async {
    final s = svc(context);
    final dir = await PlatformInfo.photosDir();
    if (!mounted) return;
    String? path;
    if (PlatformInfo.isAndroid) {
      final src = await showDialog<ImageSource>(
          context: context,
          builder: (c) => SimpleDialog(children: [
                SimpleDialogOption(onPressed: () => Navigator.pop(c, ImageSource.camera), child: ListTile(leading: const Icon(Icons.photo_camera), title: Text(tr('Camera')))),
                SimpleDialogOption(onPressed: () => Navigator.pop(c, ImageSource.gallery), child: ListTile(leading: const Icon(Icons.photo), title: Text(tr('Gallery')))),
              ]));
      if (src == null || !mounted) return;
      // Without camera permission this fails; guard shows why instead of doing nothing.
      final x = await guard(context, () => ImagePicker().pickImage(source: src, maxWidth: 1600, imageQuality: 80));
      if (x == null) return;
      await Directory(dir).create(recursive: true);
      path = '$dir/${newId()}.jpg';
      await File(path).writeAsBytes(await x.readAsBytes(), flush: true);
    } else {
      if (!mounted) return;
      path = await guard<String?>(context, () => pickFileCopy(destDir: dir, imagesOnly: true));
    }
    if (path == null || !mounted) return;
    await guard(context, () => s.jobs.addPhoto(widget.id, kind, path!));
  }

  Widget _history() => AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: () => svc(context).jobs.history(widget.id),
        builder: (c, h) => SectionCard(title: tr('Status history'), children: [
          for (final r in h)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history, size: 18),
              title: Text(label(jobStatusLabels, r['to_status'])),
              subtitle: Text([niceDate(Clock.dateKey(DateTime.parse(r['at'] as String).toUtc().add(const Duration(hours: 5)))), r['display_name'], r['note']]
                  .whereType<String>().join(' · ')),
            ),
        ]),
      );

  Future<void> _menu(String v, Map<String, Object?> j) async {
    final s = svc(context);
    final biz = await s.settings.all();
    final phone = (j['customer_whatsapp'] ?? j['customer_phone']) as String?;
    final vars = <String, String?>{
      'business': biz['business_name'], 'business_phone': biz['mobile'], 'customer': j['customer_name'] as String,
      'job_no': j['job_no'] as String, 'date': ((j['scheduled_at'] ?? j['booking_date']) as String?)?.replaceAll('T', ' '),
      'technician': j['technician_name'] as String?, 'technician_phone': j['technician_phone'] as String?,
    };
    String? key;
    switch (v) {
      case 'customer':
        if (mounted) await openPage(context, CustomerDetail(id: j['customer_id'] as String));
        return;
      case 'wa_booking':
        key = 'booking_confirmation';
      case 'wa_tech':
        key = 'technician_assigned';
      case 'wa_feedback':
        key = 'feedback_request';
      case 'wa_done':
        key = 'job_completed';
        final t = await s.jobs.totals(widget.id);
        vars['amount'] = Money.format(t.total, symbol: false);
        vars['balance'] = Money.format(t.remaining, symbol: false);
    }
    final text = await s.messages.build(key!, L10n.lang, vars);
    if (mounted) await openWhatsApp(context, phone: phone, text: text, templateKey: key, customerId: j['customer_id'] as String);
  }
}

Future<String?> _askDateTime(BuildContext context) async {
  final d = await pickDateKey(context);
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 10, minute: 0));
  if (t == null) return null;
  return '${d}T${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

String _plusMinutes(String start, int minutes) {
  final dt = DateTime.parse(start).add(Duration(minutes: minutes));
  return '${Clock.dateKey(dt)}T${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

// Re-exported helpers for other screens.
Future<String?> askDateTime(BuildContext context) => _askDateTime(context);
String plusMinutes(String start, int minutes) => _plusMinutes(start, minutes);
