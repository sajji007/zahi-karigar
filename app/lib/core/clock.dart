import 'package:intl/intl.dart';

/// Pakistan Standard Time is UTC+05:00 with no daylight saving, so a fixed
/// offset is exact for Asia/Karachi.
abstract class Clock {
  DateTime nowUtc();

  DateTime nowLocal() => nowUtc().add(const Duration(hours: 5));

  /// Business date (yyyy-MM-dd) in Asia/Karachi.
  String today() => dateKey(nowLocal());

  static String dateKey(DateTime localLike) =>
      DateFormat('yyyy-MM-dd').format(DateTime(localLike.year, localLike.month, localLike.day));

  /// ISO timestamp (UTC) for created_at / updated_at columns.
  String stamp() => nowUtc().toIso8601String();
}

class SystemClock extends Clock {
  @override
  DateTime nowUtc() => DateTime.now().toUtc();
}

class FixedClock extends Clock {
  DateTime current;
  FixedClock(this.current);
  @override
  DateTime nowUtc() => current;
  void advance(Duration d) => current = current.add(d);
}

/// Parses 'yyyy-MM-dd' into a DateTime (date only).
DateTime parseDateKey(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String addDays(String key, int days) => Clock.dateKey(parseDateKey(key).add(Duration(days: days)));
