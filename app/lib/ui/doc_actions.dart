import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/strings.dart';
import '../pdf/documents.dart';
import '../pdf/pdf_docs.dart';
import '../platform/platform.dart';
import '../services/message_service.dart';
import 'common.dart';

PdfFonts? _fonts;
Future<PdfFonts> loadFonts() async => _fonts ??= PdfFonts(
      await rootBundle.load('assets/fonts/DejaVuSans.ttf'),
      await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'),
      await rootBundle.load('assets/fonts/NotoNaskhArabic.ttf'),
    );

Future<Uint8List> renderDoc(BuildContext context, Future<DocModel> Function(Documents) make, Paper paper) async {
  final s = svc(context);
  final docs = Documents(s);
  return buildPdf(await make(docs), await docs.header(), await loadFonts(), paper);
}

/// Opens WhatsApp (official wa.me link) with the text filled in. The user
/// reviews it and presses Send in WhatsApp; nothing is sent automatically.
Future<void> openWhatsApp(BuildContext context, {required String? phone, required String text, String? templateKey, String? customerId}) async {
  final uri = MessageService.whatsappUri(phone, text);
  if (uri == null) {
    toast(context, tr('This customer has no valid mobile number.'), error: true);
    return;
  }
  bool ok;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false; // no WhatsApp or browser on this device
  }
  if (!ok) {
    if (context.mounted) toast(context, tr('Could not open WhatsApp.'), error: true);
    return;
  }
  if (context.mounted) {
    await svc(context).messages.log(templateKey: templateKey, customerId: customerId, phone: phone, body: text, channel: 'whatsapp');
  }
}

/// Print / save / share sheet for any document.
Future<void> showDocActions(BuildContext context,
    {required String fileName, required Future<DocModel> Function(Documents) make, String? whatsappPhone,
    Future<String> Function()? whatsappText, String? templateKey, String? customerId}) async {
  final paperSetting = await svc(context).settings.get('paper') ?? 'a4';
  var paper = Paper.values.firstWhere((e) => e.name == paperSetting, orElse: () => Paper.a4);
  if (!context.mounted) return;
  await showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SegmentedButton<Paper>(
              segments: [
                ButtonSegment(value: Paper.a4, label: Text(tr('A4 page'))),
                ButtonSegment(value: Paper.roll80, label: Text(tr('80mm slip'))),
                ButtonSegment(value: Paper.roll58, label: Text(tr('58mm slip'))),
              ],
              selected: {paper},
              onSelectionChanged: (v) => setS(() => paper = v.first),
            ),
            const Gap(),
            ListTile(
              leading: const Icon(Icons.print),
              title: Text(tr('Print')),
              onTap: () async {
                Navigator.pop(c);
                await guard(context, () async {
                  final bytes = await renderDoc(context, make, paper);
                  await Printing.layoutPdf(onLayout: (_) async => bytes, name: fileName, format: pageFormat(paper));
                });
              },
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf),
              title: Text(tr('Save as PDF')),
              onTap: () async {
                Navigator.pop(c);
                final path = await guard(context, () async {
                  final bytes = await renderDoc(context, make, paper);
                  final f = File(p.join(await PlatformInfo.exportsDir(), '$fileName.pdf'));
                  await f.writeAsBytes(bytes, flush: true);
                  return f.path;
                });
                if (path != null && context.mounted) toast(context, '${tr('Saved')}: $path');
              },
            ),
            ListTile(
              leading: const Icon(Icons.share),
              title: Text(tr('Share PDF')),
              onTap: () async {
                Navigator.pop(c);
                await guard(context, () async {
                  final bytes = await renderDoc(context, make, paper);
                  final f = File(p.join(Directory.systemTemp.path, '$fileName.pdf'));
                  await f.writeAsBytes(bytes, flush: true);
                  await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/pdf')], title: fileName));
                });
              },
            ),
            if (whatsappText != null)
              ListTile(
                leading: const Icon(Icons.chat),
                title: Text(tr('Send message on WhatsApp')),
                subtitle: Text(tr('Opens WhatsApp with the message ready. You press Send.')),
                onTap: () async {
                  Navigator.pop(c);
                  final text = await whatsappText();
                  if (context.mounted) {
                    await openWhatsApp(context, phone: whatsappPhone, text: text, templateKey: templateKey, customerId: customerId);
                  }
                },
              ),
          ]),
        ),
      ),
    ),
  );
}

/// Shares a text/CSV file through the system share sheet and also saves it.
Future<void> exportTextFile(BuildContext context, String fileName, String content) async {
  final path = await guard(context, () async {
    final f = File(p.join(await PlatformInfo.exportsDir(), fileName));
    // UTF-8 BOM so Excel opens Urdu text correctly.
    await f.writeAsString('﻿$content', flush: true);
    return f.path;
  });
  if (path == null || !context.mounted) return;
  toast(context, '${tr('Saved')}: $path');
  await guard(context, () => SharePlus.instance.share(ShareParams(files: [XFile(path)], title: fileName)));
}
