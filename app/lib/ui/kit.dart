// Shared pieces of the "Bazaar" design: glossy 3D icon tiles, gradient
// buttons and headers, floating white cards, rounded fields and the bottom bar.
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../l10n/strings.dart';
import 'theme.dart';

BoxDecoration raisedBox(BuildContext c, {double radius = 22, Color? color}) {
  final z = ZkColors.of(c);
  return BoxDecoration(
    color: color ?? z.card,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: z.dark ? null : const [BoxShadow(color: Color(0x121C2033), offset: Offset(0, 5), blurRadius: 16)],
    border: z.dark ? Border.all(color: z.line) : null,
  );
}

/// A white floating card.
class Raised extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? color;
  const Raised({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 22, this.onTap, this.color});
  @override
  Widget build(BuildContext context) => Container(
        decoration: raisedBox(context, radius: radius, color: color),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

/// Glossy gradient square with a white icon, like an app icon.
class Tile3D extends StatelessWidget {
  final IconData icon;
  final List<Color> colors;
  final double size;
  const Tile3D(this.icon, this.colors, {super.key, this.size = 56});
  @override
  Widget build(BuildContext context) {
    final s = size;
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(s * .32),
        gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: colors.last.withValues(alpha: .40), offset: Offset(0, s * .13), blurRadius: s * .24)],
      ),
      child: Stack(children: [
        Positioned(
          left: s * .1,
          right: s * .1,
          top: s * .05,
          child: Container(
            height: s * .38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(s * .3),
              gradient: LinearGradient(
                  colors: [Colors.white.withValues(alpha: .28), Colors.white.withValues(alpha: 0)],
                  begin: Alignment.topCenter, end: Alignment.bottomCenter),
            ),
          ),
        ),
        Center(
            child: Icon(icon, size: s * .5, color: Colors.white,
                shadows: [Shadow(color: colors.last, offset: const Offset(0, 2), blurRadius: 4)])),
      ]),
    );
  }
}

/// Orange-to-pink pill button with a glossy top.
class GradButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final double height;
  final List<Color>? colors;
  const GradButton(this.label, {super.key, this.icon, this.onPressed, this.busy = false, this.height = 56, this.colors});
  @override
  Widget build(BuildContext context) {
    final on = onPressed != null && !busy;
    final g = colors ?? const [Color(0xFFFF8A00), Color(0xFFF4511E)];
    return Semantics(
      button: true,
      enabled: on,
      label: label,
      child: Opacity(
        opacity: on || busy ? 1 : .45,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: g, begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(height / 2),
            boxShadow: on ? [BoxShadow(color: g.last.withValues(alpha: .40), offset: const Offset(0, 8), blurRadius: 18)] : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(height / 2),
              onTap: on ? onPressed : null,
              child: Stack(children: [
                Positioned(
                  left: 18,
                  right: 18,
                  top: 4,
                  child: Container(
                    height: height * .4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(height),
                      gradient: LinearGradient(
                          colors: [Colors.white.withValues(alpha: .16), Colors.white.withValues(alpha: 0)],
                          begin: Alignment.topCenter, end: Alignment.bottomCenter),
                    ),
                  ),
                ),
                Center(
                  child: busy
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (icon != null) ...[Icon(icon, color: Colors.white, size: 22), const SizedBox(width: 8)],
                            Flexible(
                              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                            ),
                          ]),
                        ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _bubble(double s, double o) =>
    Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: o)));

/// Gradient header with soft white bubbles and a rounded bottom.
class GradHeader extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool curve;
  final List<Color>? colors;
  const GradHeader({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 24), this.curve = true, this.colors});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: colors == null
              ? ZkColors.grad
              : LinearGradient(colors: colors!, begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: curve ? const BorderRadius.vertical(bottom: Radius.circular(32)) : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          PositionedDirectional(end: -40, top: -30, child: _bubble(170, .13)),
          PositionedDirectional(start: -30, bottom: -50, child: _bubble(140, .10)),
          SafeArea(bottom: false, child: Padding(padding: padding, child: child)),
        ]),
      );
}

/// A page with a gradient title header: back button, title, optional subtitle and actions.
class GradPage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final Widget? bottom;
  final Widget? floating;
  final Widget? headerExtra;
  final VoidCallback? onBack;
  const GradPage({super.key, required this.title, this.subtitle, required this.body, this.actions = const [], this.bottom,
      this.floating, this.headerExtra, this.onBack});
  @override
  Widget build(BuildContext context) {
    final canPop = onBack != null || Navigator.of(context).canPop();
    return Scaffold(
      body: Column(children: [
        GradHeader(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (canPop)
                IconButton(
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    onPressed: onBack ?? () => Navigator.maybePop(context),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white))
              else
                const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
                  if (subtitle != null)
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: .88), fontSize: 13.5, fontWeight: FontWeight.w600)),
                ]),
              ),
              ...actions.map((a) => IconTheme(data: const IconThemeData(color: Colors.white), child: a)),
            ]),
            if (headerExtra != null) Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 0), child: headerExtra!),
          ]),
        ),
        Expanded(child: body),
      ]),
      bottomNavigationBar: bottom,
      floatingActionButton: floating,
    );
  }
}

/// A form field with its label above it, a coloured icon and a rounded grey box.
class ZkField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData? icon;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboard;
  final int maxLines;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final Widget? suffix;
  final String? prefixText;
  final bool autofocus;
  final Iterable<String>? autofill;
  final TextInputAction? action;
  const ZkField(this.controller, this.label,
      {super.key, this.icon, this.hint, this.obscure = false, this.keyboard, this.maxLines = 1, this.validator, this.onSubmitted,
      this.onChanged, this.suffix, this.prefixText, this.autofocus = false, this.autofill, this.action});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 6, bottom: 6),
        child: Text(label, style: TextStyle(color: z.sub, fontSize: 13.5, fontWeight: FontWeight.w700)),
      ),
      TextFormField(
        controller: controller,
        obscureText: obscure,
        keyboardType: keyboard,
        maxLines: obscure ? 1 : maxLines,
        validator: validator,
        onFieldSubmitted: onSubmitted,
        onChanged: onChanged,
        autofocus: autofocus,
        autofillHints: autofill,
        textInputAction: action,
        style: TextStyle(color: z.ink, fontWeight: FontWeight.w600, fontSize: 16),
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: icon == null ? null : Icon(icon),
          prefixText: prefixText,
          suffixIcon: suffix,
        ),
      ),
    ]);
  }
}

/// Password field with a show/hide eye.
class ZkPasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final IconData icon;
  final TextInputType? keyboard;
  const ZkPasswordField(this.controller, this.label,
      {super.key, this.validator, this.onSubmitted, this.autofocus = false, this.icon = Icons.lock_rounded, this.keyboard});
  @override
  State<ZkPasswordField> createState() => _ZkPasswordFieldState();
}

class _ZkPasswordFieldState extends State<ZkPasswordField> {
  bool hide = true;
  @override
  Widget build(BuildContext context) => ZkField(widget.controller, widget.label,
      icon: widget.icon, obscure: hide, validator: widget.validator, onSubmitted: widget.onSubmitted, autofocus: widget.autofocus,
      keyboard: widget.keyboard ?? TextInputType.visiblePassword,
      autofill: const [AutofillHints.password],
      suffix: IconButton(
          tooltip: hide ? tr('Show') : tr('Hide'),
          onPressed: () => setState(() => hide = !hide),
          icon: Icon(hide ? Icons.visibility_rounded : Icons.visibility_off_rounded)));
}

/// A 3D tile with its name under it (dashboard and "More" grids).
class ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final List<Color> colors;
  final VoidCallback? onTap;
  final int badge;
  final double size;
  const ActionTile(this.icon, this.label, this.colors, {super.key, this.onTap, this.badge = 0, this.size = 56});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            Tile3D(icon, colors, size: size),
            if (badge > 0)
              PositionedDirectional(end: -6, top: -6, child: CountBadge(badge)),
          ]),
          const SizedBox(height: 8),
          Text(label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: z.ink, fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.15)),
        ]),
      ),
    );
  }
}

class CountBadge extends StatelessWidget {
  final int n;
  const CountBadge(this.n, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
            color: ZkColors.pink, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 2)),
        child: Center(
            child: Text(n > 99 ? '99+' : '$n', style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800))),
      );
}

/// Small coloured label, e.g. a status.
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill(this.text, this.color, {super.key, this.icon});
  @override
  Widget build(BuildContext context) {
    final color = ZkColors.tone(context, this.color);
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Flexible(
              child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w800))),
        ]),
      );
  }
}

/// Round avatar with initials on a gradient.
class Initials extends StatelessWidget {
  final String name;
  final double size;
  final List<Color>? colors;
  const Initials(this.name, {super.key, this.size = 52, this.colors});
  static String of(String n) {
    final parts = n.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return parts.take(2).map((p) => p.characters.first.toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final g = colors ?? ZkColors.tile(name.hashCode.abs());
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: g, begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: g.last.withValues(alpha: .35), offset: const Offset(0, 6), blurRadius: 12)],
      ),
      child: Center(
          child: Text(of(name), style: TextStyle(color: Colors.white, fontSize: size * .36, fontWeight: FontWeight.w800))),
    );
  }
}

class Stars extends StatelessWidget {
  final double rating;
  final double size;
  const Stars(this.rating, {super.key, this.size = 16});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          Icon(rating >= i ? Icons.star_rounded : rating >= i - .5 ? Icons.star_half_rounded : Icons.star_outline_rounded,
              size: size, color: ZkColors.amber),
      ]);
}

/// A heading for a group on a page, with an optional action on the other side.
class SectionTitle extends StatelessWidget {
  final String text;
  final String? action;
  final VoidCallback? onAction;
  const SectionTitle(this.text, {super.key, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

/// One choice in a row of selectable chips.
class ChoiceBox extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback onTap;
  const ChoiceBox(this.label, {super.key, required this.selected, required this.onTap, this.icon});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    return Material(
      color: selected ? null : z.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: selected ? ZkColors.grad : null,
            borderRadius: BorderRadius.circular(16),
            border: selected ? null : Border.all(color: z.fieldLine),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 18, color: selected ? Colors.white : ZkColors.orange), const SizedBox(width: 6)],
            Flexible(
                child: Text(label,
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: selected ? Colors.white : z.ink, fontWeight: FontWeight.w700))),
          ]),
        ),
      ),
    );
  }
}

class NavEntry {
  final IconData icon;
  final String label;
  final int badge;
  const NavEntry(this.icon, this.label, {this.badge = 0});
}

/// Floating white bottom bar. When [onPlus] is set, a round gradient "+"
/// button sits in the middle.
class ZkBottomNav extends StatelessWidget {
  final List<NavEntry> items;
  final int current;
  final ValueChanged<int> onTap;
  final VoidCallback? onPlus;
  final String plusLabel;
  const ZkBottomNav({super.key, required this.items, required this.current, required this.onTap, this.onPlus, this.plusLabel = '+'});
  @override
  Widget build(BuildContext context) {
    final z = ZkColors.of(context);
    final half = onPlus == null ? items.length : (items.length / 2).ceil();
    Widget item(int i) {
      final it = items[i];
      final on = i == current;
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => onTap(i),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Stack(clipBehavior: Clip.none, children: [
                Icon(it.icon, color: on ? ZkColors.orange : z.sub.withValues(alpha: .8), size: 26),
                if (it.badge > 0) PositionedDirectional(end: -10, top: -6, child: CountBadge(it.badge)),
              ]),
              const SizedBox(height: 3),
              Text(it.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: on ? ZkColors.orange : z.sub, fontWeight: on ? FontWeight.w800 : FontWeight.w600)),
            ]),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: SizedBox(
        height: onPlus == null ? 84 : 96,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            height: 68,
            child: Container(
              decoration: raisedBox(context, radius: 26),
              child: Row(children: [
                for (var i = 0; i < half; i++) item(i),
                if (onPlus != null) const SizedBox(width: 72),
                for (var i = half; i < items.length; i++) item(i),
              ]),
            ),
          ),
          if (onPlus != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 40,
              child: Center(
                child: Tooltip(
                  message: plusLabel,
                  child: Semantics(
                    button: true,
                    label: plusLabel,
                    child: GestureDetector(
                      onTap: onPlus,
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: ZkColors.grad,
                          border: Border.all(color: z.card, width: 5),
                          boxShadow: [BoxShadow(color: const Color(0xFFF4511E).withValues(alpha: .4), offset: const Offset(0, 8), blurRadius: 16)],
                        ),
                        child: const Icon(Icons.add_rounded, color: Colors.white, size: 34),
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

/// Status of an online request: English text and colour.
(String, Color) requestStatus(String? s) => switch (s) {
      'requested' => (tr('Waiting for answer'), ZkColors.amber),
      'quoted' => (tr('Rate sent'), ZkColors.blue),
      'confirmed' => (tr('Rate agreed'), ZkColors.green),
      'in_progress' => (tr('Work started'), ZkColors.orange),
      'completed' => (tr('Completed'), ZkColors.green),
      'cancelled' => (tr('Cancelled'), ZkColors.red),
      'rejected' => (tr('Declined'), ZkColors.red),
      'expired' => (tr('Expired'), const Color(0xFF7A8099)),
      _ => (s ?? '-', const Color(0xFF7A8099)),
    };

// ---------------------------------------------------------------- quick messages and complaints

/// Ready messages a customer can send with one tap.
const customerQuickReplies = ['When will you come?', 'I am at home now', 'Please call me', 'Please send your rate', 'Thank you'];

/// Ready messages a karigar can send with one tap.
const karigarQuickReplies = ['I am on my way', 'I can come today', 'Please share the exact address', 'The work is done', 'Thank you'];

/// One-tap message buttons above the chat box. [onPick] gets the text in the app's language.
class QuickReplies extends StatelessWidget {
  final List<String> texts;
  final ValueChanged<String> onPick;
  const QuickReplies(this.texts, {super.key, required this.onPick});
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final t in texts)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ActionChip(
                avatar: const Icon(Icons.bolt_rounded, size: 18, color: ZkColors.orange),
                label: Text(tr(t)),
                onPressed: () => onPick(tr(t)),
              ),
            ),
        ]),
      );
}

/// Reasons a customer can pick for a complaint.
const complaintReasons = [
  'The karigar did not come',
  'Asked for more money than agreed',
  'The work was not done properly',
  'Rude behaviour',
  'Something else',
];

/// Asks for a complaint: one tap on a reason, and a few words if they want. Null when cancelled.
Future<String?> askComplaint(BuildContext context) {
  String? reason;
  final more = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(18, 8, 18, 18 + MediaQuery.viewInsetsOf(c).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Tile3D(Icons.flag_rounded, ZkColors.tile(4), size: 44),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('What went wrong?'), style: Theme.of(c).textTheme.titleMedium)),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in complaintReasons) ChoiceBox(tr(r), selected: reason == r, onTap: () => set(() => reason = r)),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: more,
              maxLines: 3,
              decoration: InputDecoration(hintText: tr('A few words (optional)'), prefixIcon: const Icon(Icons.edit_note_rounded)),
            ),
            const SizedBox(height: 8),
            Text(tr('Only the Zahi Karigar team reads this. They will look into it.'), style: TextStyle(color: ZkColors.of(c).sub, fontSize: 12.5)),
            const SizedBox(height: 14),
            GradButton(tr('Send complaint'), icon: Icons.send_rounded, onPressed: () {
              if (reason == null && more.text.trim().length < 5) return;
              final text = [if (reason != null) tr(reason!), if (more.text.trim().isNotEmpty) more.text.trim()].join(': ');
              Navigator.pop(c, text);
            }),
          ]),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------- fee plan

/// The marketplace fee plan in plain words, from the server's `fees`.
String feePlanText(Map? f) {
  if (f == null) return '';
  final freeJobs = (f['free_jobs'] as num?)?.toInt() ?? 0;
  final bp = (f['commission_bp'] as num?)?.toInt() ?? 0;
  final fixed = (f['commission_fixed_minor'] as num?)?.toInt() ?? 0;
  final fixedMode = f['commission_mode'] == 'fixed';
  final free = freeJobs > 0 ? '${tr('First {n} jobs are free').replaceAll('{n}', '$freeJobs')}. ' : '';
  if (fixedMode && fixed > 0) return '$free${tr('After that, {x} per completed job.').replaceAll('{x}', Money.format(fixed))}';
  if (!fixedMode && bp > 0) {
    final pct = bp % 100 == 0 ? '${bp ~/ 100}' : (bp / 100).toStringAsFixed(1);
    return '$free${tr('After that, {x}% of each completed bill.').replaceAll('{x}', pct)}';
  }
  return tr('Joining is free and there is no commission right now.');
}

/// A card that shows the fee plan, so a karigar knows the cost before joining.
class FeePlanCard extends StatelessWidget {
  final Map? fees;
  const FeePlanCard(this.fees, {super.key});
  @override
  Widget build(BuildContext context) => Raised(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Tile3D(Icons.payments_rounded, ZkColors.tile(2), size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Zahi Karigar fee'), style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(feePlanText(fees), style: TextStyle(color: ZkColors.of(context).sub)),
            ]),
          ),
        ]),
      );
}
