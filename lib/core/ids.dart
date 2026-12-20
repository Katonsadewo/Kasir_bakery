import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// Primary key baru (UUID v4) yang dibuat di perangkat.
String newId() => _uuid.v4();

/// Jangan pernah diubah: semua id menu awal diturunkan dari nilai ini.
const _menuNamespace = '5d0c1c0e-6f0b-4c53-9a55-2f5b8f3f7a10';

/// Id menu awal (UUID v5) dari jenis data + nama, supaya sama di semua
/// perangkat. [kind]: stock, category, single, bundle, atau flavor.
String menuId(String kind, String name) =>
    _uuid.v5(_menuNamespace, '$kind:$name');
