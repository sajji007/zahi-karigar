import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/l10n/urdu.dart';

/// Every English text shown through tr('...') must have an Urdu entry, and
/// every {placeholder} must survive translation.
void main() {
  final lit = RegExp(r"""tr\(\s*'((?:\\.|[^'\\])*)'\s*\)""");
  final found = <String, String>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    for (final m in lit.allMatches(f.readAsStringSync())) {
      final s = m.group(1)!.replaceAll(r"\'", "'");
      if (!s.contains(r'$')) found[s] = f.path;
    }
  }

  test('every tr() text in lib/ has an Urdu translation', () {
    final missing = [for (final e in found.entries) if (!urdu.containsKey(e.key)) '${e.value}: ${e.key}'];
    expect(missing, isEmpty, reason: missing.join('\n'));
    expect(found.length, greaterThan(500));
  });

  test('placeholders and the typed word RESTORE are kept', () {
    final ph = RegExp(r'\{\w+\}');
    for (final e in urdu.entries) {
      expect(ph.allMatches(e.value).map((m) => m[0]).toSet(), ph.allMatches(e.key).map((m) => m[0]).toSet(), reason: e.key);
      if (e.key.contains('RESTORE')) expect(e.value, contains('RESTORE'), reason: e.key);
    }
  });

  test('label maps and messages with values are translated', () {
    L10n.lang = 'ur';
    addTearDown(() => L10n.lang = 'en');
    for (final m in [jobStatusLabels, jobTypeLabels, invoiceStatusLabels, quoteStatusLabels, payMethodLabels, customerTypeLabels, roleLabels]) {
      for (final v in m.values) {
        if (v == 'JazzCash' || v == 'Easypaisa') continue;
        expect(tr(v), isNot(v), reason: v);
      }
    }
    expect(tr('Not enough stock for Capacitor: available 2 pcs'), 'Capacitor کا اسٹاک کافی نہیں: صرف 2 pcs موجود ہے');
    expect(tr('Trial: 12 day(s) left'), 'آزمائشی مدت: 12 دن باقی');
    expect(tr('Some text nobody translated'), 'Some text nobody translated');
    L10n.lang = 'en';
    expect(tr('Customers'), 'Customers');
  });
}
