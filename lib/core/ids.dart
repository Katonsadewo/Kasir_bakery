import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// Primary key baru (UUID v4) yang dibuat di perangkat.
String newId() => _uuid.v4();
