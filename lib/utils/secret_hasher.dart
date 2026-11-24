import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

/// One-way hashing of small secrets (the app unlock PIN, the admin signup
/// code), so Firestore never holds them as readable text. PBKDF2 with
/// HMAC-SHA256: a random salt per secret and many rounds, which makes guessing
/// from a stolen hash slow. The hash can not be turned back into the secret;
/// to check a secret it is hashed again with the same salt and compared.
class SecretHasher {
  SecretHasher._();

  // Rounds of HMAC-SHA256 per hash. Enough to slow guessing down, still quick
  // on a phone.
  static const int _rounds = 10000;

  /// A new random salt (16 bytes, base64).
  static String newSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64UrlEncode(bytes);
  }

  /// The hash of [secret] with [salt] (32 bytes, base64).
  static String hash(String secret, String salt) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    // PBKDF2 block 1: U1 = HMAC(secret, salt + 0x00000001), then each next U is
    // the HMAC of the one before, and all are XOR-ed together
    var u = hmac.convert([...utf8.encode(salt), 0, 0, 0, 1]).bytes;
    final result = List<int>.from(u);
    for (var i = 1; i < _rounds; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < result.length; j++) {
        result[j] ^= u[j];
      }
    }
    return base64UrlEncode(result);
  }

  /// True when [secret] hashed with [salt] gives [expectedHash]. The two are
  /// compared in full whatever the first difference is.
  static bool matches(String secret, String salt, String expectedHash) {
    final actual = hash(secret, salt);
    if (actual.length != expectedHash.length) return false;
    var difference = 0;
    for (var i = 0; i < actual.length; i++) {
      difference |= actual.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
    }
    return difference == 0;
  }
}
