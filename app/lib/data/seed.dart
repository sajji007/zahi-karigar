import 'package:sqflite_common/sqlite_api.dart';

import '../core/clock.dart';
import '../core/ids.dart';
import '../core/permissions.dart';

/// System ledger account codes used by the business logic.
class Acc {
  Acc._();
  static const cash = '1000';
  static const bank = '1010';
  static const jazzcash = '1020';
  static const easypaisa = '1021';
  static const receivable = '1100';
  static const inventory = '1200';
  static const staffAdvances = '1300';
  static const payable = '2000';
  static const taxPayable = '2100';
  static const ownerCapital = '3000';
  static const ownerDrawings = '3100';
  static const openingEquity = '3900';
  static const revenueService = '4000';
  static const revenueParts = '4010';
  static const revenueTransport = '4020';
  static const otherIncome = '4090';
  static const discounts = '4900';
  static const salesReturns = '4910';
  static const cogs = '5000';
  static const salary = '5100';
  static const commission = '5110';
  static const stockLoss = '5280';
  static const cashDifference = '5290';
}

const defaultCategories = <List<String>>[
  ['Electrician', 'الیکٹریشن'],
  ['Plumber', 'پلمبر'],
  ['AC Technician', 'اے سی ٹیکنیشن'],
  ['Refrigerator Technician', 'فریج ٹیکنیشن'],
  ['Solar Technician', 'سولر ٹیکنیشن'],
  ['Auto Mechanic', 'آٹو مکینک'],
  ['Motorcycle Mechanic', 'موٹر سائیکل مکینک'],
  ['Carpenter', 'کارپینٹر'],
  ['Painter', 'پینٹر'],
  ['Welder', 'ویلڈر'],
  ['Mobile Repair', 'موبائل ریپئر'],
  ['Computer Repair', 'کمپیوٹر ریپئر'],
  ['CCTV Technician', 'سی سی ٹی وی ٹیکنیشن'],
  ['Home Appliance Repair', 'گھریلو آلات کی مرمت'],
  ['Construction Services', 'تعمیراتی خدمات'],
  ['Water Filtration Services', 'واٹر فلٹریشن خدمات'],
  ['Generator Repair', 'جنریٹر ریپئر'],
  ['Industrial Machinery Repair', 'صنعتی مشینری کی مرمت'],
  ['Cleaning Services', 'صفائی کی خدمات'],
  ['Transport Services', 'ٹرانسپورٹ خدمات'],
  ['Tailoring Services', 'سلائی کی خدمات'],
  ['General Maintenance', 'جنرل مینٹیننس'],
  ['Other Services', 'دیگر خدمات'],
];

/// [code, name, urdu, kind, subtype]
const defaultAccounts = <List<String>>[
  [Acc.cash, 'Cash in Hand', 'نقد رقم', 'asset', 'cash'],
  [Acc.bank, 'Bank Account', 'بینک اکاؤنٹ', 'asset', 'bank'],
  [Acc.jazzcash, 'JazzCash', 'جاز کیش', 'asset', 'wallet'],
  [Acc.easypaisa, 'Easypaisa', 'ایزی پیسہ', 'asset', 'wallet'],
  [Acc.receivable, 'Customer Receivables', 'گاہکوں سے وصولی', 'asset', 'receivable'],
  [Acc.inventory, 'Stock / Inventory', 'اسٹاک', 'asset', 'inventory'],
  [Acc.staffAdvances, 'Staff Advances', 'عملے کو ایڈوانس', 'asset', 'staff_advance'],
  [Acc.payable, 'Supplier Payables', 'سپلائرز کو ادائیگی', 'liability', 'payable'],
  [Acc.taxPayable, 'Tax Payable', 'قابل ادا ٹیکس', 'liability', 'tax'],
  [Acc.ownerCapital, 'Owner Capital / Investment', 'مالک کی سرمایہ کاری', 'equity', 'capital'],
  [Acc.ownerDrawings, 'Owner Drawings', 'مالک کی نکاسی', 'equity', 'drawings'],
  [Acc.openingEquity, 'Opening Balances', 'ابتدائی بیلنس', 'equity', 'opening'],
  [Acc.revenueService, 'Service / Labour Income', 'لیبر آمدنی', 'income', 'revenue_service'],
  [Acc.revenueParts, 'Parts Sales', 'پرزہ جات کی فروخت', 'income', 'revenue_parts'],
  [Acc.revenueTransport, 'Transport Charges', 'ٹرانسپورٹ چارجز', 'income', 'revenue_transport'],
  [Acc.otherIncome, 'Other Income', 'دیگر آمدنی', 'income', 'other_income'],
  [Acc.discounts, 'Discounts Given', 'دی گئی رعایت', 'income', 'discount'],
  [Acc.salesReturns, 'Sales Returns / Credit Notes', 'واپسی / کریڈٹ نوٹ', 'income', 'sales_return'],
  [Acc.cogs, 'Cost of Parts Used', 'استعمال شدہ پرزوں کی لاگت', 'expense', 'cogs'],
  [Acc.salary, 'Salaries', 'تنخواہیں', 'expense', 'salary'],
  [Acc.commission, 'Commission', 'کمیشن', 'expense', 'commission'],
  ['5200', 'Shop Rent', 'دکان کا کرایہ', 'expense', 'expense_category'],
  ['5210', 'Electricity & Utilities', 'بجلی و یوٹیلیٹیز', 'expense', 'expense_category'],
  ['5220', 'Fuel & Travel', 'پیٹرول و سفر', 'expense', 'expense_category'],
  ['5230', 'Tools & Equipment', 'اوزار و آلات', 'expense', 'expense_category'],
  ['5240', 'Mobile & Internet', 'موبائل و انٹرنیٹ', 'expense', 'expense_category'],
  ['5250', 'Food & Tea', 'کھانا و چائے', 'expense', 'expense_category'],
  ['5260', 'Shop Repairs & Maintenance', 'دکان کی مرمت', 'expense', 'expense_category'],
  ['5270', 'Marketing & Printing', 'تشہیر و پرنٹنگ', 'expense', 'expense_category'],
  [Acc.stockLoss, 'Stock Loss / Damage', 'اسٹاک کا نقصان', 'expense', 'stock_loss'],
  [Acc.cashDifference, 'Cash Short / Over', 'نقد کی کمی بیشی', 'expense', 'cash_difference'],
  ['5299', 'Miscellaneous', 'متفرق', 'expense', 'expense_category'],
];

const defaultSequences = <List<Object>>[
  ['customer', 'CUS-', 1],
  ['supplier', 'SUP-', 1],
  ['staff', 'STF-', 1],
  ['item', 'ITM-', 1],
  ['job', 'JOB-', 1],
  ['quotation', 'QT-', 1],
  ['invoice', 'INV-', 1],
  ['credit_note', 'CN-', 1],
  ['receipt', 'RCP-', 1],
  ['voucher', 'PV-', 1],
  ['purchase', 'PUR-', 1],
  ['purchase_return', 'PRT-', 1],
  ['journal', 'JV-', 1],
  ['warranty', 'WC-', 1],
];

const roleNames = {
  'owner': 'Owner',
  'manager': 'Manager',
  'accountant': 'Accountant',
  'receptionist': 'Receptionist',
  'technician': 'Technician',
};

/// Default WhatsApp/SMS templates. Placeholders in {braces} are replaced.
const defaultTemplates = <String, Map<String, String>>{
  'booking_confirmation': {
    'en': 'Dear {customer}, your booking {job_no} with {business} is confirmed for {date}. For help call {business_phone}.',
    'ur': 'محترم {customer}، {business} کے ساتھ آپ کی بکنگ {job_no} مورخہ {date} کے لیے کنفرم ہے۔ رابطہ: {business_phone}',
  },
  'technician_assigned': {
    'en': 'Dear {customer}, technician {technician} ({technician_phone}) has been assigned to your job {job_no}.',
    'ur': 'محترم {customer}، آپ کے کام {job_no} کے لیے ٹیکنیشن {technician} ({technician_phone}) مقرر کیا گیا ہے۔',
  },
  'quotation': {
    'en': 'Dear {customer}, your quotation {quote_no} from {business} is Rs {amount}, valid until {valid_until}.',
    'ur': 'محترم {customer}، {business} کی طرف سے آپ کا کوٹیشن {quote_no} کل {amount} روپے ہے، جو {valid_until} تک کارآمد ہے۔',
  },
  'job_completed': {
    'en': 'Dear {customer}, your job {job_no} is completed. Total Rs {amount}, balance Rs {balance}. Thank you, {business}.',
    'ur': 'محترم {customer}، آپ کا کام {job_no} مکمل ہو گیا ہے۔ کل {amount} روپے، بقایا {balance} روپے۔ شکریہ، {business}',
  },
  'invoice': {
    'en': 'Dear {customer}, invoice {invoice_no} dated {date}: total Rs {amount}, paid Rs {paid}, balance Rs {balance}. {business}',
    'ur': 'محترم {customer}، بل {invoice_no} مورخہ {date}: کل {amount} روپے، ادا شدہ {paid} روپے، بقایا {balance} روپے۔ {business}',
  },
  'payment_received': {
    'en': 'Dear {customer}, we received Rs {amount} (receipt {receipt_no}). Remaining balance Rs {balance}. Thank you, {business}.',
    'ur': 'محترم {customer}، ہمیں {amount} روپے موصول ہوئے (رسید {receipt_no})۔ بقایا {balance} روپے۔ شکریہ، {business}',
  },
  'payment_reminder': {
    'en': 'Dear {customer}, a balance of Rs {balance} is pending with {business}. Kindly clear it at your convenience. Thank you.',
    'ur': 'محترم {customer}، {business} کے ساتھ آپ کا {balance} روپے بقایا ہے۔ براہ کرم سہولت سے ادا کر دیں۔ شکریہ',
  },
  'warranty_expiry': {
    'en': 'Dear {customer}, the warranty for {item} expires on {date}. Contact {business} at {business_phone} for service.',
    'ur': 'محترم {customer}، {item} کی وارنٹی {date} کو ختم ہو رہی ہے۔ سروس کے لیے {business} سے {business_phone} پر رابطہ کریں۔',
  },
  'next_service': {
    'en': 'Dear {customer}, your {item} is due for service on {date}. Reply to book a visit. {business}',
    'ur': 'محترم {customer}، آپ کے {item} کی سروس {date} کو ہونی ہے۔ وزٹ بُک کرنے کے لیے جواب دیں۔ {business}',
  },
  'feedback_request': {
    'en': 'Dear {customer}, thank you for choosing {business}. How was our service on job {job_no}? Your feedback helps us improve.',
    'ur': 'محترم {customer}، {business} کو منتخب کرنے کا شکریہ۔ کام {job_no} پر ہماری سروس کیسی رہی؟ آپ کی رائے ہمارے لیے اہم ہے۔',
  },
};

Future<void> seedIfNeeded(Database db, Clock clock) async {
  final seeded = await db.query('settings', where: 'key = ?', whereArgs: ['seeded']);
  if (seeded.isNotEmpty) return;
  final now = clock.stamp();
  await db.transaction((t) async {
    for (final s in defaultSequences) {
      await t.insert('sequences', {'name': s[0], 'prefix': s[1], 'next_value': s[2]});
    }
    for (final a in defaultAccounts) {
      await t.insert('ledger_accounts', {
        'id': newId(), 'code': a[0], 'name': a[1], 'name_ur': a[2], 'kind': a[3], 'subtype': a[4],
        'is_system': a[4] == 'expense_category' ? 0 : 1, 'active': 1, 'created_at': now,
      });
    }
    var order = 0;
    for (final c in defaultCategories) {
      await t.insert('service_categories', {
        'id': newId(), 'name_en': c[0], 'name_ur': c[1], 'active': 1, 'sort_order': order++,
        'created_at': now, 'updated_at': now,
      });
    }
    final defaults = Perm.defaults();
    for (final entry in roleNames.entries) {
      final id = newId();
      await t.insert('roles', {'id': id, 'code': entry.key, 'name': entry.value, 'is_system': 1, 'created_at': now});
      for (final perm in defaults[entry.key]!) {
        await t.insert('role_permissions', {'role_id': id, 'permission': perm});
      }
    }
    for (final e in defaultTemplates.entries) {
      for (final l in e.value.entries) {
        await t.insert('message_templates', {'key': e.key, 'lang': l.key, 'body': l.value, 'updated_at': now});
      }
    }
    await t.insert('settings', {'key': 'seeded', 'value': now});
  });
}
