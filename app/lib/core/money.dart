import 'package:intl/intl.dart';

/// All money is stored as integer paisa (1 PKR = 100 paisa).
/// Never use double for stored amounts.
class Money {
  Money._();

  static final NumberFormat _fmt = NumberFormat('#,##0', 'en_US');
  static final NumberFormat _fmt2 = NumberFormat('#,##0.00', 'en_US');

  /// Parses user text like "1,250", "1250.5", "Rs 99.99" into paisa.
  /// Throws [FormatException] on invalid input or more than 2 decimals.
  static int parse(String input) {
    var s = input.trim().replaceAll(',', '').replaceAll(RegExp(r'rs\.?|pkr', caseSensitive: false), '').trim();
    if (s.isEmpty) return 0;
    var negative = false;
    if (s.startsWith('-')) {
      negative = true;
      s = s.substring(1).trim();
    }
    final m = RegExp(r'^(\d{1,13})(?:\.(\d{0,2}))?$').firstMatch(s);
    if (m == null) throw FormatException('Invalid amount: $input');
    final whole = int.parse(m.group(1)!);
    final fracStr = (m.group(2) ?? '').padRight(2, '0');
    final frac = fracStr.isEmpty ? 0 : int.parse(fracStr);
    final v = whole * 100 + frac;
    return negative ? -v : v;
  }

  static int? tryParse(String input) {
    try {
      return parse(input);
    } on FormatException {
      return null;
    }
  }

  /// "Rs 1,250" or "Rs 1,250.50" (decimals only when non-zero).
  static String format(int paisa, {bool symbol = true}) {
    final neg = paisa < 0;
    final abs = paisa.abs();
    final s = abs % 100 == 0 ? _fmt.format(abs ~/ 100) : _fmt2.format(abs / 100);
    return '${neg ? '-' : ''}${symbol ? 'Rs ' : ''}$s';
  }

  /// Plain editable text, e.g. 125050 -> "1250.50", 125000 -> "1250".
  static String toInput(int paisa) {
    final neg = paisa < 0;
    final abs = paisa.abs();
    final w = abs ~/ 100, f = abs % 100;
    return '${neg ? '-' : ''}$w${f == 0 ? '' : '.${f.toString().padLeft(2, '0')}'}';
  }

  /// Percentage of an amount in basis points (1% = 100 bp), rounded half-up.
  static int percentBp(int paisa, int basisPoints) {
    final p = paisa * basisPoints;
    final q = p ~/ 10000;
    final r = (p % 10000).abs();
    if (r * 2 >= 10000) return p >= 0 ? q + 1 : q - 1;
    return q;
  }
}

/// Quantities are stored as integer thousandths (milli-units) so that
/// 1.5 metres of wire is 1500.
class Qty {
  Qty._();
  static const int one = 1000;

  static int parse(String input) {
    final s = input.trim().replaceAll(',', '');
    if (s.isEmpty) return 0;
    final m = RegExp(r'^(-?)(\d{1,9})(?:\.(\d{0,3}))?$').firstMatch(s);
    if (m == null) throw FormatException('Invalid quantity: $input');
    final v = int.parse(m.group(2)!) * 1000 + int.parse((m.group(3) ?? '').padRight(3, '0'));
    return m.group(1) == '-' ? -v : v;
  }

  static String format(int milli) {
    final neg = milli < 0;
    final a = milli.abs();
    final w = a ~/ 1000, f = a % 1000;
    var fs = f == 0 ? '' : '.${f.toString().padLeft(3, '0')}'.replaceAll(RegExp(r'0+$'), '');
    return '${neg ? '-' : ''}$w$fs';
  }

  /// qty(milli) * unit price(paisa) -> paisa, rounded half-up.
  static int lineTotal(int qtyMilli, int unitPaisa) {
    final p = qtyMilli * unitPaisa;
    final q = p ~/ 1000;
    final r = (p % 1000).abs();
    if (r * 2 >= 1000) return p >= 0 ? q + 1 : q - 1;
    return q;
  }
}
