import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/clock.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/booking_service.dart';
import '../app_state.dart';
import '../common.dart';
import '../doc_actions.dart';
import '../notifications.dart';
import 'customers_screen.dart';
import 'jobs_screen.dart';

const bookingStatusLabels = {'scheduled': 'Scheduled', 'done': 'Done', 'cancelled': 'Cancelled', 'no_show': 'Customer not available'};

class BookingsScreen extends StatefulWidget {
  const BookingsScreen({super.key});
  @override
  State<BookingsScreen> createState() => _BookingsScreenState();
}

class _BookingsScreenState extends State<BookingsScreen> {
  String mode = 'day';
  late DateTime anchor = parseDateKey(svc(context).ctx.clock.today());
  String? techId;
  int token = 0;

  (String, String) get range {
    switch (mode) {
      case 'week':
        final start = anchor.subtract(Duration(days: anchor.weekday % 7)); // week starts Sunday
        return (Clock.dateKey(start), Clock.dateKey(start.add(const Duration(days: 6))));
      case 'month':
        return (Clock.dateKey(DateTime(anchor.year, anchor.month, 1)), Clock.dateKey(DateTime(anchor.year, anchor.month + 1, 0)));
      default:
        return (Clock.dateKey(anchor), Clock.dateKey(anchor));
    }
  }

  void shift(int dir) => setState(() {
        anchor = switch (mode) {
          'week' => anchor.add(Duration(days: 7 * dir)),
          'month' => DateTime(anchor.year, anchor.month + dir, 1),
          _ => anchor.add(Duration(days: dir)),
        };
      });

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    final (from, to) = range;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Bookings'))),
      floatingActionButton: app.can(Perm.bookingsManage) && !app.readOnly
          ? FloatingActionButton.extended(
              onPressed: () async {
                await bookingForm(context, date: Clock.dateKey(anchor));
                setState(() => token++);
              },
              icon: const Icon(Icons.event_available),
              label: Text(tr('New booking')))
          : null,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'day', label: Text(tr('Day'))),
                ButtonSegment(value: 'week', label: Text(tr('Week'))),
                ButtonSegment(value: 'month', label: Text(tr('Month'))),
              ],
              selected: {mode},
              onSelectionChanged: (v) => setState(() => mode = v.first),
            ),
            IconButton(onPressed: () => shift(-1), icon: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_right : Icons.chevron_left)),
            TextButton(
              onPressed: () async {
                final d = await pickDateKey(context, initial: Clock.dateKey(anchor));
                if (d != null) setState(() => anchor = parseDateKey(d));
              },
              child: Text(from == to ? from : '$from → $to'),
            ),
            IconButton(onPressed: () => shift(1), icon: Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right)),
            TextButton(onPressed: () => setState(() => anchor = parseDateKey(s.ctx.clock.today())), child: Text(tr('Today'))),
            AsyncView<List<Map<String, Object?>>>(
              load: s.staff.technicians,
              builder: (c, techs) => SizedBox(
                width: 220,
                child: dropdown<String?>(label: tr('Technician'), value: techId,
                    items: {null: tr('All technicians'), for (final t in techs) t['id'] as String: t['name'] as String},
                    onChanged: (v) => setState(() => techId = v)),
              ),
            ),
          ]),
        ),
        Expanded(
          child: AsyncView<List<Map<String, Object?>>>(
            reloadToken: '$from|$to|$techId|$token',
            load: () => s.bookings.range(from, to, technicianId: techId),
            builder: (c, rows) => switch (mode) {
              'month' => _month(rows),
              'week' => _week(rows, from),
              _ => _list(rows),
            },
          ),
        ),
      ]),
    );
  }

  Widget _list(List<Map<String, Object?>> rows) => rows.isEmpty
      ? EmptyState(tr('No bookings on this day'), icon: Icons.event_busy)
      : ListView(children: [for (final b in rows) _tile(b)]);

  Widget _tile(Map<String, Object?> b) => ListTile(
        leading: Text('${(b['start_at'] as String).substring(11, 16)}\n${(b['end_at'] as String).substring(11, 16)}', textAlign: TextAlign.center),
        title: Text(b['title'] as String),
        subtitle: Text([b['customer_name'], b['technician_name'], b['location']].whereType<String>().join(' · ')),
        trailing: StatusChip(label(bookingStatusLabels, b['status']), color: b['status'] == 'scheduled' ? Colors.blue : b['status'] == 'done' ? Colors.green : Colors.grey),
        onTap: () async {
          await bookingActions(context, b);
          setState(() => token++);
        },
      );

  Widget _week(List<Map<String, Object?>> rows, String from) {
    final start = parseDateKey(from);
    return ListView(children: [
      for (var i = 0; i < 7; i++) ...[
        Builder(builder: (c) {
          final day = Clock.dateKey(start.add(Duration(days: i)));
          final list = rows.where((b) => (b['start_at'] as String).startsWith(day)).toList();
          return SectionCard(
            title: '${_weekday(start.add(Duration(days: i)))} $day',
            trailing: Text('${list.length}'),
            children: [if (list.isEmpty) Text(tr('Free')), for (final b in list) _tile(b)],
          );
        }),
      ],
    ]);
  }

  Widget _month(List<Map<String, Object?>> rows) {
    final first = DateTime(anchor.year, anchor.month, 1);
    final lead = first.weekday % 7;
    final days = DateTime(anchor.year, anchor.month + 1, 0).day;
    final today = svc(context).ctx.clock.today();
    return GridView.count(
      crossAxisCount: 7,
      padding: const EdgeInsets.all(8),
      childAspectRatio: 1.1,
      children: [
        for (final w in ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']) Center(child: Text(tr(w), style: const TextStyle(fontWeight: FontWeight.bold))),
        for (var i = 0; i < lead; i++) const SizedBox(),
        for (var d = 1; d <= days; d++)
          Builder(builder: (c) {
            final key = Clock.dateKey(DateTime(anchor.year, anchor.month, d));
            final n = rows.where((b) => (b['start_at'] as String).startsWith(key) && b['status'] == 'scheduled').length;
            return InkWell(
              onTap: () => setState(() {
                anchor = DateTime(anchor.year, anchor.month, d);
                mode = 'day';
              }),
              child: Card(
                color: key == today ? Theme.of(context).colorScheme.primaryContainer : null,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('$d'),
                  if (n > 0) CircleAvatar(radius: 10, child: Text('$n', style: const TextStyle(fontSize: 11))),
                ]),
              ),
            );
          }),
      ],
    );
  }

  String _weekday(DateTime d) => tr(['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d.weekday % 7]);
}

Future<void> bookingActions(BuildContext context, Map<String, Object?> b) async {
  final s = svc(context);
  final canManage = s.ctx.session!.can(Perm.bookingsManage) && !appOf(context).readOnly;
  final v = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(b['title'] as String), subtitle: Text('${(b['start_at'] as String).replaceAll('T', ' ')} · ${label(bookingStatusLabels, b['status'])}')),
          if (b['job_id'] != null) ListTile(leading: const Icon(Icons.build), title: Text(tr('Open job')), onTap: () => Navigator.pop(c, 'job')),
          if (b['customer_id'] != null) ListTile(leading: const Icon(Icons.chat), title: Text(tr('WhatsApp: booking confirmation')), onTap: () => Navigator.pop(c, 'wa')),
          if (canManage && b['status'] == 'scheduled') ...[
            ListTile(leading: const Icon(Icons.edit_calendar), title: Text(tr('Reschedule / edit')), onTap: () => Navigator.pop(c, 'edit')),
            ListTile(leading: const Icon(Icons.check), title: Text(tr('Mark done')), onTap: () => Navigator.pop(c, 'done')),
            ListTile(leading: const Icon(Icons.person_off), title: Text(tr('Customer not available')), onTap: () => Navigator.pop(c, 'no_show')),
            ListTile(leading: const Icon(Icons.cancel), title: Text(tr('Cancel booking')), onTap: () => Navigator.pop(c, 'cancelled')),
          ],
        ]),
      ),
    ),
  );
  if (v == null || !context.mounted) return;
  switch (v) {
    case 'job':
      await openPage(context, JobDetail(id: b['job_id'] as String));
    case 'edit':
      await bookingForm(context, existing: b);
    case 'wa':
      final biz = await s.settings.all();
      final text = await s.messages.build('booking_confirmation', L10n.lang, {
        'business': biz['business_name'], 'business_phone': biz['mobile'], 'customer': b['customer_name'] as String?,
        'date': (b['start_at'] as String).replaceAll('T', ' '), 'job_no': (b['job_no'] ?? '') as String,
      });
      if (context.mounted) {
        await openWhatsApp(context, phone: b['customer_phone'] as String?, text: text, templateKey: 'booking_confirmation', customerId: b['customer_id'] as String);
      }
    default:
      await guard(context, () => s.bookings.setStatus(b['id'] as String, v), success: tr('Saved'));
      await rescheduleReminders(s);
  }
}

Future<void> bookingForm(BuildContext context, {Map<String, Object?>? existing, String? date}) async {
  final s = svc(context);
  final techs = await s.staff.technicians();
  if (!context.mounted) return;
  Map<String, Object?>? cust = existing?['customer_id'] == null ? null : {'id': existing!['customer_id'], 'name': existing['customer_name']};
  String? tech = existing?['technician_id'] as String?;
  final title = TextEditingController(text: existing?['title'] as String?);
  final location = TextEditingController(text: existing?['location'] as String?);
  final notes = TextEditingController(text: existing?['notes'] as String?);
  var day = (existing?['start_at'] as String?)?.substring(0, 10) ?? date ?? s.ctx.clock.today();
  var start = (existing?['start_at'] as String?)?.substring(11, 16) ?? '10:00';
  var minutes = existing == null ? 60 : DateTime.parse(existing['end_at'] as String).difference(DateTime.parse(existing['start_at'] as String)).inMinutes;
  var reminder = (existing?['reminder_minutes'] as int?) ?? 60;

  Future<bool> save({bool ignore = false}) async {
    final st = '${day}T$start';
    final en = plusMinutes(st, minutes);
    try {
      await s.bookings.save(
          id: existing?['id'] as String?, jobId: existing?['job_id'] as String?, customerId: cust?['id'] as String?, technicianId: tech,
          title: title.text.trim().isEmpty ? (cust?['name'] as String? ?? tr('Booking')) : title.text, start: st, end: en,
          location: location.text, reminderMinutes: reminder, notes: notes.text, ignoreConflicts: ignore);
      await rescheduleReminders(s);
      return true;
    } on BookingConflict catch (e) {
      if (!context.mounted) return false;
      final names = e.clashes.map((x) => '${(x['start_at'] as String).substring(11, 16)} ${x['title']}').join('\n');
      if (await confirm(context, '${errorText(e)}:\n$names\n\n${tr('Book anyway?')}')) return save(ignore: true);
      return false;
    } catch (e) {
      if (context.mounted) toast(context, errorText(e), error: true);
      return false;
    }
  }

  await openPage<bool>(
    context,
    FormPage(
      title: existing == null ? tr('New booking') : tr('Reschedule / edit'),
      onSave: save,
      fields: (c) => [
        StatefulBuilder(builder: (c, setS) => Column(children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person),
                title: Text(cust?['name'] as String? ?? tr('Choose customer (optional)')),
                onTap: existing?['job_id'] != null ? null : () async {
                  final x = await pickCustomer(c);
                  if (x != null) setS(() => cust = x);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(day),
                onTap: () async {
                  final d = await pickDateKey(c, initial: day);
                  if (d != null) setS(() => day = d);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: Text(start),
                onTap: () async {
                  final p = start.split(':').map(int.parse).toList();
                  final t = await showTimePicker(context: c, initialTime: TimeOfDay(hour: p[0], minute: p[1]));
                  if (t != null) setS(() => start = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
                },
              ),
              dropdown<int>(label: tr('Duration'), value: minutes,
                  items: {30: tr('30 minutes'), 60: tr('1 hour'), 90: tr('1.5 hours'), 120: tr('2 hours'), 180: tr('3 hours'), 240: tr('4 hours'), 480: tr('Full day'),
                    if (![30, 60, 90, 120, 180, 240, 480].contains(minutes)) minutes: '$minutes min'},
                  onChanged: (v) => setS(() => minutes = v!)),
            ])),
        dropdown<String?>(label: tr('Technician'), value: tech,
            items: {null: tr('Not assigned'), for (final t in techs) t['id'] as String: t['name'] as String}, onChanged: (v) => tech = v),
        textField(title, tr('Title (e.g. AC service visit)')),
        textField(location, tr('Location')),
        dropdown<int>(label: tr('Reminder'), value: reminder,
            items: {0: tr('No reminder'), 15: tr('15 minutes before'), 30: tr('30 minutes before'), 60: tr('1 hour before'), 120: tr('2 hours before'), 1440: tr('1 day before'),
              if (![0, 15, 30, 60, 120, 1440].contains(reminder)) reminder: '$reminder min'},
            onChanged: (v) => reminder = v!),
        textField(notes, tr('Notes'), maxLines: 2),
      ],
    ),
  );
}
