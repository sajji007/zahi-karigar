import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/ids.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/payment_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../kit.dart';
import '../theme.dart';

const accountSubtypeLabels = {'cash': 'Cash', 'bank': 'Bank', 'wallet': 'Mobile wallet (JazzCash / Easypaisa)'};
const entryTypeLabels = {
  'expense': 'Expense', 'other_income': 'Other income', 'transfer': 'Transfer', 'owner_investment': 'Owner put money in',
  'owner_drawing': 'Owner took money out', 'cash_difference': 'Cash difference at closing',
};

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});
  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  int token = 0;
  void refresh() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final tabs = [
      if (app.canFinance) (tr('Money'), _money()),
      if (app.canFinance) (tr('Cashbook'), _CashbookTab(token: token, onChange: refresh)),
      (tr('Expenses & entries'), _entries()),
      if (app.canFinance) (tr('Day closings'), _closings()),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: ZkAppBar(
          title: Text(tr('Accounts (Khata)')),
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in tabs) Tab(text: t.$1)]),
        ),
        floatingActionButton: app.readOnly
            ? null
            : PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'expense':
                      await expenseDialog(context);
                    case 'income':
                      await _simpleEntry(context, 'income');
                    case 'transfer':
                      await _transfer(context);
                    case 'invest':
                      await _simpleEntry(context, 'invest');
                    case 'draw':
                      await _simpleEntry(context, 'draw');
                    case 'account':
                      await _addAccount(context);
                    case 'categories':
                      await openPage(context, const ExpenseCategoriesPage());
                  }
                  refresh();
                },
                itemBuilder: (_) => [
                  if (app.can(Perm.expensesCreate)) PopupMenuItem(value: 'expense', child: Text(tr('Expense'))),
                  if (app.can(Perm.financeManage)) ...[
                    PopupMenuItem(value: 'income', child: Text(tr('Other income'))),
                    PopupMenuItem(value: 'transfer', child: Text(tr('Move money between accounts'))),
                    PopupMenuItem(value: 'invest', child: Text(tr('Owner put money in'))),
                    PopupMenuItem(value: 'draw', child: Text(tr('Owner took money out'))),
                    PopupMenuItem(value: 'account', child: Text(tr('Add cash / bank / wallet account'))),
                    PopupMenuItem(value: 'categories', child: Text(tr('Expense categories'))),
                  ],
                ],
                child: FloatingActionButton.extended(onPressed: null, icon: const Icon(Icons.add), label: Text(tr('New entry'))),
              ),
        body: TabBarView(children: [for (final t in tabs) t.$2]),
      ),
    );
  }

  Widget _money() {
    final s = svc(context);
    return AsyncView<List<Map<String, Object?>>>(
      reloadToken: token,
      load: s.accounts.moneyAccountsWithBalance,
      builder: (c, accs) {
        final total = accs.where((a) => a['active'] == 1).fold<int>(0, (x, a) => x + (a['balance_minor'] as int));
        return PageList(children: [
          TotalBanner(label: tr('Total money available'), value: money(total), icon: Icons.account_balance_wallet_rounded),
          const Gap(),
          for (final a in accs)
            RowCard(
                leading: SoftIcon(a['subtype'] == 'cash' ? Icons.payments : a['subtype'] == 'bank' ? Icons.account_balance : Icons.phone_android, color: ZkColors.blue),
                title: Text('${trName(a)}${a['active'] == 1 ? '' : ' (${tr('inactive')})'}'),
                subtitle: Text(label(accountSubtypeLabels, a['subtype'])),
                trailing: Text(money(a['balance_minor'] as int), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                onTap: s.ctx.session!.can(Perm.financeManage) ? () async {
                  await _accountMenu(context, a);
                  refresh();
                } : null,
              ),
          const Gap(),
          Text(tr('Unpaid invoices are not counted as money. They show as receivables in reports.'), style: Theme.of(context).textTheme.bodySmall),
        ]);
      },
    );
  }

  Widget _entries() {
    final s = svc(context);
    return AsyncView<List<Map<String, Object?>>>(
      reloadToken: token,
      load: () => s.accounts.recentEntries(),
      builder: (c, rows) => rows.isEmpty
          ? EmptyState(tr('No entries yet'))
          : ListView(padding: kListPad, children: [
              for (final e in rows)
                RowCard(
                  title: Text(tr((e['memo'] ?? label(entryTypeLabels, e['source_type'])) as String)),
                  subtitle: Text('${niceDate(e['date'])} · ${label(entryTypeLabels, e['source_type'])} · ${e['entry_no']}'
                      '${e['reversed_by_id'] != null ? ' · ${tr('cancelled')}' : ''}${e['reverses_id'] != null ? ' · ${tr('cancellation')}' : ''}'),
                  trailing: Text(money((e['amount_minor'] as num?)?.toInt() ?? 0)),
                  onLongPress: e['reversed_by_id'] == null && e['reverses_id'] == null && s.ctx.session!.can(Perm.financeManage)
                      ? () async {
                          final reason = await askText(context, tr('Cancel this entry? Write the reason.'));
                          if (reason != null && context.mounted) {
                            await guard(context, () => s.accounts.voidEntry(e['id'] as String, reason), success: tr('Entry cancelled'));
                            refresh();
                          }
                        }
                      : null,
                ),
              Padding(padding: const EdgeInsets.all(12), child: Text(tr('Long-press an entry to cancel it. Cancelling adds a reverse entry; nothing is deleted.'),
                  style: Theme.of(context).textTheme.bodySmall)),
            ]),
    );
  }

  Widget _closings() => AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: () => svc(context).accounts.closings(),
        builder: (c, rows) => rows.isEmpty
            ? EmptyState(tr('No day closed yet. Use the Cashbook tab to close a day.'))
            : ListView(padding: kListPad, children: [
                for (final r in rows)
                  RowCard(
                    title: Text('${niceDate(r['date'])} · ${r['account_name']}'),
                    subtitle: Text('${tr('Expected')} ${money(r['system_balance_minor'] as int)} · ${tr('Counted')} ${money(r['counted_minor'] as int)} · ${r['closed_by_name'] ?? ''}'),
                    trailing: Text(money(r['difference_minor'] as int),
                        style: TextStyle(color: r['difference_minor'] == 0 ? null : Colors.red)),
                  ),
              ]),
      );
}

class _CashbookTab extends StatefulWidget {
  final int token;
  final VoidCallback onChange;
  const _CashbookTab({required this.token, required this.onChange});
  @override
  State<_CashbookTab> createState() => _CashbookTabState();
}

class _CashbookTabState extends State<_CashbookTab> {
  String? accountId;
  late String date = svc(context).ctx.clock.today();

  @override
  Widget build(BuildContext context) {
    final s = svc(context);
    return AsyncView<List<Map<String, Object?>>>(
      load: () => s.payments.moneyAccounts(),
      builder: (c, accs) {
        accountId ??= accs.isEmpty ? null : accs.first['id'] as String;
        if (accountId == null) return EmptyState(tr('No money account'));
        return Column(children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Expanded(
                child: dropdown<String>(label: tr('Account'), value: accountId,
                    items: {for (final a in accs) a['id'] as String: trName(a)}, onChanged: (v) => setState(() => accountId = v)),
              ),
              const Gap(),
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(niceDate(date)),
                onPressed: () async {
                  final d = await pickDateKey(context, initial: date);
                  if (d != null) setState(() => date = d);
                },
              ),
            ]),
          ),
          Expanded(
            child: AsyncView<Map<String, Object?>>(
              reloadToken: '$accountId|$date|${widget.token}',
              load: () => s.accounts.cashbook(accountId!, date),
              builder: (c, cb) {
                final lines = (cb['lines'] as List).cast<Map<String, Object?>>();
                return ListView(padding: const EdgeInsets.all(8), children: [
                  Row(children: [
                    Expanded(child: _mini(tr('Opening'), cb['opening'] as int)),
                    const Gap(8),
                    Expanded(child: _mini(tr('Money in'), cb['in'] as int, ZkColors.green2)),
                  ]),
                  const Gap(8),
                  Row(children: [
                    Expanded(child: _mini(tr('Money out'), cb['out'] as int, ZkColors.red)),
                    const Gap(8),
                    Expanded(child: _mini(tr('Closing'), cb['closing'] as int, ZkColors.orange)),
                  ]),
                  const Gap(),
                  if (lines.isEmpty) EmptyState(tr('No entries on this day'), icon: Icons.menu_book_rounded),
                  for (final l in lines)
                    RowCard(
                      dense: true,
                      title: Text(tr((l['memo'] ?? '') as String)),
                      subtitle: Text('${l['entry_no']} · ${(l['created_at'] as String).substring(11, 16)}'),
                      trailing: Text(
                          (l['debit_minor'] as int) > 0 ? '+ ${money(l['debit_minor'] as int)}' : '- ${money(l['credit_minor'] as int)}',
                          style: TextStyle(color: (l['debit_minor'] as int) > 0 ? ZkColors.green2 : ZkColors.red)),
                    ),
                  const Gap(),
                  if (s.ctx.session!.can(Perm.dailyClose) && !appOf(context).readOnly)
                    FilledButton.icon(
                      icon: const Icon(Icons.lock_clock),
                      label: Text(tr('Close this day')),
                      onPressed: () async {
                        final counted = await askText(context, '${tr('Count the money and type the amount')} (${tr('expected')} ${money(cb['closing'] as int)})',
                            initial: Money.toInput(cb['closing'] as int), keyboard: const TextInputType.numberWithOptions(decimal: true));
                        if (counted == null || !context.mounted) return;
                        if (!await confirm(context, tr('After closing, no entry can be added or changed for this day. Continue?'))) return;
                        if (!context.mounted) return;
                        await guard(context, () => s.accounts.closeDay(accountId!, date, Money.parse(counted)), success: tr('Day closed'));
                        widget.onChange();
                      },
                    ),
                ]);
              },
            ),
          ),
        ]);
      },
    );
  }

  Widget _mini(String l, int v, [Color? color]) => Raised(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        radius: 16,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ZkColors.of(context).sub, fontSize: 13)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(money(v), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
          ),
        ]),
      );
}

Future<void> _accountMenu(BuildContext context, Map<String, Object?> a) async {
  final s = svc(context);
  final v = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(title: Text(trName(a))),
              ListTile(leading: const Icon(Icons.edit), title: Text(tr('Rename')), onTap: () => Navigator.pop(c, 'rename')),
              ListTile(leading: const Icon(Icons.start), title: Text(tr('Set opening balance')), onTap: () => Navigator.pop(c, 'opening')),
              ListTile(
                  leading: const Icon(Icons.power_settings_new),
                  title: Text(a['active'] == 1 ? tr('Deactivate') : tr('Activate')),
                  onTap: () => Navigator.pop(c, 'active')),
            ]),
          ));
  if (v == null || !context.mounted) return;
  switch (v) {
    case 'rename':
      final n = await askText(context, tr('New name'), initial: a['name'] as String);
      if (n != null && context.mounted) await guard(context, () => s.accounts.renameAccount(a['id'] as String, n));
    case 'opening':
      final n = await askText(context, tr('Opening balance'), keyboard: const TextInputType.numberWithOptions(decimal: true));
      if (n != null && context.mounted) await guard(context, () => s.accounts.setOpeningBalance(a['id'] as String, Money.parse(n)), success: tr('Saved'));
    case 'active':
      await guard(context, () => s.accounts.renameAccount(a['id'] as String, a['name'] as String, active: a['active'] != 1));
  }
}

Future<void> _addAccount(BuildContext context) async {
  final s = svc(context);
  final name = TextEditingController();
  final opening = TextEditingController();
  var subtype = 'bank';
  await openPage<bool>(
    context,
    FormPage(
      title: tr('Add cash / bank / wallet account'),
      onSave: () async => await guard(context, () => s.accounts.addMoneyAccount(name.text, subtype, openingBalanceMinor: moneyOf(opening))) != null,
      fields: (c) => [
        dropdown<String>(label: tr('Type'), value: subtype, items: {for (final e in accountSubtypeLabels.entries) e.key: tr(e.value)}, onChanged: (v) => subtype = v!),
        textField(name, tr('Name (e.g. Meezan Bank, Shop drawer)'), required: true),
        MoneyField(controller: opening, label: tr('Money in it right now (opening balance)')),
      ],
    ),
  );
}

Widget _methodField(String method, ValueChanged<String> onChanged, {String? label0}) => dropdown<String>(
    label: label0 ?? tr('Paid by'),
    value: method,
    items: {for (final m in PayMethod.all.where((m) => m != PayMethod.credit)) m: label(payMethodLabels, m)},
    onChanged: (v) => onChanged(v!));

Future<void> expenseDialog(BuildContext context, {String? jobId}) async {
  final s = svc(context);
  final cats = await s.accounts.expenseCategories();
  if (!context.mounted) return;
  String? cat = cats.isEmpty ? null : cats.first['id'] as String;
  var method = PayMethod.cash;
  final amount = TextEditingController();
  final note = TextEditingController();
  var date = s.ctx.clock.today();
  final idem = newId();
  await openPage<bool>(
    context,
    FormPage(
      title: tr('Expense'),
      onSave: () async => await guard(context, () => s.accounts.recordExpense(
              categoryAccountId: cat!, amountMinor: Money.parse(amount.text), method: method, note: note.text, date: date,
              jobId: jobId, idempotencyKey: idem),
          success: tr('Expense saved')) != null,
      fields: (c) => [
        dropdown<String>(label: tr('Expense type'), value: cat, required: true,
            items: {for (final k in cats) k['id'] as String: trName(k)}, onChanged: (v) => cat = v),
        MoneyField(controller: amount, label: tr('Amount'), required: true, allowZero: false),
        _methodField(method, (v) => method = v),
        textField(note, tr('Details (e.g. shop rent December)')),
        if (s.ctx.session!.can(Perm.backdatedEntry))
          StatefulBuilder(builder: (c, setS) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Date')),
                trailing: Text(date),
                onTap: () async {
                  final d = await pickDateKey(c, initial: date);
                  if (d != null) setS(() => date = d);
                },
              )),
      ],
    ),
  );
}

Future<void> _simpleEntry(BuildContext context, String kind) async {
  final s = svc(context);
  var method = PayMethod.cash;
  final amount = TextEditingController();
  final note = TextEditingController();
  final idem = newId();
  final title = kind == 'income' ? tr('Other income') : kind == 'invest' ? tr('Owner put money in') : tr('Owner took money out');
  await openPage<bool>(
    context,
    FormPage(
      title: title,
      onSave: () async => await guard(context, () {
            final amt = Money.parse(amount.text);
            if (kind == 'income') {
              return s.accounts.recordOtherIncome(amountMinor: amt, method: method, note: note.text, idempotencyKey: idem);
            }
            return s.accounts.ownerMoney(investment: kind == 'invest', amountMinor: amt, method: method, note: note.text, idempotencyKey: idem);
          }, success: tr('Saved')) != null,
      fields: (c) => [
        if (kind != 'income') Text(tr('Owner money is not counted as profit or expense.')),
        MoneyField(controller: amount, label: tr('Amount'), required: true, allowZero: false),
        _methodField(method, (v) => method = v, label0: tr('Account')),
        textField(note, tr('Details'), required: kind == 'income'),
      ],
    ),
  );
}

Future<void> _transfer(BuildContext context) async {
  final s = svc(context);
  final accs = await s.payments.moneyAccounts();
  if (!context.mounted) return;
  if (accs.length < 2) {
    toast(context, tr('Add a second account first (bank or wallet).'), error: true);
    return;
  }
  String? from = accs[0]['id'] as String, to = accs[1]['id'] as String;
  final amount = TextEditingController();
  final note = TextEditingController();
  final idem = newId();
  final items = {for (final a in accs) a['id'] as String: trName(a)};
  await openPage<bool>(
    context,
    FormPage(
      title: tr('Move money between accounts'),
      onSave: () async => await guard(context, () => s.accounts.transfer(
              fromAccountId: from!, toAccountId: to!, amountMinor: Money.parse(amount.text), note: note.text, idempotencyKey: idem),
          success: tr('Saved')) != null,
      fields: (c) => [
        dropdown<String>(label: tr('From'), value: from, items: items, onChanged: (v) => from = v),
        dropdown<String>(label: tr('To'), value: to, items: items, onChanged: (v) => to = v),
        MoneyField(controller: amount, label: tr('Amount'), required: true, allowZero: false),
        textField(note, tr('Details')),
      ],
    ),
  );
}

class ExpenseCategoriesPage extends StatefulWidget {
  const ExpenseCategoriesPage({super.key});
  @override
  State<ExpenseCategoriesPage> createState() => _ExpenseCategoriesPageState();
}

class _ExpenseCategoriesPageState extends State<ExpenseCategoriesPage> {
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final s = svc(context);
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Expense categories'))),
      floatingActionButton: FloatingActionButton(onPressed: () => _edit(null), child: const Icon(Icons.add)),
      body: AsyncView<List<Map<String, Object?>>>(
        reloadToken: token,
        load: () => s.accounts.expenseCategories(activeOnly: false),
        builder: (c, rows) => ListView(children: [
          for (final r in rows)
            ListTile(
              title: Text(r['name'] as String),
              subtitle: r['name_ur'] == null ? null : Text(r['name_ur'] as String, textDirection: TextDirection.rtl),
              trailing: r['active'] == 1 ? null : Text(tr('inactive')),
              onTap: () => _edit(r),
            ),
        ]),
      ),
    );
  }

  Future<void> _edit(Map<String, Object?>? r) async {
    final s = svc(context);
    final name = TextEditingController(text: r?['name'] as String?);
    final ur = TextEditingController(text: r?['name_ur'] as String?);
    var active = r == null || r['active'] == 1;
    await openPage<bool>(
      context,
      FormPage(
        title: tr('Expense category'),
        onSave: () async => await guard(context, () => s.accounts.saveExpenseCategory(id: r?['id'] as String?, name: name.text, nameUr: ur.text, active: active)) != null,
        fields: (c) => [
          textField(name, tr('Name (English)'), required: true),
          textField(ur, tr('Name (Urdu)')),
          StatefulBuilder(builder: (c, setS) => SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Active')), value: active, onChanged: (v) => setS(() => active = v))),
        ],
      ),
    );
    if (mounted) setState(() => token++);
  }
}
