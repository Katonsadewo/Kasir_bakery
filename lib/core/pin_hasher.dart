import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// PIN tidak pernah disimpan mentah: PBKDF2-HMAC-SHA256 dengan salt acak.
const _iterations = 10000;

final _pinPattern = RegExp(r'^\d{4,6}$');

/// PIN harus 4 sampai 6 angka.
bool isValidPin(String pin) => _pinPattern.hasMatch(pin);

String newPinSalt() {
  final random = Random.secure();
  return base64Encode(List<int>.generate(16, (_) => random.nextInt(256)));
}

/// Jumlah putaran ikut disimpan supaya bisa dinaikkan tanpa merusak PIN lama.
String hashPin(String pin, String salt, {int iterations = _iterations}) {
  final hmac = Hmac(sha256, utf8.encode(pin));
  // Satu blok (32 byte) cukup, jadi indeks blok selalu 1.
  var block = hmac.convert([...base64Decode(salt), 0, 0, 0, 1]).bytes;
  final result = Uint8List.fromList(block);
  for (var i = 1; i < iterations; i++) {
    block = hmac.convert(block).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= block[j];
    }
  }
  return '$iterations:${base64Encode(result)}';
}

bool verifyPin(String pin, String salt, String storedHash) {
  final iterations = int.parse(storedHash.split(':').first);
  final actual = hashPin(pin, salt, iterations: iterations);
  if (actual.length != storedHash.length) return false;
  var diff = 0;
  for (var i = 0; i < actual.length; i++) {
    diff |= actual.codeUnitAt(i) ^ storedHash.codeUnitAt(i);
  }
  return diff == 0;
}
