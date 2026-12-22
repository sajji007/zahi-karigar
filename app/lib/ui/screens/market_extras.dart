import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr/qr.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/permissions.dart';
import '../../l10n/strings.dart';
import '../app_state.dart';
import '../cards.dart';
import '../common.dart';

/// The WhatsApp text that goes with a karigar's share link.
String marketShareMessage(String name, String link) => '$name · ${tr('Find me on Zahi Karigar and send me work')}: $link';

/// Opens the phone's share sheet (WhatsApp and others) with the profile link.
Future<void> shareMarketProfile(BuildContext context, String name, String link) =>
    guard(context, () => SharePlus.instance.share(ShareParams(text: marketShareMessage(name, link))));

/// A QR code drawn on the screen, black on white.
class QrView extends StatelessWidget {
  final String data;
  final double size;
  const QrView(this.data, {super.key, this.size = 220});
  @override
  Widget build(BuildContext context) => Container(
        color: Colors.white,
        padding: const EdgeInsets.all(12),
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _QrPainter(QrImage(QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M))),
          ),
        ),
      );
}

class _QrPainter extends CustomPainter {
  final QrImage qr;
  _QrPainter(this.qr);
  @override
  void paint(Canvas canvas, Size size) {
    final n = qr.moduleCount;
    final cell = size.width / n;
    final paint = Paint()..color = Colors.black;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (qr.isDark(r, c)) canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell + 0.5, cell + 0.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.qr != qr;
}

/// Shows the QR code of the profile link, so a customer can scan it from the
/// karigar's phone, with buttons to copy or share the link.
Future<void> showMarketQr(BuildContext context, String name, String link) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('My profile QR code')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('Customers scan this with their phone camera to open your profile and send you work.'),
                textAlign: TextAlign.center),
            const Gap(12),
            QrView(link),
            const Gap(8),
            SelectableText(link, textAlign: TextAlign.center, textDirection: TextDirection.ltr),
            const Gap(4),
            Text(tr('To print it for your shop, open the link and print the page.'),
                textAlign: TextAlign.center, style: Theme.of(c).textTheme.bodySmall),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (c.mounted) toast(c, tr('Link copied'));
            },
            child: Text(tr('Copy link')),
          ),
          TextButton(onPressed: () => shareMarketProfile(c, name, link), child: Text(tr('Share'))),
          FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('Close'))),
        ],
      ),
    );

const _areaStatus = {'open': 'Waiting', 'added': 'Added', 'dismissed': 'Not added'};

/// Ask the Zahi Karigar team to add a mohalla or village that is not in
/// the online list yet, and see earlier asks.
class MarketAreaPage extends StatefulWidget {
  const MarketAreaPage({super.key});
  @override
  State<MarketAreaPage> createState() => _MarketAreaPageState();
}

class _MarketAreaPageState extends State<MarketAreaPage> {
  final _key = GlobalKey<FormState>();
  final city = TextEditingController(text: 'Khairpur Tamewali');
  final name = TextEditingController();
  final note = TextEditingController();
  int token = 0;
  bool busy = false;

  @override
  void dispose() {
    city.dispose();
    name.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_key.currentState!.validate()) return;
    setState(() => busy = true);
    final m = svc(context).marketplace;
    final ok = await guard(context, () async {
      await m.requestArea(city: city.text, name: name.text, note: note.text);
      return true;
    }, success: tr('Sent. The Zahi Karigar team will add the area and tell you.'));
    if (!mounted) return;
    setState(() {
      busy = false;
      if (ok == true) {
        name.clear();
        note.clear();
        token++;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final canEdit = app.can(Perm.jobsEdit) && !app.readOnly;
    String? need(String? v) => v == null || v.trim().length < 2 ? tr('Required') : null;
    return Scaffold(
      appBar: ZkAppBar(title: Text(tr('Ask for a new area'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tr('Tell us the name of your mohalla or village. The team checks it and adds it. You are then put in that area.')),
        const Gap(),
        if (canEdit)
          Form(
            key: _key,
            child: Column(children: [
              TextFormField(controller: city, decoration: InputDecoration(labelText: tr('City')), validator: need),
              TextFormField(controller: name, decoration: InputDecoration(labelText: tr('Area, mohalla or village')), validator: need),
              TextFormField(controller: note, decoration: InputDecoration(labelText: tr('Note (optional)'))),
              const Gap(),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(
                    onPressed: busy ? null : _send, icon: const Icon(Icons.send), label: Text(tr('Ask to add this area'))),
              ),
            ]),
          ),
        const Gap(),
        AsyncView<List<Map<String, dynamic>>>(
          reloadToken: token,
          load: app.s.marketplace.areaRequests,
          builder: (c, rows) => rows.isEmpty
              ? const SizedBox.shrink()
              : SectionCard(title: tr('Areas I asked for'), children: [
                  for (final q in rows)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${q['name']} · ${q['city']}'),
                      subtitle: q['admin_note'] == null ? null : Text('${q['admin_note']}'),
                      trailing: StatusChip(tr(_areaStatus[q['status']] ?? '${q['status']}')),
                    ),
                ]),
        ),
      ]),
    );
  }
}
