import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/pdf/documents.dart';
import 'package:zahi_karigar/pdf/pdf_docs.dart';
import 'package:zahi_karigar/services/invoice_service.dart';
import 'package:zahi_karigar/services/job_service.dart';
import 'package:zahi_karigar/services/payment_service.dart';
import 'package:zahi_karigar/services/report_service.dart';

import 'helpers.dart';

ByteData _font(String f) => ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync());

/// Builds every printable document (invoice, receipt, quotation, job card,
/// statement, warranty certificate, every report) on A4, 80 mm and 58 mm
/// paper, in English and in Urdu, and checks that a real PDF comes out.
void main() {
  final fonts = PdfFonts(_font('DejaVuSans.ttf'), _font('DejaVuSans-Bold.ttf'), _font('NotoNaskhArabic.ttf'));

  for (final lang in ['en', 'ur']) {
    test('all documents print as PDF ($lang)', () async {
      L10n.lang = lang;
      addTearDown(() => L10n.lang = 'en');
      final s = await openTestServices();
      await s.settings.putMany({'business_name': 'زاہی اے سی سروس', 'mobile': '03001234567', 'address': 'گلبرگ', 'city': 'Lahore'});
      final c = await s.customers.create(name: 'احمد رضا', phone: '03001234567', address: 'مکان 12');
      final item = await s.inventory.saveItem(name: 'کپیسٹر', purchasePriceMinor: rs(400), salePriceMinor: rs(900), openingQtyMilli: 5000);
      final job = await s.jobs.create(JobInput(
          customerId: c, jobType: JobType.visit, equipmentName: 'Split AC', reportedFault: 'ٹھنڈا نہیں کر رہا', labourMinor: rs(3000), warrantyDays: 30));
      await s.jobs.issuePart(job, itemId: item, qtyMilli: 1000);
      await s.jobs.changeStatus(job, JobStatus.completed);
      final inv = await s.invoices.createFromJob(job);
      final pay = await s.payments.receiveFromCustomer(
          customerId: c, amountMinor: rs(1500), method: PayMethod.jazzcash, invoiceId: inv, idempotencyKey: key());
      final q = await s.quotations.save(customerId: c, lines: [LineInput(kind: 'service', description: 'نیا اے سی لگانا', unitPriceMinor: rs(6000))]);
      final w = (await s.warranty.list(filter: 'all')).first['id'] as String;

      final d = Documents(s);
      final docs = <String, DocModel>{
        'invoice': await d.invoice(inv),
        'receipt': await d.receipt(pay),
        'quotation': await d.quotation(q),
        'job card': await d.jobCard(job),
        'statement': await d.statement('customer', c),
        'warranty': await d.warrantyCertificate(w),
        for (final k in ReportService.keys) 'report $k': d.report(await s.reports.build(k, '2026-12-01', '2026-12-31')),
      };
      expect(docs['invoice']!.rtl, lang == 'ur');
      final header = await d.header();
      final out = Platform.environment['ZK_PDF_OUT'];
      if (out != null) {
        File('$out/invoice_$lang.pdf').writeAsBytesSync(await buildPdf(docs['invoice']!, header, fonts, Paper.a4));
        File('$out/receipt_$lang.pdf').writeAsBytesSync(await buildPdf(docs['receipt']!, header, fonts, Paper.roll80));
      }
      for (final e in docs.entries) {
        for (final paper in Paper.values) {
          final bytes = await buildPdf(e.value, header, fonts, paper);
          expect(String.fromCharCodes(bytes.take(5)), '%PDF-', reason: '${e.key} ${paper.name}');
          expect(bytes.length, greaterThan(1000), reason: '${e.key} ${paper.name}');
        }
      }
      await s.ctx.db.close();
    });
  }
}
