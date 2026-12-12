import 'dart:convert';

import 'package:cryptography/cryptography.dart';

const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O/1/I to avoid confusion

/// Turns a raw platform identifier into a short code the customer can read
/// over the phone: e.g. "K7QM-2HXA-9PZT-4RBC".
Future<String> deviceCodeFrom(String rawId) async {
  final h = await Sha256().hash(utf8.encode('zahi-karigar-device:$rawId'));
  final b = h.bytes;
  final out = StringBuffer();
  for (var i = 0; i < 16; i++) {
    if (i > 0 && i % 4 == 0) out.write('-');
    out.write(_alphabet[b[i] % _alphabet.length]);
  }
  return out.toString();
}

bool isValidDeviceCode(String code) => code == '*' || RegExp(r'^[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}$').hasMatch(code);
