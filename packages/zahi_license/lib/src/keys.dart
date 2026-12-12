import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Generator-side key management. The private key file is encrypted with a
/// passphrase (PBKDF2-SHA256 + AES-256-GCM) and must never be copied into
/// any customer application or source repository.
class SigningKeys {
  static Future<SimpleKeyPair> generate() => Ed25519().newKeyPair();

  static Future<String> publicKeyBase64(SimpleKeyPair kp) async => base64Encode((await kp.extractPublicKey()).bytes);

  /// Short id derived from the public key, embedded in each licence.
  static Future<String> keyId(String publicKeyB64) async {
    final h = await Sha256().hash(base64Decode(publicKeyB64));
    return h.bytes.take(4).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<String> exportEncrypted(SimpleKeyPair kp, String passphrase) async {
    if (passphrase.length < 10) throw ArgumentError('Passphrase must be at least 10 characters');
    final seed = await kp.extractPrivateKeyBytes();
    final pub = await publicKeyBase64(kp);
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final key = await _kdf(passphrase, salt);
    final box = await AesGcm.with256bits().encrypt(seed, secretKey: key);
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'ZKKEY1',
      'kid': await keyId(pub),
      'public_key': pub,
      'kdf': 'pbkdf2-sha256',
      'iterations': 200000,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'cipher': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
  }

  static Future<(SimpleKeyPair, String kid, String publicKey)> importEncrypted(String fileText, String passphrase) async {
    final j = jsonDecode(fileText) as Map<String, Object?>;
    if (j['format'] != 'ZKKEY1') throw ArgumentError('Not a Zahi key file');
    final key = await _kdf(passphrase, base64Decode(j['salt'] as String), iterations: (j['iterations'] as num).toInt());
    final List<int> seed;
    try {
      seed = await AesGcm.with256bits().decrypt(
          SecretBox(base64Decode(j['cipher'] as String), nonce: base64Decode(j['nonce'] as String), mac: Mac(base64Decode(j['mac'] as String))),
          secretKey: key);
    } on SecretBoxAuthenticationError {
      throw ArgumentError('Wrong passphrase');
    }
    final kp = await Ed25519().newKeyPairFromSeed(seed);
    final pub = await publicKeyBase64(kp);
    if (pub != j['public_key']) throw ArgumentError('Key file is damaged');
    return (kp, j['kid'] as String, pub);
  }

  static Future<SecretKey> _kdf(String pass, List<int> salt, {int iterations = 200000}) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256).deriveKey(secretKey: SecretKey(utf8.encode(pass)), nonce: salt);
}
