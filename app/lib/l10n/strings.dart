import 'urdu.dart';

/// Very small translation layer. Screens write English text through [tr];
/// when the language is Urdu the matching entry in [urdu] is shown.
/// A test (test/l10n_test.dart) checks that every tr() text used in the UI has an Urdu entry.
class L10n {
  L10n._();
  static String lang = 'en';
  static bool get isUrdu => lang == 'ur';
}

String tr(String en) {
  if (!L10n.isUrdu) return en;
  final hit = urdu[en];
  if (hit != null) return hit;
  for (final (re, ur) in urduPatterns) {
    final m = re.firstMatch(en);
    if (m != null) {
      var out = ur;
      for (var i = 1; i <= m.groupCount; i++) {
        out = out.replaceAll('{$i}', m.group(i) ?? '');
      }
      return out;
    }
  }
  return en;
}

/// Picks the Urdu or English name column from a row (e.g. categories).
String trName(Map<String, Object?> row, {String en = 'name', String ur = 'name_ur'}) {
  if (L10n.isUrdu) {
    final u = row[ur] as String?;
    if (u != null && u.isNotEmpty) return u;
  }
  return (row[en] ?? '') as String;
}

const jobStatusLabels = {
  'new': 'New', 'scheduled': 'Scheduled', 'assigned': 'Assigned', 'inspection': 'Under inspection',
  'quotation_pending': 'Quotation pending', 'approval_pending': 'Waiting for approval', 'in_progress': 'In progress',
  'waiting_parts': 'Waiting for parts', 'completed': 'Completed', 'delivered': 'Delivered', 'cancelled': 'Cancelled',
};
const jobTypeLabels = {'visit': 'Home / site visit', 'workshop': 'Workshop repair', 'remote': 'Remote support'};
const invoiceStatusLabels = {
  'issued': 'Unpaid', 'partially_paid': 'Partly paid', 'paid': 'Paid', 'credited': 'Returned', 'void': 'Cancelled',
};
const quoteStatusLabels = {'draft': 'Draft', 'sent': 'Sent', 'approved': 'Approved', 'rejected': 'Rejected', 'expired': 'Expired'};
const payMethodLabels = {
  'cash': 'Cash', 'bank': 'Bank transfer', 'jazzcash': 'JazzCash', 'easypaisa': 'Easypaisa', 'credit': 'Credit (pay later)', 'other': 'Other',
};
const customerTypeLabels = {'home': 'Home', 'business': 'Business', 'industrial': 'Industrial'};
const roleLabels = {'owner': 'Owner', 'manager': 'Manager', 'accountant': 'Accountant', 'receptionist': 'Receptionist', 'technician': 'Technician'};

String label(Map<String, String> m, Object? key) => tr(m[key] ?? '$key');
