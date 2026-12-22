import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/message_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../theme.dart';

const templateNames = {
  'booking_confirmation': 'Booking confirmation', 'technician_assigned': 'Technician assigned', 'quotation': 'Quotation',
  'job_completed': 'Job completed', 'invoice': 'Invoice', 'payment_received': 'Payment received', 'payment_reminder': 'Payment reminder',
  'warranty_expiry': 'Warranty expiry reminder', 'next_service': 'Next service reminder', 'feedback_request': 'Feedback request',
};

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});
  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  int token = 0;
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: ZkAppBar(title: Text(tr('WhatsApp messages')), bottom: TabBar(tabs: [Tab(text: tr('Templates')), Tab(text: tr('Sent history'))])),
        body: TabBarView(children: [
          ListView(padding: kListPad, children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(tr('Messages open in WhatsApp with the text filled in. You check the text and press Send yourself. '
                  'Nothing is sent automatically and no bulk messages are sent.')),
            ),
            for (final k in MessageService.keys)
              RowCard(
                leading: const SoftIcon(Icons.chat_rounded, color: ZkColors.green),
                title: Text(tr(templateNames[k] ?? k)),
                trailing: const Icon(Icons.chevron_right),
                onTap: app.can(Perm.settings) && !app.readOnly ? () => _edit(k) : null,
              ),
          ]),
          AsyncView<List<Map<String, Object?>>>(
            reloadToken: token,
            load: () => s.messages.history(),
            builder: (c, rows) => rows.isEmpty
                ? EmptyState(tr('No messages opened yet'))
                : ListView(padding: kListPad, children: [
                    for (final r in rows)
                      RowCard(
                        title: Text('${tr(templateNames[r['template_key'] as String? ?? ''] ?? '${r['template_key'] ?? ''}')} · ${r['customer_name'] ?? r['phone'] ?? ''}'),
                        subtitle: Text(r['body'] as String, maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: Text(niceDate((r['created_at'] as String).substring(0, 10))),
                      ),
                  ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _edit(String key) async {
    final s = svc(context);
    final en = TextEditingController(text: await s.messages.template(key, 'en'));
    final ur = TextEditingController(text: await s.messages.template(key, 'ur'));
    if (!mounted) return;
    final ph = MessageService.placeholders[key] ?? const [];
    await openPage<bool>(
      context,
      FormPage(
        title: tr(templateNames[key] ?? key),
        onSave: () async => await guard(context, () async {
              await s.messages.saveTemplate(key, 'en', en.text);
              await s.messages.saveTemplate(key, 'ur', ur.text);
              return true;
            }, success: tr('Saved')) == true,
        fields: (c) => [
          Text('${tr('You can use')}: ${ph.map((p) => '{$p}').join('  ')}'),
          textField(en, tr('English message'), maxLines: 6, required: true),
          Directionality(textDirection: TextDirection.rtl, child: textField(ur, tr('Urdu message'), maxLines: 6, required: true)),
        ],
      ),
    );
  }
}
