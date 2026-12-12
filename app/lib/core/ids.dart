import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// Stable unique record id (UUID v4) used as primary key everywhere so that
/// records can later be synchronised between devices without clashes.
String newId() => _uuid.v4();
