import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/inventory_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';
import '../doc_actions.dart';

const moveTypeLabels = {
  'opening': 'Opening stock', 'purchase': 'Purchase', 'purchase_return': 'Returned to supplier', 'job_issue': 'Used on job',
  'job_return': 'Returned from job', 'sale': 'Sold', 'customer_return': 'Customer return', 'adjust_in': 'Adjustment (added)',
  'adjust_out': 'Adjustment (removed)', 'damaged': 'Damaged',
};

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});
  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  String q = '';
  bool lowOnly = false;
  int token = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Stock')), actions: [
        IconButton(
          tooltip: tr('Export CSV'),
          icon: const Icon(Icons.table_view),
          onPressed: () async {
            final rows = await s.inventory.list(includeInactive: true);
            if (!context.mounted) return;
            await exportTextFile(context, 'Stock.csv', [
              'SKU,Barcode,Name,Unit,Qty,Min qty,Sale price${app.can(Perm.viewCostPrices) ? ',Average cost' : ''}',
              for (final r in rows)
                '"${r['sku'] ?? ''}","${r['barcode'] ?? ''}","${(r['name'] as String).replaceAll('"', "'")}",${r['unit']},${Qty.format(r['qty_milli'] as int)},'
                    '${Qty.format(r['min_qty_milli'] as int)},${Money.toInput(r['sale_price_minor'] as int)}'
                    '${app.can(Perm.viewCostPrices) ? ',${Money.toInput((r['avg_cost_minor'] as int?) ?? 0)}' : ''}',
            ].join('\n'));
          },
        ),
      ]),
      floatingActionButton: app.can(Perm.inventoryManage) && !app.readOnly
          ? FloatingActionButton.extended(
              onPressed: () async {
                await itemForm(context);
                if (mounted) setState(() => token++);
              },
              icon: const Icon(Icons.add),
              label: Text(tr('New item')))
          : null,
      body: Column(children: [
        SearchBox(hint: tr('Search name, SKU or scan barcode'), onChanged: (v) => setState(() => q = v)),
        FilterRow<bool>(
          options: {false: tr('All'), true: tr('Low stock')},
          selected: lowOnly,
          onPick: (v) => setState(() => lowOnly = v),
        ),
        if (app.can(Perm.viewCostPrices))
          AsyncView<int>(
            reloadToken: token,
            load: s.inventory.valuation,
            builder: (c, v) => Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: TotalBanner(label: tr('Stock value (at cost)'), value: money(v), icon: Icons.inventory_2_rounded, color: ZkColors.blue)),
          ),
        Expanded(
          child: AsyncView<List<Map<String, Object?>>>(
            reloadToken: '$q|$lowOnly|$token',
            load: () => s.inventory.list(query: q, lowOnly: lowOnly),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No items'), icon: Icons.inventory_2_outlined)
                : CardList(count: rows.length, builder: (c, i) {
                      final r = rows[i];
                      final low = (r['min_qty_milli'] as int) > 0 && (r['qty_milli'] as int) <= (r['min_qty_milli'] as int);
                      final out = (r['qty_milli'] as int) <= 0;
                      final col = out ? ZkColors.red : low ? ZkColors.amber2 : ZkColors.green2;
                      return RowCard(
                        leading: SoftIcon(Icons.inventory_2_rounded, color: col),
                        title: Text(r['name'] as String),
                        subtitle: Text('${tr('Sale price')} ${money(r['sale_price_minor'] as int)}\n${r['sku'] ?? ''}'),
                        trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(ltr('${Qty.format(r['qty_milli'] as int)} ${r['unit']}'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                          if (out || low) ...[const Gap(4), Pill(out ? tr('Out of stock') : tr('Low stock'), col)],
                        ]),
                        onTap: () async {
                          await openPage(context, ItemDetail(id: r['id'] as String));
                          if (mounted) setState(() => token++);
                        },
                      );
                    },
                  ),
          ),
        ),
      ]),
    );
  }
}

Future<void> itemForm(BuildContext context, {Map<String, Object?>? existing}) async {
  final s = svc(context);
  final sups = await s.suppliers.list();
  if (!context.mounted) return;
  String? v(String k) => existing?[k] as String?;
  final name = TextEditingController(text: v('name')), sku = TextEditingController(text: v('sku')),
      barcode = TextEditingController(text: v('barcode')), unit = TextEditingController(text: v('unit') ?? 'pcs'),
      category = TextEditingController(text: v('category')),
      buy = TextEditingController(text: existing == null ? '' : Money.toInput((existing['purchase_price_minor'] as int?) ?? 0)),
      sell = TextEditingController(text: existing == null ? '' : Money.toInput(existing['sale_price_minor'] as int)),
      minQ = TextEditingController(text: existing == null ? '0' : Qty.format(existing['min_qty_milli'] as int)),
      warranty = TextEditingController(text: '${existing?['warranty_days'] ?? 0}'),
      opening = TextEditingController(text: '0');
  String? supplierId = v('supplier_id');
  var active = existing == null || existing['active'] == 1;
  final showCost = s.ctx.session!.can(Perm.viewCostPrices);
  await openPage<bool>(
    context,
    FormPage(
      title: existing == null ? tr('New item') : tr('Edit item'),
      onSave: () async => await guard(context, () => s.inventory.saveItem(
              id: existing?['id'] as String?, name: name.text, sku: sku.text, barcode: barcode.text, unit: unit.text.trim().isEmpty ? 'pcs' : unit.text.trim(),
              category: category.text, purchasePriceMinor: showCost ? moneyOf(buy) : ((existing?['purchase_price_minor'] as int?) ?? 0),
              salePriceMinor: moneyOf(sell), minQtyMilli: Qty.parse(minQ.text.isEmpty ? '0' : minQ.text), supplierId: supplierId,
              warrantyDays: int.tryParse(warranty.text) ?? 0, openingQtyMilli: existing == null ? Qty.parse(opening.text.isEmpty ? '0' : opening.text) : 0,
              active: active)) != null,
      fields: (c) => [
        textField(name, tr('Item name'), required: true),
        Row(children: [
          Expanded(child: textField(sku, tr('SKU / code'))),
          const Gap(),
          Expanded(child: textField(barcode, tr('Barcode'))),
        ]),
        Row(children: [
          Expanded(child: textField(unit, tr('Unit (pcs, kg, meter)'))),
          const Gap(),
          Expanded(child: textField(category, tr('Category'))),
        ]),
        Row(children: [
          if (showCost) Expanded(child: MoneyField(controller: buy, label: tr('Purchase price'))),
          if (showCost) const Gap(),
          Expanded(child: MoneyField(controller: sell, label: tr('Sale price'))),
        ]),
        textField(minQ, tr('Minimum stock (alert below this)'), keyboard: const TextInputType.numberWithOptions(decimal: true)),
        if (existing == null) textField(opening, tr('Opening stock quantity'), keyboard: const TextInputType.numberWithOptions(decimal: true)),
        dropdown<String?>(label: tr('Supplier'), value: supplierId,
            items: {null: tr('None'), for (final x in sups) x['id'] as String: x['name'] as String}, onChanged: (x) => supplierId = x),
        textField(warranty, tr('Warranty (days)'), keyboard: TextInputType.number),
        if (existing != null)
          StatefulBuilder(builder: (c, setS) => SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Active')), value: active, onChanged: (x) => setS(() => active = x))),
      ],
    ),
  );
}

class ItemDetail extends StatefulWidget {
  final String id;
  const ItemDetail({super.key, required this.id});
  @override
  State<ItemDetail> createState() => _ItemDetailState();
}

class _ItemDetailState extends State<ItemDetail> {
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return AsyncView<(Map<String, Object?>, List<Map<String, Object?>>)>(
      reloadToken: token,
      load: () async {
        final rows = (await s.inventory.list(includeInactive: true)).where((r) => r['id'] == widget.id).toList();
        if (rows.isEmpty) throw Exception('Item not found');
        return (rows.first, await s.inventory.movements(widget.id));
      },
      builder: (c, d) {
        final (it, moves) = d;
        return Scaffold(
          appBar: ZkAppBar(title: Text(it['name'] as String), actions: [
            if (app.can(Perm.inventoryManage) && !app.readOnly)
              IconButton(icon: const Icon(Icons.edit), tooltip: tr('Edit'), onPressed: () async {
                await itemForm(context, existing: it);
                if (mounted) setState(() => token++);
              }),
          ]),
          body: PageList(children: [
            SectionCard(children: [
              KV(tr('In stock'), ltr('${Qty.format(it['qty_milli'] as int)} ${it['unit']}'), bold: true),
              KV(tr('Minimum stock'), Qty.format(it['min_qty_milli'] as int)),
              kvIf(tr('SKU / code'), it['sku'] as String?),
              kvIf(tr('Barcode'), it['barcode'] as String?),
              KV(tr('Sale price'), money(it['sale_price_minor'] as int)),
              if (app.can(Perm.viewCostPrices)) KV(tr('Average cost'), money(it['avg_cost_minor'] as int?)),
              kvIf(tr('Supplier'), it['supplier_name'] as String?),
              KV(tr('Warranty (days)'), '${it['warranty_days']}'),
            ]),
            if (app.can(Perm.inventoryAdjust) && !app.readOnly)
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(icon: const Icon(Icons.add), label: Text(tr('Add stock (correction)')), onPressed: () => _adjust(MoveType.adjustIn)),
                OutlinedButton.icon(icon: const Icon(Icons.remove), label: Text(tr('Remove stock (correction)')), onPressed: () => _adjust(MoveType.adjustOut)),
                OutlinedButton.icon(icon: const Icon(Icons.broken_image), label: Text(tr('Mark damaged')), onPressed: () => _adjust(MoveType.damaged)),
              ]),
            const Gap(),
            SectionCard(title: tr('Stock movement history'), children: [
              if (moves.isEmpty) Text(tr('No movement yet')),
              for (final m in moves)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(label(moveTypeLabels, m['type'])),
                  subtitle: Text('${niceDate(m['date'])}${m['note'] == null ? '' : ' · ${m['note']}'}'),
                  // The stored quantity may already carry a minus sign, so only its size is shown after + or -.
                  trailing: Text(ltr('${MoveType.inbound.contains(m['type']) ? '+' : '-'}${Qty.format((m['qty_milli'] as int).abs())}  =  ${Qty.format(m['balance_after_milli'] as int)}')),
                ),
            ]),
          ]),
        );
      },
    );
  }

  Future<void> _adjust(String type) async {
    final s = svc(context);
    final qty = TextEditingController();
    final note = TextEditingController();
    final ok = await openPage<bool>(
      context,
      FormPage(
        title: label(moveTypeLabels, type),
        onSave: () async => await guard(context, () async {
              await s.inventory.adjust(widget.id, type, Qty.parse(qty.text), note: note.text);
              return true;
            }, success: tr('Saved')) == true,
        fields: (c) => [
          QtyField(controller: qty, label: tr('Quantity')),
          textField(note, tr('Reason'), required: true),
        ],
      ),
    );
    if (ok == true) setState(() => token++);
  }
}
