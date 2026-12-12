// Prints the database schema as Markdown: dart run tool/schema_doc.dart > ../docs/DATABASE_SCHEMA.md
import 'package:zahi_karigar/data/schema.dart';

void main() {
  final out = StringBuffer()
    ..writeln('# Zahi Karigar database schema')
    ..writeln()
    ..writeln('Generated from `app/lib/data/schema.dart` by `app/tool/schema_doc.dart`. Do not edit by hand.')
    ..writeln()
    ..writeln('Schema versions: ${migrations.length}. SQLite, one file `zahi_karigar.db` in the app data folder.')
    ..writeln()
    ..writeln('Conventions: UUID text primary keys (ready for future cloud sync); money columns end in `_minor` (integer paisa);')
    ..writeln('quantities end in `_milli` (thousandths); business dates `yyyy-MM-dd` Asia/Karachi; timestamps ISO-8601 UTC.')
    ..writeln();
  for (var v = 0; v < migrations.length; v++) {
    out.writeln('## Version ${v + 1}');
    out.writeln();
    final tables = <String>[];
    for (final s in migrations[v]) {
      final m = RegExp(r'CREATE TABLE (\w+)').firstMatch(s);
      if (m != null) tables.add(m.group(1)!);
    }
    if (tables.isNotEmpty) {
      out.writeln('Tables (${tables.length}): ${tables.map((t) => '`$t`').join(', ')}');
      out.writeln();
    }
    out.writeln('```sql');
    for (final s in migrations[v]) {
      out.writeln('${s.replaceAll(RegExp(r'\n\s+'), '\n    ')};');
    }
    out.writeln('```');
    out.writeln();
  }
  out
    ..writeln('## Adding a migration')
    ..writeln()
    ..writeln('Append a new list of SQL statements to `migrations`. Never change a released one. On start the app copies the')
    ..writeln('database to a safety backup, runs each new step in one transaction, records it in `app_versions`, and on any')
    ..writeln('failure leaves the old database untouched and tells the user where the safety copy is (`test/migration_test.dart`).');
  // ignore: avoid_print
  print(out);
}
