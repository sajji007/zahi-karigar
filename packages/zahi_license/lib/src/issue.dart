import 'dart:convert';
import 'dart:math';

import 'license.dart';

/// Helpers shared by the License Generator app and the `zkl` command line.

/// A new random licence id such as ZKL-2026-3FA91C0D.
String newLicenseId({DateTime? now, Random? random}) {
  final r = random ?? Random.secure();
  final y = (now ?? DateTime.now()).toUtc().year;
  return 'ZKL-$y-${List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join().toUpperCase()}';
}

/// Expiry for a licence type starting at [from]. Lifetime has none.
/// Trial and timed use [days] (default 30 for timed, 14 for trial).
DateTime? expiryFor(String type, DateTime from, {int? days}) {
  final f = from.toUtc();
  switch (type) {
    case LicenseType.lifetime:
      return null;
    case LicenseType.monthly:
      return DateTime.utc(f.year, f.month + 1, f.day, 23, 59);
    case LicenseType.annual:
      return DateTime.utc(f.year + 1, f.month, f.day, 23, 59);
    case LicenseType.trial:
      return f.add(Duration(days: days ?? 14));
    default:
      return f.add(Duration(days: days ?? 30));
  }
}

/// One line of the issued-licences register (JSON lines file).
String registryLine(LicenseData data, {required String keyId}) =>
    jsonEncode({...data.toJson(), 'kid': keyId, 'logged_at': DateTime.now().toUtc().toIso8601String()});

/// Reads a register file's text back into licence records (bad lines skipped).
List<LicenseData> readRegistry(String text) {
  final out = <LicenseData>[];
  for (final line in const LineSplitter().convert(text)) {
    if (line.trim().isEmpty) continue;
    try {
      out.add(LicenseData.fromJson((jsonDecode(line) as Map).cast<String, Object?>()));
    } catch (_) {}
  }
  return out;
}
