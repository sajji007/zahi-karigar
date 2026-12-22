import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../l10n/strings.dart';
import '../services/invoice_service.dart';
import 'common.dart';

const lineKindLabels = {'service': 'Service / labour', 'part': 'Part', 'transport': 'Transport', 'other': 'Other'};

/// Editable list of invoice / quotation lines.
class LinesEditor extends StatefulWidget {
  final List<LineInput> lines;
  final VoidCallback onChanged;
  const LinesEditor({super.key, required this.lines, required this.onChanged});
  @override
  State<LinesEditor> createState() => _LinesEditorState();
}

class _LinesEditorState extends State<LinesEditor> {
  Future<void> _edit([int? index]) async {
    final l = await lineDialog(context, existing: index == null ? null : widget.lines[index]);
    if (l == null || !mounted) return;
    setState(() => index == null ? widget.lines.add(l) : widget.lines[index] = l);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => SectionCard(
        title: tr('Items'),
        trailing: FilledButton.tonalIcon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: Text(tr('Add line'))),
        children: [
          if (widget.lines.isEmpty) Text(tr('No lines yet. Add the work done and parts used.')),
          for (var i = 0; i < widget.lines.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(widget.lines[i].description),
              subtitle: Text('${label(lineKindLabels, widget.lines[i].kind)} · ${Qty.format(widget.lines[i].qtyMilli)} × ${money(widget.lines[i].unitPriceMinor)}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(money(widget.lines[i].total), style: const TextStyle(fontWeight: FontWeight.bold)),
                IconButton(
                    tooltip: tr('Remove'),
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      setState(() => widget.lines.removeAt(i));
                      widget.onChanged();
                    }),
              ]),
              onTap: () => _edit(i),
            ),
        ],
      );
}

Future<LineInput?> lineDialog(BuildContext context, {LineInput? existing}) async {
  var kind = existing?.kind ?? 'service';
  String? itemId = existing?.itemId;
  final desc = TextEditingController(text: existing?.description);
  final qty = TextEditingController(text: existing == null ? '1' : Qty.format(existing.qtyMilli));
  final price = TextEditingController(text: existing == null ? '' : Money.toInput(existing.unitPriceMinor));
  final key = GlobalKey<FormState>();
  return showDialog<LineInput>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: Text(tr('Line')),
        content: SizedBox(
          width: 460,
          child: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                dropdown<String>(
                    label: tr('Type'),
                    value: kind,
                    items: {for (final k in LineInput.kinds) k: label(lineKindLabels, k)},
                    onChanged: (v) => setS(() => kind = v!)),
                const Gap(),
                if (kind == 'part')
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.inventory_2),
                      label: Text(itemId == null ? tr('Pick from stock (optional)') : tr('Change stock item')),
                      onPressed: () async {
                        final it = await pickItem(c);
                        if (it != null) {
                          setS(() {
                            itemId = it['id'] as String;
                            desc.text = it['name'] as String;
                            price.text = Money.toInput(it['sale_price_minor'] as int);
                          });
                        }
                      },
                    ),
                  ),
                textField(desc, tr('Description'), required: true),
                const Gap(),
                Row(children: [
                  Expanded(child: QtyField(controller: qty, label: tr('Quantity'))),
                  const Gap(),
                  Expanded(child: MoneyField(controller: price, label: tr('Rate'), required: true)),
                ]),
                if (itemId != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('Stock will be reduced when the invoice is saved.'))),
              ]),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () {
              if (!key.currentState!.validate()) return;
              Navigator.pop(
                  c,
                  LineInput(
                      kind: kind,
                      description: desc.text.trim(),
                      qtyMilli: Qty.parse(qty.text),
                      unitPriceMinor: Money.parse(price.text),
                      itemId: kind == 'part' ? itemId : null,
                      jobPartId: existing?.jobPartId,
                      unitCostMinor: existing?.unitCostMinor ?? 0,
                      warrantyDays: existing?.warrantyDays ?? 0));
            },
            child: Text(tr('OK')),
          ),
        ],
      ),
    ),
  );
}

/// Stock item picker with search and barcode entry.
Future<Map<String, Object?>?> pickItem(BuildContext context) {
  final s = svc(context);
  return showDialog<Map<String, Object?>>(
    context: context,
    builder: (c) {
      var q = '';
      return StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: Text(tr('Choose item')),
          content: SizedBox(
            width: 520,
            height: 460,
            child: Column(children: [
              TextField(
                autofocus: true,
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('Name, SKU or barcode')),
                onChanged: (v) => setS(() => q = v),
                onSubmitted: (v) async {
                  final hit = await s.inventory.byBarcode(v.trim());
                  if (hit != null && c.mounted) Navigator.pop(c, hit);
                },
              ),
              Expanded(
                child: AsyncView<List<Map<String, Object?>>>(
                  reloadToken: q,
                  load: () => s.inventory.list(query: q),
                  builder: (c2, rows) => rows.isEmpty
                      ? EmptyState(tr('No items found'))
                      : ListView(children: [
                          for (final r in rows)
                            ListTile(
                              title: Text(r['name'] as String),
                              subtitle: Text('${r['sku'] ?? ''} · ${tr('In stock')}: ${Qty.format(r['qty_milli'] as int)} ${r['unit']}'),
                              trailing: Text(money(r['sale_price_minor'] as int)),
                              onTap: () => Navigator.pop(c, r),
                            ),
                        ]),
                ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel')))],
        ),
      );
    },
  );
}

/// Totals block shared by invoice and quotation forms.
class TotalsView extends StatelessWidget {
  final Totals totals;
  const TotalsView(this.totals, {super.key});
  @override
  Widget build(BuildContext context) => SectionCard(children: [
        KV(tr('Subtotal'), money(totals.subtotal)),
        if (totals.discount > 0) KV(tr('Discount'), '- ${money(totals.discount)}'),
        if (totals.tax > 0) KV(tr('Tax'), money(totals.tax)),
        KV(tr('Total'), money(totals.total), bold: true),
      ]);
}
