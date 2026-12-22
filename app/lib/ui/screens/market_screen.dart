import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../../services/base.dart';
import '../../services/marketplace_service.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';
import '../notifications.dart';
import '../kit.dart';
import '../theme.dart';
import 'market_account.dart';
import 'market_extras.dart';

/// Status names shown for online bookings.
const marketStatus = {
  'requested': 'New request', 'quoted': 'Rate sent', 'confirmed': 'Confirmed', 'in_progress': 'Work started',
  'completed': 'Completed', 'cancelled': 'Cancelled', 'rejected': 'Declined', 'expired': 'Expired',
};

String _rs(Object? minor) => minor == null ? '—' : Money.format((minor as num).toInt());
String _name(Map? m) => m == null ? '' : ((L10n.isUrdu ? m['name_ur'] : m['name_en']) ?? m['name_en'] ?? '').toString();

/// Optional "Online orders" screen: bookings that customers send through the
/// Zahi Karigar online marketplace. Nothing goes online until the owner
/// connects an online karigar account here.
class MarketScreen extends StatefulWidget {
  const MarketScreen({super.key});
  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  int token = 0;
  String filter = 'open';

  void _reload() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final m = app.s.marketplace;
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Online orders')), actions: [
        IconButton(tooltip: tr('Refresh'), icon: const Icon(Icons.refresh), onPressed: _reload),
      ]),
      body: AsyncView<bool>(
        reloadToken: token,
        load: m.isConnected,
        builder: (c, connected) => connected ? _connected(app, m) : _intro(app),
      ),
    );
  }

  Widget _intro(AppState app) {
    final canConnect = app.can(Perm.settings) && !app.readOnly;
    final z = ZkColors.of(context);
    Widget point(IconData i, int tile, String t) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [
            Tile3D(i, ZkColors.tile(tile), size: 42),
            const SizedBox(width: 12),
            Expanded(child: Text(t, style: TextStyle(color: z.ink))),
          ]),
        );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 30), children: [
          Raised(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Get work from online customers'), style: TextStyle(color: z.ink, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              point(Icons.search_rounded, 1, tr('Customers can find you on the Zahi Karigar website, agree a rate with you and book you. '
                  'Their requests show here.')),
              point(Icons.wifi_off_rounded, 2, tr('This is optional. Your shop data stays on this phone and the app works without internet.')),
              point(Icons.cloud_done_rounded, 3, tr('The same email account also keeps a locked cloud backup of your shop.')),
            ]),
          ),
          const SizedBox(height: 20),
          if (canConnect) ...[
            GradButton(tr('Make my online account'), icon: Icons.how_to_reg_rounded, onPressed: () async {
              if (await openPage<bool>(context, const KarigarSignupPage()) == true) _reload();
            }),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _connect, icon: const Icon(Icons.login_rounded), label: Text(tr('Connect online account'))),
          ] else
            Text(tr('Only the owner can connect the online account.'), style: TextStyle(color: z.sub)),
        ]),
      ),
    );
  }

  Widget _connected(AppState app, MarketplaceService m) {
    return AsyncView<(Map<String, dynamic>, bool)>(
      reloadToken: '$token',
      load: () async => (await m.me(), await m.alertsEnabled()),
      builder: (c, data) {
        final (me, alerts) = data;
        final p = (me['profile'] as Map?)?.cast<String, dynamic>() ?? {};
        final shownName = (p['business_name'] ?? me['name'] ?? '').toString();
        final approved = p['status'] == 'approved';
        final canEdit = app.can(Perm.jobsEdit) && !app.readOnly;
        return Column(children: [
          SectionCard(
            title: '${me['name'] ?? ''}${p['business_name'] != null ? ' · ${p['business_name']}' : ''}',
            trailing: app.can(Perm.settings)
                ? TextButton(onPressed: _disconnect, child: Text(tr('Disconnect')))
                : null,
            children: [
              if (!approved)
                Text(p['status'] == 'pending'
                    ? tr('Your online account is waiting for approval. Requests will come once it is approved.')
                    : '${tr('Your online account is not active')}: ${p['admin_note'] ?? ''}'),
              if (approved)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Available for new work')),
                  subtitle: Text(tr('When this is off, customers cannot send you new requests.')),
                  value: p['available'] == true,
                  onChanged: canEdit
                      ? (v) async {
                          await guard(context, () => m.setAvailable(v));
                          _reload();
                        }
                      : null,
                ),
              FutureBuilder<Map<String, dynamic>>(
                future: m.meta(),
                builder: (c, snap) => snap.hasData
                    ? Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: FeePlanCard(snap.data!['fees'] as Map?))
                    : const SizedBox.shrink(),
              ),
              if ((p['commission_due_minor'] as num? ?? 0) > 0)
                KV(tr('Commission due to Zahi Karigar'), _rs(p['commission_due_minor'])),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(tr('Alerts for new requests')),
                subtitle: Text(Reminders.supported
                    ? tr('The app checks every 2 minutes while it is open or running in the background.')
                    : tr('Alerts show on Android and Windows.')),
                value: alerts,
                onChanged: (v) async {
                  await m.setAlertsEnabled(v);
                  app.restartMarketAlerts();
                  _reload();
                },
              ),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (approved)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final link = await guard(context, m.shareLink);
                      if (link != null && mounted) await shareMarketProfile(context, shownName, link);
                    },
                    icon: const Icon(Icons.share),
                    label: Text(tr('Share my profile')),
                  ),
                if (approved)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final link = await guard(context, m.shareLink);
                      if (link != null && mounted) await showMarketQr(context, shownName, link);
                    },
                    icon: const Icon(Icons.qr_code),
                    label: Text(tr('QR code')),
                  ),
                OutlinedButton.icon(
                  onPressed: () => openPage(context, const MarketAreaPage()),
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: Text(tr('Ask for a new area')),
                ),
              ]),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'new', label: Text(app.marketWaiting > 0 ? '${tr('New')} (${app.marketWaiting})' : tr('New'))),
                ButtonSegment(value: 'open', label: Text(tr('Open'))),
                ButtonSegment(value: 'closed', label: Text(tr('Closed'))),
              ],
              selected: {filter},
              onSelectionChanged: (s) => setState(() => filter = s.first),
            ),
          ),
          const Gap(8),
          Expanded(
            child: AsyncView<List<Map<String, dynamic>>>(
              reloadToken: '$token-$filter-${app.marketVersion}',
              load: () => m.bookings(filter: filter),
              builder: (c, rows) => rows.isEmpty
                  ? EmptyState(tr('No online requests here yet'))
                  : RefreshIndicator(
                      onRefresh: () async => _reload(),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (c, i) {
                          final b = rows[i];
                          final (st, col) = requestStatus(b['status'] as String?);
                          final rate = b['agreed_minor'] ?? b['karigar_quote_minor'] ?? b['customer_offer_minor'];
                          return Raised(
                            padding: const EdgeInsets.all(14),
                            onTap: () async {
                              await openPage(context, MarketBookingPage(id: b['id'] as String));
                              _reload();
                            },
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Initials('${b['customer']?['name'] ?? '?'}', size: 46),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('${b['customer']?['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                                  Text('${b['booking_no']} · ${_name(b['category'] as Map?)} · ${_name(b['area'] as Map?)}',
                                      maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: ZkColors.of(context).sub, fontSize: 12.5)),
                                  const SizedBox(height: 4),
                                  Text('${b['problem'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 8),
                                  Pill(b['status'] == 'requested' ? tr(marketStatus['requested']!) : st, col),
                                ]),
                              ),
                              if (rate != null)
                                Text(_rs(rate), style: const TextStyle(color: ZkColors.orange, fontWeight: FontWeight.w800)),
                            ]),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ]);
      },
    );
  }

  Future<void> _connect() async {
    if (await openPage<bool>(context, const MarketConnectPage()) == true) _reload();
  }

  Future<void> _disconnect() async {
    if (!await confirm(context, tr('Stop getting online orders on this phone? Your shop data is not changed.'))) return;
    if (!mounted) return;
    await guard(context, () => svc(context).marketplace.disconnect());
    _reload();
  }
}

/// One online booking: details, rate, actions and messages.
class MarketBookingPage extends StatefulWidget {
  final String id;
  const MarketBookingPage({super.key, required this.id});
  @override
  State<MarketBookingPage> createState() => _MarketBookingPageState();
}

class _MarketBookingPageState extends State<MarketBookingPage> {
  int token = 0;
  void _reload() {
    // The page may have been closed while the work was still running.
    if (mounted) setState(() => token++);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final m = app.s.marketplace;
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Online order'))),
      body: AsyncView<(Map<String, dynamic>, String?)>(
        reloadToken: token,
        load: () async => (await m.booking(widget.id), await m.linkedJob(widget.id)),
        builder: (c, data) {
          final (b, jobId) = data;
          final can = [for (final a in (b['can'] as List? ?? const [])) a.toString()];
          final canEdit = app.can(Perm.jobsEdit) && !app.readOnly;
          final cust = (b['customer'] as Map?)?.cast<String, dynamic>() ?? {};
          final msgs = [for (final x in (b['messages'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
          final myId = (b['karigar'] as Map?)?['id'];
          final phone = cust['phone'] as String?;
          return PageList(children: [
            SectionCard(
              title: '${b['booking_no']} · ${_name(b['category'] as Map?)}',
              trailing: StatusChip(tr(marketStatus[b['status']] ?? '${b['status']}')),
              children: [
                KV(tr('Customer'), cust['name']?.toString()),
                KV(tr('Area'), _name(b['area'] as Map?)),
                KV(tr('Address'), b['address']?.toString()),
                KV(tr('Problem'), b['problem']?.toString()),
                KV(tr('When'), b['preferred_time']?.toString()),
                KV(tr("Customer's offer"), _rs(b['customer_offer_minor'])),
                KV(tr('Your rate'), _rs(b['karigar_quote_minor'])),
                if (b['agreed_minor'] != null) KV(tr('Agreed rate'), _rs(b['agreed_minor']), bold: true),
                if (b['final_minor'] != null) KV(tr('Final amount'), _rs(b['final_minor'])),
                if (b['commission_minor'] != null && (b['commission_minor'] as num) > 0)
                  KV(tr('Commission'), _rs(b['commission_minor'])),
                if (b['cancel_reason'] != null) KV(tr('Reason'), b['cancel_reason'].toString()),
                if (phone != null) KV(tr('Phone'), phone),
                if (phone == null) Text(tr('The phone number shows once the booking is confirmed.')),
              ],
            ),
            if (phone != null)
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone'), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.call), label: Text(tr('Call'))),
                if (whatsappNumber(phone) != null)
                  OutlinedButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://wa.me/${whatsappNumber(phone)}'),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.chat), label: Text(tr('WhatsApp'))),
              ]),
            if (canEdit) ...[
              const Gap(8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (can.contains('accept') && b['customer_offer_minor'] != null)
                  FilledButton(
                      onPressed: () => _act('accept', confirmText: '${tr('Accept the customer\'s rate')} ${_rs(b['customer_offer_minor'])}?'),
                      child: Text(tr('Accept rate'))),
                if (can.contains('quote')) OutlinedButton(onPressed: _quote, child: Text(tr('Send my rate'))),
                if (can.contains('start')) FilledButton(onPressed: () => _act('start'), child: Text(tr('Start work'))),
                if (can.contains('complete'))
                  FilledButton(onPressed: () => _complete(b), child: Text(tr('Mark work done'))),
                if (can.contains('reject'))
                  OutlinedButton(
                      onPressed: () => _act('reject', confirmText: tr('Decline this request?'), askReason: true, reasonRequired: false),
                      child: Text(tr('Decline'))),
                if (can.contains('cancel'))
                  OutlinedButton(
                      onPressed: () => _act('cancel', confirmText: tr('Cancel this booking?'), askReason: true, reasonRequired: true),
                      child: Text(tr('Cancel booking'))),
              ]),
            ],
            if (['confirmed', 'in_progress', 'completed'].contains(b['status'])) ...[
              const Gap(8),
              if (jobId != null)
                ListTile(leading: const Icon(Icons.check_circle), title: Text(tr('Added to my jobs')),
                    subtitle: b['local_job_ref'] != null ? Text('${b['local_job_ref']}') : null)
              else if (app.can(Perm.jobsCreate) && !app.readOnly)
                OutlinedButton.icon(
                    onPressed: () async {
                      final r = await guard(context, () => svc(context).marketplace.addToMyJobs(b), success: tr('Added to my jobs'));
                      if (r != null) _reload();
                    },
                    icon: const Icon(Icons.add_task), label: Text(tr('Add to my jobs'))),
            ],
            const Gap(),
            SectionCard(title: tr('Messages'), children: [
              if (msgs.isEmpty) Text(tr('No messages yet')),
              for (final x in msgs)
                Align(
                  alignment: x['sender_id'] == myId ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(x['body']?.toString() ?? ''),
                        Text((x['at']?.toString() ?? '').replaceFirst('T', ' ').split('.').first,
                            style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                  ),
                ),
              if (!['cancelled', 'rejected', 'expired', 'completed'].contains(b['status'])) ...[
                QuickReplies(karigarQuickReplies, onPick: _send),
                const SizedBox(height: 4),
              ],
              if (!['cancelled', 'rejected', 'expired'].contains(b['status']))
                TextButton.icon(onPressed: _message, icon: const Icon(Icons.send), label: Text(tr('Send a message'))),
            ]),
          ]);
        },
      ),
    );
  }

  Future<void> _act(String action, {String? confirmText, bool askReason = false, bool reasonRequired = false, String? rupees}) async {
    if (confirmText != null && !await confirm(context, confirmText)) return;
    String? note;
    if (askReason) {
      if (!mounted) return;
      note = await askText(context, tr('Reason'), required: reasonRequired);
      if (note == null && reasonRequired) return;
    }
    if (!mounted) return;
    final r = await guard(context, () => svc(context).marketplace.act(widget.id, action, rupees: rupees, note: note));
    if (r != null) _reload();
  }

  Future<void> _quote() async {
    final v = await askText(context, tr('Your rate (Rs)'), keyboard: TextInputType.number);
    if (v == null) return;
    await _act('quote', rupees: v);
  }

  Future<void> _complete(Map<String, dynamic> b) async {
    final v = await askText(context, tr('Final amount (Rs)'),
        initial: b['agreed_minor'] == null ? '' : Money.toInput((b['agreed_minor'] as num).toInt()),
        keyboard: TextInputType.number);
    if (v == null) return;
    await _act('complete', rupees: v);
  }

  Future<void> _message() async {
    final v = await askText(context, tr('Send a message'), maxLines: 3);
    if (v == null) return;
    await _send(v);
  }

  Future<void> _send(String v) async {
    if (!mounted) return;
    final r = await guard(context, () async {
      await svc(context).marketplace.sendMessage(widget.id, v);
      return true;
    });
    if (r == true) _reload();
  }
}
