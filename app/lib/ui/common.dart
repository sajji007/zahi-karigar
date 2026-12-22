import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/clock.dart';
import '../core/errors.dart';
import '../core/money.dart';
import '../l10n/strings.dart';
import '../services/services.dart';
import 'app_state.dart';
import 'kit.dart';
import 'theme.dart';

AppState appOf(BuildContext c) => c.read<AppState>();
Services svc(BuildContext c) => c.read<AppState>().s;

String errorText(Object e) {
  if (e is PermissionDenied) return tr('You do not have permission for this.');
  if (e is ReadOnlyModeException) return '${tr('Read-only mode')}: ${tr(e.message)}';
  if (e is BusinessException) return tr(e.message);
  if (e is FormatException) return tr('Please check the number you typed.');
  return '${tr('Something went wrong')}: $e';
}

void toast(BuildContext context, String msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(
      content: Text(msg), backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      duration: Duration(seconds: error ? 6 : 3)));
}

/// Runs an action and shows a friendly message on failure. Returns null when
/// it failed.
Future<T?> guard<T>(BuildContext context, Future<T> Function() action, {String? success}) async {
  try {
    final r = await action();
    if (success != null && context.mounted) toast(context, success);
    return r;
  } catch (e) {
    if (context.mounted) toast(context, errorText(e), error: true);
    return null;
  }
}

Future<bool> confirm(BuildContext context, String message, {String? title, String? ok, bool danger = false}) async {
  final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
            title: Text(title ?? tr('Please confirm')),
            content: Text(message),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
              FilledButton(
                  style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error) : null,
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(ok ?? tr('Yes'))),
            ],
          ));
  return r ?? false;
}

Future<String?> askText(BuildContext context, String title,
    {String? hint, String initial = '', bool required = true, int maxLines = 1, TextInputType? keyboard}) async {
  final ctl = TextEditingController(text: initial);
  final key = GlobalKey<FormState>();
  final r = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
            title: Text(title),
            content: Form(
              key: key,
              child: TextFormField(
                controller: ctl, autofocus: true, maxLines: maxLines, keyboardType: keyboard,
                decoration: InputDecoration(hintText: hint),
                validator: (v) => required && (v == null || v.trim().isEmpty) ? tr('Required') : null,
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
              FilledButton(onPressed: () => key.currentState!.validate() ? Navigator.pop(c, ctl.text.trim()) : null, child: Text(tr('OK'))),
            ],
          ));
  return r;
}

Future<String?> pickDateKey(BuildContext context, {String? initial}) async {
  final init = initial != null ? parseDateKey(initial) : DateTime.now();
  final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(2015), lastDate: DateTime(2040));
  return d == null ? null : Clock.dateKey(d);
}

String money(int? paisa) => paisa == null ? '-' : Money.format(paisa);

/// Pakistani money input: "1,250" or "1250.50".
class MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool required;
  final bool allowZero;
  final ValueChanged<String>? onChanged;
  const MoneyField({super.key, required this.controller, required this.label, this.required = false, this.allowZero = true, this.onChanged});

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, prefixText: 'Rs '),
        onChanged: onChanged,
        validator: (v) {
          if ((v ?? '').trim().isEmpty) return required ? tr('Required') : null;
          final p = Money.tryParse(v!);
          if (p == null) return tr('Enter a valid amount');
          if (p < 0) return tr('Amount cannot be negative');
          if (!allowZero && p == 0) return tr('Amount must be more than zero');
          return null;
        },
      );
}

class QtyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  const QtyField({super.key, required this.controller, required this.label});
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        validator: (v) {
          try {
            if (Qty.parse(v ?? '') <= 0) return tr('Quantity must be more than zero');
          } catch (_) {
            return tr('Enter a valid quantity');
          }
          return null;
        },
      );
}

class Gap extends StatelessWidget {
  final double size;
  const Gap([this.size = 12, Key? key]) : super(key: key);
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size);
}

/// Loads data and rebuilds; call [AsyncViewState.reload] via a key or pass a
/// changing [reloadToken].
class AsyncView<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;
  final Object? reloadToken;
  const AsyncView({super.key, required this.load, required this.builder, this.reloadToken});
  @override
  State<AsyncView<T>> createState() => AsyncViewState<T>();
}

class AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _f;
  @override
  void initState() {
    super.initState();
    _f = widget.load();
  }

  @override
  void didUpdateWidget(covariant AsyncView<T> old) {
    super.didUpdateWidget(old);
    if (old.reloadToken != widget.reloadToken) _f = widget.load();
  }

  void reload() => setState(() => _f = widget.load());

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _f,
        builder: (c, s) {
          if (s.hasError) {
            return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(errorText(s.error!), textAlign: TextAlign.center)));
          }
          if (!s.hasData) return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
          return widget.builder(c, s.data as T);
        },
      );
}

class EmptyState extends StatelessWidget {
  final String text;
  final IconData icon;
  final Widget? action;
  const EmptyState(this.text, {super.key, this.icon = Icons.inbox_outlined, this.action});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 92, height: 92,
              decoration: BoxDecoration(color: ZkColors.orange.withValues(alpha: .10), shape: BoxShape.circle),
              child: Icon(icon, size: 44, color: ZkColors.orange)),
            const Gap(),
            Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            if (action != null) ...[const Gap(), action!],
          ]),
        ),
      );
}

/// A scrolling detail page. On wide windows the content stays in a readable column.
class PageList extends StatelessWidget {
  final List<Widget> children;
  const PageList({super.key, required this.children});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (c, box) => ListView(
            padding: EdgeInsets.symmetric(horizontal: box.maxWidth > 944 ? (box.maxWidth - 920) / 2 : 12, vertical: 12), children: children),
      );
}

class SectionCard extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final Widget? trailing;
  const SectionCard({super.key, this.title, required this.children, this.trailing});
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(child: Text(title!, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold))),
                  ?trailing,
                ]),
              ),
            ...children,
          ]),
        ),
      );
}

class KV extends StatelessWidget {
  final String k;
  final String? v;
  final bool bold;
  const KV(this.k, this.v, {super.key, this.bold = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 140, child: Text(k, style: TextStyle(color: ZkColors.of(context).sub, fontSize: 14))),
          const SizedBox(width: 10),
          Expanded(child: Text(v == null || v!.isEmpty ? '-' : v!, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600))),
        ]),
      );
}

/// A detail row, or nothing when there is no value, so pages show only what was filled in.
Widget kvIf(String k, String? v, {bool bold = false}) => v == null || v.trim().isEmpty ? const SizedBox.shrink() : KV(k, v, bold: bold);

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  final VoidCallback? onTap;
  const StatTile({super.key, required this.label, required this.value, required this.icon, this.color, this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(15),
                gradient: LinearGradient(
                    colors: [Color.lerp(c, Colors.white, .35)!, c], begin: Alignment.topLeft, end: Alignment.bottomRight),
                boxShadow: [BoxShadow(color: c.withValues(alpha: .35), offset: const Offset(0, 6), blurRadius: 10)],
              ),
              child: Icon(icon, color: Colors.white, size: 24),
            ),
            const Gap(),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                ),
                Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  final String text;
  final Color? color;
  const StatusChip(this.text, {super.key, this.color});
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: c, fontSize: 13, fontWeight: FontWeight.w600)),
    );
  }
}

Color statusColor(String? s) => switch (s) {
      'completed' || 'delivered' || 'paid' || 'approved' || 'active' => ZkColors.green2,
      'cancelled' || 'void' || 'rejected' || 'expired' => ZkColors.red,
      'waiting_parts' || 'approval_pending' || 'quotation_pending' || 'partially_paid' || 'sent' => ZkColors.amber2,
      _ => ZkColors.blue,
    };

class SearchBox extends StatelessWidget {
  final ValueChanged<String> onChanged;
  final String hint;
  final bool autofocus;
  const SearchBox({super.key, required this.onChanged, required this.hint, this.autofocus = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: TextField(
          autofocus: autofocus,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: hint, isDense: true, fillColor: ZkColors.of(context).card,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13)),
          onChanged: onChanged,
        ),
      );
}

/// Shows a full-screen page on phones and a dialog-sized page on desktop.
Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

/// Standard form page with a Save button.
class FormPage extends StatefulWidget {
  final String title;
  final List<Widget> Function(BuildContext) fields;
  final Future<bool> Function() onSave;
  const FormPage({super.key, required this.title, required this.fields, required this.onSave});
  @override
  State<FormPage> createState() => _FormPageState();
}

class _FormPageState extends State<FormPage> {
  final _key = GlobalKey<FormState>();
  bool _busy = false;
  Future<void> _save() async {
    if (!_key.currentState!.validate()) {
      toast(context, tr('Please check the fields marked in red.'), error: true);
      return;
    }
    setState(() => _busy = true);
    final ok = await widget.onSave();
    if (mounted) setState(() => _busy = false);
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => GradPage(
        title: widget.title,
        bottom: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            // heightFactor keeps the bar as tall as the button; without it the bar fills the page and hides the fields.
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: GradButton(tr('Save'), icon: Icons.check_rounded, busy: _busy, onPressed: _busy ? null : _save),
              ),
            ),
          ),
        ),
        body: Form(
          key: _key,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(padding: const EdgeInsets.fromLTRB(14, 16, 14, 16), children: [
                Raised(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final f in widget.fields(context)) Padding(padding: const EdgeInsets.only(bottom: 14), child: f),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

Widget dropdown<T>({required String label, required T? value, required Map<T, String> items, required ValueChanged<T?> onChanged,
        bool required = false}) =>
    DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
      onChanged: onChanged,
      validator: required ? (v) => v == null ? tr('Required') : null : null,
    );

Widget textField(TextEditingController c, String label,
        {bool required = false, int maxLines = 1, TextInputType? keyboard, String? hint, String? Function(String?)? validator}) =>
    TextFormField(
      controller: c, maxLines: maxLines, keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, hintText: hint),
      validator: validator ?? (required ? (v) => (v == null || v.trim().isEmpty) ? tr('Required') : null : null),
    );

int moneyOf(TextEditingController c) => Money.tryParse(c.text) ?? 0;

/// Right-hand column of a list row (amount + status). Shrinks to fit the
/// row instead of overflowing when the text is large (Urdu, big fonts).
class TrailingInfo extends StatelessWidget {
  final List<Widget> children;
  const TrailingInfo(this.children, {super.key});
  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: children),
      );
}
