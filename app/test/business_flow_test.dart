import 'package:flutter_test/flutter_test.dart';
import 'package:zahi_karigar/core/errors.dart';
import 'package:zahi_karigar/services/customer_service.dart';
import 'package:zahi_karigar/services/inventory_service.dart';
import 'package:zahi_karigar/services/invoice_service.dart';
import 'package:zahi_karigar/services/job_service.dart';
import 'package:zahi_karigar/services/payment_service.dart';
import 'package:zahi_karigar/services/purchase_service.dart';
import 'package:zahi_karigar/services/quotation_service.dart';
import 'package:zahi_karigar/services/report_service.dart';
import 'package:zahi_karigar/services/services.dart';
import 'package:zahi_karigar/services/staff_service.dart';

import 'helpers.dart';

Future<String> accId(Services s, String code) async =>
    (await s.ctx.db.query('ledger_accounts', where: 'code = ?', whereArgs: [code])).first['id'] as String;

Future<int> bal(Services s, String code) => s.ledger.balance(s.ctx.db, code);

void main() {
  late Services s;
  setUp(() async => s = await openTestServices());
  tearDown(() async => s.ctx.db.close());

  group('Customers', () {
    test('auto ID, duplicate detection, search, archive and delete protection', () async {
      final c1 = await s.customers.create(name: 'Ahmed Raza', phone: '0300-1234567', address: 'House 12, G-9', city: 'Islamabad');
      final c = await s.customers.get(c1);
      expect(c!['code'], 'CUS-00001');
      await expectLater(s.customers.create(name: 'Ahmed Raza', phone: '+92 300 1234567'), throwsA(isA<DuplicateCustomerException>()));
      final c2 = await s.customers.create(name: 'Ahmed Raza', phone: '03001234567', allowDuplicate: true);
      expect((await s.customers.get(c2))!['code'], 'CUS-00002');
      expect((await s.customers.search('1234567')).length, 2);
      expect((await s.customers.addresses(c1)).single['address'], 'House 12, G-9');
      // a customer with no money records can be deleted
      await s.customers.delete(c2);
      // a customer with an invoice cannot
      await s.invoices.create(customerId: c1, lines: [LineInput(kind: 'service', description: 'AC service', unitPriceMinor: rs(2500))]);
      expect(await s.customers.hasFinancialRecords(c1), isTrue);
      await expectLater(s.customers.delete(c1), throwsA(isA<BusinessException>()));
      await s.customers.setArchived(c1, true);
      expect(await s.customers.search('Ahmed'), isEmpty);
      expect((await s.customers.search('Ahmed', includeArchived: true)).length, 1);
    });
  });

  group('Job, parts, invoice, partial payment', () {
    test('AC repair from job card to paid invoice, with correct stock and profit', () async {
      final cust = await s.customers.create(name: 'Bilal Traders', phone: '03211112222', type: 'business');
      final gas = await s.inventory.saveItem(
          name: 'R410 Gas (kg)', unit: 'kg', purchasePriceMinor: rs(1800), salePriceMinor: rs(3000), openingQtyMilli: 10000, minQtyMilli: 2000);
      final cap = await s.inventory.saveItem(name: 'Capacitor 35uF', purchasePriceMinor: rs(400), salePriceMinor: rs(900), openingQtyMilli: 5000);
      final tech = await s.staff.save(name: 'Usman', specialization: 'AC', commissionType: CommissionType.percentLabour, commissionValue: 1000);

      final jobId = await s.jobs.create(JobInput(
          customerId: cust, jobType: JobType.visit, equipmentName: 'Split AC 1.5 ton', brand: 'Gree',
          reportedFault: 'Not cooling', labourMinor: rs(3000), transportMinor: rs(500), technicianId: tech, warrantyDays: 30));
      var job = await s.jobs.get(jobId);
      expect(job['job_no'], 'JOB-000001');
      expect(job['status'], JobStatus.assigned);

      await s.jobs.changeStatus(jobId, JobStatus.inProgress);
      await s.jobs.issuePart(jobId, itemId: gas, qtyMilli: 1500); // 1.5 kg
      final capPart = await s.jobs.issuePart(jobId, itemId: cap, qtyMilli: 1000);
      await s.jobs.returnPart(capPart); // not needed after all
      expect((await s.inventory.list(query: 'Capacitor')).single['qty_milli'], 5000);
      expect((await s.inventory.list(query: 'R410')).single['qty_milli'], 8500);

      await s.jobs.changeStatus(jobId, JobStatus.completed);
      // a completed job can only be delivered or reopened
      await expectLater(s.jobs.changeStatus(jobId, JobStatus.newJob), throwsA(isA<BusinessException>()));
      expect((await s.jobs.history(jobId)).length, greaterThanOrEqualTo(3));

      // Advance received before invoicing
      await s.payments.receiveFromCustomer(customerId: cust, amountMinor: rs(2000), method: PayMethod.cash, jobId: jobId, idempotencyKey: key());

      final inv = await s.invoices.createFromJob(jobId);
      final invoice = await s.invoices.get(inv);
      // labour 3000 + transport 500 + 1.5 kg x 3000 = 8000
      expect(invoice['total_minor'], rs(8000));
      expect(invoice['paid_minor'], rs(2000));
      expect(invoice['status'], 'partially_paid');
      expect(await s.customers.balance(cust), rs(6000));

      // Partial JazzCash payment, then the rest in cash
      final k = key();
      await s.payments.receiveFromCustomer(customerId: cust, amountMinor: rs(3000), method: PayMethod.jazzcash, invoiceId: inv, idempotencyKey: k);
      // same idempotency key: no double posting
      await s.payments.receiveFromCustomer(customerId: cust, amountMinor: rs(3000), method: PayMethod.jazzcash, invoiceId: inv, idempotencyKey: k);
      expect((await s.invoices.get(inv))['paid_minor'], rs(5000));
      // same amount again within minutes is flagged as a possible duplicate
      await expectLater(
          s.payments.receiveFromCustomer(customerId: cust, amountMinor: rs(3000), method: PayMethod.cash, invoiceId: inv, idempotencyKey: key()),
          throwsA(isA<PossibleDuplicatePayment>()));
      // more than the balance is refused
      await expectLater(
          s.payments.receiveFromCustomer(customerId: cust, amountMinor: rs(4000), method: PayMethod.cash, invoiceId: inv, idempotencyKey: key()),
          throwsA(isA<BusinessException>()));
      await s.payments.receiveFromCustomer(
          customerId: cust, amountMinor: rs(3000), method: PayMethod.cash, invoiceId: inv, idempotencyKey: key(), confirmDuplicate: true);
      expect((await s.invoices.get(inv))['status'], 'paid');
      expect(await s.customers.balance(cust), 0);

      // Cash 2000 + 3000 = 5000 (opening stock is not cash), JazzCash 3000
      expect(await bal(s, '1000'), rs(5000));
      expect(await bal(s, '1020'), rs(3000));
      // Inventory: gas 8.5 kg x 1800 + capacitor 5 x 400
      expect(await s.inventory.valuation(), rs(8.5 * 1800 + 5 * 400));
      // Profit: revenue 8000 - parts cost 1.5 x 1800 = 5300
      final today = s.ctx.clock.today();
      expect(await s.reports.netProfit(today, today), rs(5300));
      expect(await s.ledger.isBalanced(), isTrue);

      // Warranty created for the service
      expect((await s.warranty.list(customerId: cust)), isNotEmpty);
      // Paid invoice cannot be voided; job cannot be cancelled once invoiced
      await expectLater(s.invoices.voidInvoice(inv, 'mistake'), throwsA(isA<BusinessException>()));
      // Commission 10% of labour 3000 = 300
      expect(await s.staff.commissionFor(tech, today, today), rs(300));
    });

    test('unpaid invoice is receivable, not cash, but counts in profit', () async {
      final cust = await s.customers.create(name: 'Sana', phone: '03331234567');
      await s.invoices.create(customerId: cust, lines: [LineInput(kind: 'service', description: 'Wiring', unitPriceMinor: rs(4000))]);
      expect(await bal(s, '1000'), 0);
      expect(await bal(s, '1100'), rs(4000));
      final d = s.ctx.clock.today();
      expect(await s.reports.netProfit(d, d), rs(4000));
      final dash = await s.dashboard.load();
      expect(dash.receivedToday, 0);
      expect(dash.outstanding, rs(4000));
      expect(dash.availableCash, 0);
    });

    test('cancelling a job returns its parts to stock and reverses cost', () async {
      final cust = await s.customers.create(name: 'Kamran', phone: '03451234567');
      final item = await s.inventory.saveItem(name: 'Wire 3/29', unit: 'm', purchasePriceMinor: rs(100), salePriceMinor: rs(160), openingQtyMilli: 50000);
      final job = await s.jobs.create(JobInput(customerId: cust, labourMinor: rs(1000)));
      await s.jobs.issuePart(job, itemId: item, qtyMilli: 10000);
      expect(await bal(s, '5000'), rs(1000));
      await expectLater(s.jobs.changeStatus(job, JobStatus.cancelled), throwsA(isA<ValidationException>()));
      await s.jobs.changeStatus(job, JobStatus.cancelled, cancelReason: 'Customer cancelled');
      expect((await s.inventory.list(query: 'Wire')).single['qty_milli'], 50000);
      expect(await bal(s, '5000'), 0);
    });

    test('no negative stock unless authorised', () async {
      final cust = await s.customers.create(name: 'Nadia', phone: '03011234567');
      final item = await s.inventory.saveItem(name: 'Fan capacitor', purchasePriceMinor: rs(150), salePriceMinor: rs(300), openingQtyMilli: 1000);
      final job = await s.jobs.create(JobInput(customerId: cust));
      await expectLater(s.jobs.issuePart(job, itemId: item, qtyMilli: 2000), throwsA(isA<BusinessException>()));
      await s.jobs.issuePart(job, itemId: item, qtyMilli: 2000, allowNegative: true); // owner has inventory.allow_negative
      expect((await s.inventory.list(query: 'Fan')).single['qty_milli'], -1000);
    });
  });

  group('Quotations', () {
    test('draft -> sent -> approved offline -> job and invoice', () async {
      final cust = await s.customers.create(name: 'Faisal', phone: '03121234567');
      final q = await s.quotations.save(customerId: cust, lines: [
        LineInput(kind: 'service', description: 'Solar panel installation', unitPriceMinor: rs(15000)),
        LineInput(kind: 'other', description: 'Mounting structure', unitPriceMinor: rs(9000)),
      ], discountMinor: rs(1000));
      expect((await s.quotations.get(q))['total_minor'], rs(23000));
      final copy = await s.quotations.duplicate(q);
      expect(copy, isNot(q));
      await s.quotations.markSent(q);
      await expectLater(s.quotations.recordDecision(q, approved: true, note: ''), throwsA(isA<ValidationException>()));
      await s.quotations.recordDecision(q, approved: true, note: 'Approved on phone call');
      expect((await s.quotations.get(q))['status'], QuoteStatus.approved);
      final job = await s.quotations.convertToJob(q);
      expect((await s.jobs.get(job))['quotation_id'], q);
      final inv = await s.quotations.convertToInvoice(q);
      expect((await s.invoices.get(inv))['total_minor'], rs(23000));
    });
  });

  group('Credit notes and refunds', () {
    test('returning a sold part puts it back in stock and reverses revenue', () async {
      final cust = await s.customers.create(name: 'Imran', phone: '03211231234');
      final item = await s.inventory.saveItem(name: 'LED bulb 12W', purchasePriceMinor: rs(250), salePriceMinor: rs(400), openingQtyMilli: 20000);
      final inv = await s.invoices.create(customerId: cust, lines: [
        LineInput(kind: 'part', description: 'LED bulb 12W', itemId: item, qtyMilli: 4000, unitPriceMinor: rs(400)),
      ]);
      await s.payments.receiveFromCustomer(customerId: cust, amountMinor: rs(1600), method: PayMethod.cash, invoiceId: inv, idempotencyKey: key());
      expect((await s.inventory.list(query: 'LED')).single['qty_milli'], 16000);
      final line = (await s.invoices.items(inv)).single;
      await s.invoices.creditNote(inv, lines: {line['id'] as String: 1000}, reason: 'One bulb faulty');
      expect((await s.inventory.list(query: 'LED')).single['qty_milli'], 17000);
      expect(await s.customers.balance(cust), -rs(400)); // customer now has Rs 400 credit
      await expectLater(s.payments.refundToCustomer(customerId: cust, amountMinor: rs(500), method: PayMethod.cash, idempotencyKey: key()),
          throwsA(isA<BusinessException>()));
      await s.payments.refundToCustomer(customerId: cust, amountMinor: rs(400), method: PayMethod.cash, idempotencyKey: key());
      expect(await s.customers.balance(cust), 0);
      final d = s.ctx.clock.today();
      // revenue 1600 - 400 returned = 1200; cost 3 x 250 = 750; profit 450
      expect(await s.reports.netProfit(d, d), rs(450));
      expect(await s.ledger.isBalanced(), isTrue);
    });
  });

  group('Accounts / khata', () {
    test('owner investment and transfers are not profit; expenses reduce it', () async {
      final d = s.ctx.clock.today();
      await s.accounts.ownerMoney(investment: true, amountMinor: rs(50000), method: PayMethod.cash, idempotencyKey: key());
      await s.accounts.transfer(fromAccountId: await accId(s, '1000'), toAccountId: await accId(s, '1010'), amountMinor: rs(20000), idempotencyKey: key());
      expect(await s.reports.netProfit(d, d), 0);
      await s.accounts.recordExpense(categoryAccountId: await accId(s, '5200'), amountMinor: rs(15000), method: PayMethod.bank, idempotencyKey: key());
      expect(await s.reports.netProfit(d, d), -rs(15000));
      expect(await s.accounts.totalMoney(), rs(35000));
      // cash cannot go below zero
      await expectLater(
          s.accounts.recordExpense(categoryAccountId: await accId(s, '5220'), amountMinor: rs(40000), method: PayMethod.cash, idempotencyKey: key()),
          throwsA(isA<BusinessException>()));
      await s.accounts.ownerMoney(investment: false, amountMinor: rs(5000), method: PayMethod.cash, idempotencyKey: key());
      expect(await s.reports.netProfit(d, d), -rs(15000));
    });

    test('daily closing records the difference and locks the day', () async {
      final d = s.ctx.clock.today();
      await s.accounts.ownerMoney(investment: true, amountMinor: rs(10000), method: PayMethod.cash, idempotencyKey: key());
      await s.accounts.closeDay(await accId(s, '1000'), d, rs(9950));
      expect(await bal(s, '1000'), rs(9950));
      expect(await bal(s, '5290'), rs(50));
      // a non-owner without the back-date permission cannot post into a closed day
      s.ctx.session = s.ctx.session!.copyWithout('finance.backdate');
      await expectLater(
          s.accounts.recordExpense(categoryAccountId: await accId(s, '5240'), amountMinor: rs(100), method: PayMethod.cash, idempotencyKey: key()),
          throwsA(isA<BusinessException>()));
    });
  });

  group('Suppliers and purchases', () {
    test('purchase on credit, part payment, return', () async {
      final sup = await s.suppliers.save(name: 'Hall Road Electric', phone: '04237654321');
      final item = await s.inventory.saveItem(name: 'MCB 32A', purchasePriceMinor: rs(450), salePriceMinor: rs(700));
      await s.accounts.ownerMoney(investment: true, amountMinor: rs(10000), method: PayMethod.cash, idempotencyKey: key());
      final p = await s.purchases.create(supplierId: sup, lines: [PurchaseLine(item, 20000, rs(450))], paidNowMinor: rs(4000), idempotencyKey: key());
      expect(p, isNotEmpty);
      expect(await s.ledger.supplierBalance(sup), rs(5000));
      expect((await s.inventory.list(query: 'MCB')).single['qty_milli'], 20000);
      await s.purchases.createReturn(supplierId: sup, lines: [PurchaseLine(item, 2000, rs(450))], originalPurchaseId: p);
      expect(await s.ledger.supplierBalance(sup), rs(4100));
      expect((await s.inventory.list(query: 'MCB')).single['qty_milli'], 18000);
      await s.payments.payToSupplier(supplierId: sup, amountMinor: rs(4100), method: PayMethod.cash, idempotencyKey: key());
      expect(await s.ledger.supplierBalance(sup), 0);
      expect(await s.ledger.isBalanced(), isTrue);
      expect(MoveType.purchase, 'purchase');
    });
  });

  group('Staff and payroll', () {
    test('advance deducted from salary; second payment for the month is blocked', () async {
      await s.accounts.ownerMoney(investment: true, amountMinor: rs(100000), method: PayMethod.cash, idempotencyKey: key());
      final st = await s.staff.save(name: 'Waqas', monthlySalaryMinor: rs(35000));
      await s.staff.giveAdvance(st, rs(5000), method: PayMethod.cash);
      expect(await s.ledger.staffAdvance(st), rs(5000));
      await s.staff.paySalary(st, period: '2026-12', grossMinor: rs(35000), advanceDeductMinor: rs(5000), method: PayMethod.cash);
      expect(await s.ledger.staffAdvance(st), 0);
      expect(await bal(s, '1000'), rs(100000 - 5000 - 30000));
      await expectLater(s.staff.paySalary(st, period: '2026-12', grossMinor: rs(35000), method: PayMethod.cash),
          throwsA(isA<BusinessException>()));
      final d = s.ctx.clock.today();
      expect(await s.reports.netProfit(d, d), -rs(35000));
    });
  });

  group('Reports', () {
    test('all 19 reports build without errors', () async {
      final cust = await s.customers.create(name: 'Report Test', phone: '03009998887');
      await s.invoices.create(customerId: cust, lines: [LineInput(kind: 'service', description: 'Plumbing', unitPriceMinor: rs(1500))]);
      final d = s.ctx.clock.today();
      for (final k in ReportService.keys) {
        final r = await s.reports.build(k, '2026-12-01', d);
        expect(r.toCsv(), isNotEmpty, reason: k);
      }
      expect(ReportService.keys.length, 19);
    });
  });
}
