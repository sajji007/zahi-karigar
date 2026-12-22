// The list, header and card pieces used on every inner screen, so all
// sections of the app look and behave the same.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/clock.dart';
import '../l10n/strings.dart';
import '../services/base.dart';
import '../services/job_service.dart';
import 'common.dart';
import 'customer/customer_app.dart' show categoryIcon, guessService;
import 'kit.dart';
import 'theme.dart';

// ---------------------------------------------------------------- dates

const _monthsEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _monthsUr = ['جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون', 'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر'];

/// '2026-12-12' as "12 Dec 2026", and '2026-12-12T16:00' as "12 Dec 2026, 4:00 PM".
/// Anything that is not a date is returned as it is.
String niceDate(Object? key) {
  final k = (key ?? '').toString();
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?').firstMatch(k);
  if (m == null) return k;
  final month = int.parse(m[2]!);
  if (month < 1 || month > 12) return k;
  // The invisible right-to-left mark keeps day, month and year together after an English code like INV-00002.
  final d = '${L10n.isUrdu ? '\u200F' : ''}${int.parse(m[3]!)} ${(L10n.isUrdu ? _monthsUr : _monthsEn)[month - 1]} ${m[1]}';
  return m[4] == null ? d : '$d${L10n.isUrdu ? '،' : ','} ${niceTime('${m[4]}:${m[5]}')}';
}

/// '16:00' as "4:00 PM".
String niceTime(String hhmm) {
  final h = int.parse(hhmm.substring(0, 2));
  final h12 = h % 12 == 0 ? 12 : h % 12;
  final clock = '$h12:${hhmm.substring(3, 5)}';
  if (!L10n.isUrdu) return '$clock ${h < 12 ? 'AM' : 'PM'}';
  return '${h < 4 || h >= 20 ? 'رات' : h < 12 ? 'صبح' : h < 16 ? 'دوپہر' : 'شام'} $clock';
}

/// When a job is due, in plain words: text and colour. Null when no date is set.
(String, Color)? dueInfo(Map<String, Object?> job, String today) {
  final sched = job['scheduled_at'] as String?;
  final due = (job['expected_date'] as String?) ?? (sched != null && sched.length >= 10 ? sched.substring(0, 10) : null);
  if (due == null || due.length < 10) return null;
  if (JobStatus.closed.contains(job['status'])) return (niceDate(due), const Color(0xFF7A8099));
  final days = parseDateKey(due).difference(parseDateKey(today)).inDays;
  if (days < 0) return (tr('Late by {n} day(s)').replaceAll('{n}', '${-days}'), ZkColors.red);
  if (days == 0) {
    final time = sched != null && sched.startsWith(today) && sched.length >= 16 ? ' ${niceTime(sched.substring(11, 16))}' : '';
    return ('${tr('Today')}$time', ZkColors.orange);
  }
  if (days == 1) return (tr('Tomorrow'), ZkColors.blue);
  return (niceDate(due), ZkColors.blue);
}

/// Keeps "4 pcs" in that order inside Urdu text.
String ltr(String s) => L10n.isUrdu ? '\u2066$s\u2069' : s;

// ---------------------------------------------------------------- contact

/// Opens the phone dialer. The user presses Call there.
Future<void> callPhone(BuildContext context, String? phone) async {
  final n = whatsappNumber(phone);
  if (n == null) return toast(context, tr('This customer has no valid mobile number.'), error: true);
  final ok = await guard(context, () => launchUrl(Uri.parse('tel:+$n'), mode: LaunchMode.externalApplication));
  if (ok == false && context.mounted) toast(context, tr('Could not open the phone dialer.'), error: true);
}

/// Opens the WhatsApp chat with this number, without any text filled in.
Future<void> chatWhatsApp(BuildContext context, String? phone) async {
  final n = whatsappNumber(phone);
  if (n == null) return toast(context, tr('This customer has no valid mobile number.'), error: true);
  final ok = await guard(context, () => launchUrl(Uri.parse('https://wa.me/$n'), mode: LaunchMode.externalApplication));
  if (ok == false && context.mounted) toast(context, tr('Could not open WhatsApp.'), error: true);
}

/// Shows an address in Google Maps.
Future<void> openMap(BuildContext context, String address) async {
  final uri = Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': address});
  final ok = await guard(context, () => launchUrl(uri, mode: LaunchMode.externalApplication));
  if (ok == false && context.mounted) toast(context, tr('Could not open the map.'), error: true);
}

/// Small round tinted button, used for call and WhatsApp on cards.
class RoundAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onTap;
  const RoundAction(this.icon, this.color, this.tooltip, {super.key, this.onTap});
  @override
  Widget build(BuildContext context) {
    final color = ZkColors.tone(context, this.color);
    return Tooltip(
        message: tooltip,
        child: Material(
          color: color.withValues(alpha: .13),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 21, color: color)),
          ),
        ),
      );
  }
}

/// Wide button with an icon above its name: Call, WhatsApp, Map...
class ContactAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback? onTap;
  const ContactAction(this.icon, this.color, this.label, {super.key, this.onTap});
  @override
  Widget build(BuildContext context) {
    final color = ZkColors.tone(context, this.color);
    return Opacity(
        opacity: onTap == null ? .4 : 1,
        child: Material(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ZkColors.of(context).ink)),
                ),
              ]),
            ),
          ),
        ),
      );
  }
}

class ContactRow extends StatelessWidget {
  final List<Widget> actions;
  const ContactRow(this.actions, {super.key});
  @override
  Widget build(BuildContext context) => Row(children: [
        for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: actions[i])],
      ]);
}

// ---------------------------------------------------------------- top bar

/// The gradient top bar of every section. Takes the same options as [AppBar].
class ZkAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget? title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  const ZkAppBar({super.key, this.title, this.actions, this.bottom});

  static const _bar = 58.0;
  @override
  Size get preferredSize => Size.fromHeight(_bar + (bottom == null ? 0 : bottom!.preferredSize.height + 6));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return AppBar(
      toolbarHeight: _bar,
      title: title,
      actions: actions == null ? null : [...actions!, const SizedBox(width: 6)],
      backgroundColor: Colors.transparent,
      foregroundColor: Colors.white,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      iconTheme: const IconThemeData(color: Colors.white),
      actionsIconTheme: const IconThemeData(color: Colors.white),
      titleTextStyle: t.textTheme.titleLarge?.copyWith(color: Colors.white, fontSize: 21),
      flexibleSpace: const DecoratedBox(
        decoration: BoxDecoration(gradient: ZkColors.grad, borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
        child: SizedBox.expand(),
      ),
      bottom: bottom == null
          ? null
          : PreferredSize(
              preferredSize: Size.fromHeight(bottom!.preferredSize.height + 6),
              child: Theme(
                data: t.copyWith(
                  tabBarTheme: t.tabBarTheme.copyWith(
                    labelColor: Colors.white,
                    unselectedLabelColor: Colors.white.withValues(alpha: .82),
                    indicatorColor: Colors.white,
                    indicatorSize: TabBarIndicatorSize.label,
                  ),
                ),
                child: Padding(padding: const EdgeInsets.only(bottom: 6, left: 6, right: 6), child: bottom!),
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------- lists

const kListPad = EdgeInsets.fromLTRB(12, 8, 12, 96);

/// Rounded tinted square with an icon.
class SoftIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const SoftIcon(this.icon, {super.key, this.color = ZkColors.orange, this.size = 44});
  @override
  Widget build(BuildContext context) {
    final color = ZkColors.tone(context, this.color);
    return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(size * .32)),
        child: Icon(icon, size: size * .52, color: color),
      );
  }
}

/// One record in a list: a white card. Takes the same main options as [ListTile].
class RowCard extends StatelessWidget {
  final Widget? leading, title, subtitle, trailing, footer;
  final VoidCallback? onTap, onLongPress;
  final bool dense;
  const RowCard({super.key, this.leading, this.title, this.subtitle, this.trailing, this.footer, this.onTap, this.onLongPress,
      this.dense = false});

  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final base = DefaultTextStyle.of(context).style;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: dense ? 3 : 5),
      child: Container(
        decoration: raisedBox(context, radius: 18),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: dense ? 10 : 13),
              child: LayoutBuilder(
                builder: (c, box) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    if (leading != null) ...[
                      IconTheme.merge(data: const IconThemeData(color: ZkColors.orange), child: leading!),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (title != null)
                          DefaultTextStyle(
                              style: base.copyWith(color: z.ink, fontSize: dense ? 14.5 : 15.5, fontWeight: FontWeight.w700),
                              maxLines: 2, overflow: TextOverflow.ellipsis, child: title!),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          DefaultTextStyle(
                              style: base.copyWith(color: z.sub, fontSize: 13.5), maxLines: 3, overflow: TextOverflow.ellipsis, child: subtitle!),
                        ],
                      ]),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 10),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: box.maxWidth * .42),
                        child: DefaultTextStyle(
                          style: base.copyWith(color: z.ink, fontSize: 14.5, fontWeight: FontWeight.w700),
                          child: FittedBox(fit: BoxFit.scaleDown, child: trailing!),
                        ),
                      ),
                    ],
                  ]),
                  if (footer != null) ...[const SizedBox(height: 10), footer!],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Scrolling list of cards: one column on phones, two on wide windows.
class CardList extends StatelessWidget {
  final int count;
  final Widget Function(BuildContext, int) builder;
  final Widget? header;
  const CardList({super.key, required this.count, required this.builder, this.header});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (c, box) {
          final cols = box.maxWidth >= 900 ? 2 : 1;
          final rows = (count / cols).ceil();
          final h = header == null ? 0 : 1;
          return ListView.builder(
            padding: kListPad,
            itemCount: rows + h,
            itemBuilder: (c, r) {
              if (r < h) return header!;
              final first = (r - h) * cols;
              if (cols == 1) return builder(c, first);
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var k = 0; k < cols; k++) ...[
                  if (k > 0) const SizedBox(width: 12),
                  Expanded(child: first + k < count ? builder(c, first + k) : const SizedBox.shrink()),
                ],
              ]);
            },
          );
        },
      );
}

/// One row of filters that scrolls sideways: value -> text already translated.
class FilterRow<T> extends StatelessWidget {
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onPick;
  const FilterRow({super.key, required this.options, required this.selected, required this.onPick});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return Container(
      width: double.infinity,
      alignment: AlignmentDirectional.centerStart,
      height: 48 + (L10n.isUrdu ? 4 : 0),
      child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Row(children: [
        for (final e in options.entries)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Semantics(
              button: true,
              selected: e.key == selected,
              child: Material(
                color: e.key == selected ? ZkColors.orange : z.card,
                shape: StadiumBorder(side: BorderSide(color: e.key == selected ? ZkColors.orange : z.fieldLine)),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => onPick(e.key),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Center(
                      widthFactor: 1,
                      child: Text(e.value,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: e.key == selected ? Colors.white : z.ink)),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
      ),
    );
  }
}

/// One big figure at the top of a list, e.g. the total customers owe.
class TotalBanner extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;
  const TotalBanner({super.key, required this.label, required this.value, required this.icon, this.color = ZkColors.orange});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final color = ZkColors.tone(context, this.color);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(color: color.withValues(alpha: .11), borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        Icon(icon, color: color, size: 26),
        const SizedBox(width: 12),
        Expanded(child: Text(label, style: TextStyle(color: z.ink, fontWeight: FontWeight.w600))),
        const SizedBox(width: 10),
        Text(value, style: TextStyle(color: z.ink, fontSize: 19, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

// ---------------------------------------------------------------- jobs

/// Icon for a job: from its service category, or guessed from what was written.
IconData jobIcon(Map<String, Object?> j) {
  final cat = j['category_name'] as String?;
  if (cat != null) return categoryIcon(serviceKey(cat));
  // The machine says more than the fault: a UPS that is "not charging" is still an electrician's job.
  for (final words in [j['equipment_name'], j['service_type'], j['reported_fault']]) {
    final guess = words == null ? null : guessService('$words', serviceKeys);
    if (guess != null) return categoryIcon(guess);
  }
  return categoryIcon(null);
}

/// 'AC Technician' -> 'cat-ac-technician', the same key the online services use.
String serviceKey(String nameEn) => 'cat-${nameEn.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}';

const serviceKeys = [
  'cat-ac-technician', 'cat-electrician', 'cat-plumber', 'cat-refrigerator-technician', 'cat-solar-technician', 'cat-auto-mechanic',
  'cat-motorcycle-mechanic', 'cat-carpenter', 'cat-painter', 'cat-welder', 'cat-mobile-repair', 'cat-computer-repair',
  'cat-cctv-technician', 'cat-home-appliance-repair', 'cat-generator-repair', 'cat-cleaning-services', 'cat-tailoring-services',
  'cat-water-filtration-services', 'cat-construction-services', 'cat-transport-services',
];

/// A job in a list: who, what, when, its status, and call / WhatsApp buttons.
class JobCard extends StatelessWidget {
  final Map<String, Object?> job;
  final String today;
  final VoidCallback onTap;
  const JobCard(this.job, {super.key, required this.today, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final j = job;
    final status = j['status'] as String?;
    final col = statusColor(status);
    final due = dueInfo(j, today);
    final phone = j['customer_phone'] as String?;
    final hasPhone = whatsappNumber(phone) != null;
    final what = [j['equipment_name'] ?? j['service_type'], j['reported_fault']]
        .whereType<String>().where((e) => e.isNotEmpty).join(' · ');
    final pr = j['priority'];
    return RowCard(
      onTap: onTap,
      leading: SoftIcon(jobIcon(j), color: col, size: 48),
      title: Text('${j['customer_name']}', maxLines: 1),
      subtitle: Text(what.isEmpty ? '${j['job_no']}' : what, maxLines: 2),
      trailing: Pill(label(jobStatusLabels, status), col),
      footer: Row(children: [
        Expanded(
          child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (due != null) Pill(due.$1, due.$2, icon: Icons.schedule_rounded),
            if (pr == 'urgent' || pr == 'high') Pill(tr(pr == 'urgent' ? 'Urgent' : 'High'), ZkColors.red, icon: Icons.priority_high_rounded),
            Text(['${j['job_no']}', if (j['technician_name'] != null) '${j['technician_name']}'].join(' · '),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: z.sub, fontSize: 12.5)),
          ]),
        ),
        if (hasPhone) ...[
          RoundAction(Icons.call_rounded, ZkColors.blue, tr('Call'), onTap: () => callPhone(context, phone)),
          const SizedBox(width: 8),
          RoundAction(Icons.chat_rounded, ZkColors.green, tr('WhatsApp'), onTap: () => chatWhatsApp(context, phone)),
        ],
      ]),
    );
  }
}

/// Where a job stands, as four steps.
class JobSteps extends StatelessWidget {
  final String status;
  const JobSteps(this.status, {super.key});

  static int indexOf(String s) => switch (s) {
        JobStatus.inProgress || JobStatus.waitingParts => 1,
        JobStatus.completed => 2,
        JobStatus.delivered => 3,
        _ => 0,
      };

  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final at = indexOf(status);
    final names = [tr('Booked'), tr('Working'), tr('Done'), tr('Handed over')];
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < 4; i++)
        Expanded(
          child: Column(children: [
            Row(children: [
              Expanded(child: Container(height: 3, color: i == 0 ? Colors.transparent : (i <= at ? ZkColors.green : z.fieldLine))),
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                    shape: BoxShape.circle, color: i < at || at == 3 ? ZkColors.green : i == at ? ZkColors.orange : z.fieldLine),
                child: i < at || at == 3
                    ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                    : Center(
                        child: Text('${i + 1}',
                            style: TextStyle(color: i == at ? Colors.white : z.sub, fontSize: 12.5, fontWeight: FontWeight.w800))),
              ),
              Expanded(child: Container(height: 3, color: i == 3 ? Colors.transparent : (i < at ? ZkColors.green : z.fieldLine))),
            ]),
            const SizedBox(height: 5),
            Text(names[i], textAlign: TextAlign.center, maxLines: 2,
                style: TextStyle(fontSize: 12, color: i == at ? z.ink : z.sub, fontWeight: i == at ? FontWeight.w800 : FontWeight.w600)),
          ]),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- forms

/// Common problems for a service, offered as one-tap choices in the job form. English; shown through tr().
const jobProblems = <String, List<String>>{
  'cat-ac-technician': ['Not cooling', 'Gas filling', 'General service', 'Water leaking', 'Installation'],
  'cat-refrigerator-technician': ['Not cooling', 'Gas filling', 'Compressor problem', 'Too much ice'],
  'cat-electrician': ['No electricity', 'Short circuit', 'New wiring', 'Fan problem', 'UPS problem', 'Switch or board change'],
  'cat-plumber': ['Tap leaking', 'Pipe leaking', 'Water motor problem', 'Drain blocked', 'Geyser problem', 'New fitting'],
  'cat-solar-technician': ['Low output', 'Inverter problem', 'Battery problem', 'Panel cleaning', 'Installation'],
  'cat-auto-mechanic': ['Not starting', 'Engine noise', 'Oil change', 'Brake problem', 'Overheating'],
  'cat-motorcycle-mechanic': ['Not starting', 'Tuning', 'Oil change', 'Brake problem', 'Puncture'],
  'cat-carpenter': ['Door repair', 'Lock change', 'Furniture repair', 'New furniture'],
  'cat-painter': ['Room painting', 'Full house painting', 'Polish'],
  'cat-welder': ['Gate repair', 'New gate', 'Grill work', 'Welding'],
  'cat-mobile-repair': ['Screen broken', 'Charging problem', 'Battery change', 'Software problem'],
  'cat-computer-repair': ['Not starting', 'Slow', 'Windows installation', 'Screen broken'],
  'cat-cctv-technician': ['Camera not working', 'New installation', 'Recording problem'],
  'cat-home-appliance-repair': ['Not starting', 'Makes noise', 'Water leaking', 'Not heating'],
  'cat-generator-repair': ['Not starting', 'Oil change', 'Low power', 'General service'],
  'cat-water-filtration-services': ['Filter change', 'Low water flow', 'New installation'],
};
const generalProblems = ['Not starting', 'Makes noise', 'General service', 'Installation', 'Repair'];

/// One of a few equal choices side by side, icon above the name.
class ChoiceTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const ChoiceTile(this.icon, this.label, {super.key, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? ZkColors.orange : z.field,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            height: 82,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: selected ? Colors.white : ZkColors.orange, size: 24),
              const SizedBox(height: 4),
              Text(label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: selected ? Colors.white : z.ink, fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Extra fields of a long form, folded until needed. They keep their values
/// and are still checked on save; a wrong amount inside opens the section.
class MoreFields extends StatefulWidget {
  final List<Widget> children;
  final bool startOpen;
  final List<FormFieldValidator<String>> checks;
  const MoreFields({super.key, required this.children, this.startOpen = false, this.checks = const []});
  @override
  State<MoreFields> createState() => _MoreFieldsState();
}

class _MoreFieldsState extends State<MoreFields> {
  late bool open = widget.startOpen;
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormField<String>(
        validator: (_) {
          if (widget.checks.any((c) => c(null) != null)) setState(() => open = true);
          return null;
        },
        builder: (_) => Material(
          color: z.field,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => open = !open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(children: [
                const Icon(Icons.tune_rounded, color: ZkColors.orange, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text(tr('More details (optional)'), style: const TextStyle(fontWeight: FontWeight.w700))),
                Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: z.sub),
              ]),
            ),
          ),
        ),
      ),
      Visibility(
        visible: open,
        maintainState: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final w in widget.children) Padding(padding: const EdgeInsets.only(top: 14), child: w),
        ]),
      ),
    ]);
  }
}
