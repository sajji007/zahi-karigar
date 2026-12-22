import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zahi_karigar/l10n/strings.dart';
import 'package:zahi_karigar/l10n/urdu.dart';
import 'package:zahi_karigar/ui/cards.dart';
import 'package:zahi_karigar/ui/shell.dart';

/// Every English text shown through tr('...') must have an Urdu entry, and
/// every {placeholder} must survive translation.
void main() {
  final lit = RegExp(r"""tr\(\s*'((?:\\.|[^'\\])*)'\s*\)""");
  final lit2 = RegExp(r'''tr\(\s*"((?:\\.|[^"\\])*)"\s*\)''');
  // Fixed lists of names shown through label() or tr(): filters, statuses, permissions, reports.
  final maps = RegExp(r"const (?:Map<String, String> )?\w+(?:Filters|Labels|Names) = (?:<String, String>)?\{(.*?)\};", dotAll: true);
  final values = RegExp(r":\s*'((?:\\.|[^'\\])*)'");
  const sameInUrdu = {'JazzCash', 'Easypaisa'};
  final found = <String, String>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    for (final m in lit.allMatches(f.readAsStringSync())) {
      final s = m.group(1)!.replaceAll(r"\'", "'");
      if (!s.contains(r'$')) found[s] = f.path;
    }
    for (final m in lit2.allMatches(f.readAsStringSync())) {
      found[m.group(1)!] = f.path;
    }
    for (final m in maps.allMatches(f.readAsStringSync())) {
      for (final v in values.allMatches(m.group(1)!)) {
        final s = v.group(1)!.replaceAll(r"\'", "'");
        if (!sameInUrdu.contains(s)) found[s] = f.path;
      }
    }
  }

  test('every tr() text in lib/ has an Urdu translation', () {
    final missing = [for (final e in found.entries) if (!urdu.containsKey(e.key)) '${e.value}: ${e.key}'];
    expect(missing, isEmpty, reason: missing.join('\n'));
    expect(found.length, greaterThan(500));
  });

  test('menu names and ready-made problems have an Urdu translation', () {
    final all = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', for (final n in navItems) n.label, for (final l in jobProblems.values) ...l, ...generalProblems];
    expect([for (final x in all) if (!urdu.containsKey(x)) x], isEmpty);
    expect(jobProblems.keys.where((k) => !serviceKeys.contains(k)), isEmpty);
  });

  test('dates and times read easily in both languages', () {
    addTearDown(() => L10n.lang = 'en');
    expect(niceDate('2026-12-02'), '2 Dec 2026');
    expect(niceDate('2026-12-12T16:05'), '12 Dec 2026, 4:05 PM');
    expect(niceDate('2026-12-12T00:30'), '12 Dec 2026, 12:30 AM');
    expect(niceDate(null), '');
    expect(niceDate('not a date'), 'not a date');
    Map<String, Object?> job(String due) => {'status': 'new', 'expected_date': due};
    expect(dueInfo(job('2026-12-10'), '2026-12-12')!.$1, 'Late by 2 day(s)');
    expect(dueInfo(job('2026-12-12'), '2026-12-12')!.$1, 'Today');
    expect(dueInfo(job('2027-01-01'), '2026-12-31')!.$1, 'Tomorrow');
    expect(dueInfo({'status': 'new'}, '2026-12-12'), isNull);
    L10n.lang = 'ur';
    expect(niceDate('2026-12-12T16:05'), '\u200F12 دسمبر 2026، شام 4:05');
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
