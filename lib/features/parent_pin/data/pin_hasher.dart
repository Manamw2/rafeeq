import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Hashes and verifies 4-digit parent PINs using PBKDF2-HMAC-SHA256
/// with a random 16-byte salt. Plaintext PINs are never persisted.
class PinHasher {
  PinHasher({
    Random? random,
    this.iterations = defaultIterations,
  }) : _random = random ?? Random.secure();

  static const String _version = 'v1';
  static const int _saltBytes = 16;
  static const int _keyBytes = 32;
  static const int defaultIterations = 10000;

  final Random _random;
  final int iterations;

  static bool isValidPin(String pin) {
    return pin.length == 4 && RegExp(r'^\d{4}$').hasMatch(pin);
  }

  String hashPin(String pin) {
    if (!isValidPin(pin)) {
      throw ArgumentError.value(pin, 'pin', 'PIN must be exactly 4 digits.');
    }

    final salt = Uint8List(_saltBytes);
    for (var i = 0; i < _saltBytes; i++) {
      salt[i] = _random.nextInt(256);
    }

    final derived = _pbkdf2Sha256(
      password: utf8.encode(pin),
      salt: salt,
      iterations: iterations,
      keyLength: _keyBytes,
    );

    return '$_version:$iterations:${_bytesToHex(salt)}:${_bytesToHex(derived)}';
  }

  bool verifyPin(String pin, String storedHash) {
    if (!isValidPin(pin)) return false;

    final parts = storedHash.split(':');
    if (parts.length != 4 || parts[0] != _version) {
      return false;
    }

    final parsedIterations = int.tryParse(parts[1]);
    if (parsedIterations == null || parsedIterations <= 0) {
      return false;
    }

    final salt = _hexToBytes(parts[2]);
    final expected = _hexToBytes(parts[3]);
    if (salt == null || expected == null || expected.isEmpty) {
      return false;
    }

    final actual = _pbkdf2Sha256(
      password: utf8.encode(pin),
      salt: salt,
      iterations: parsedIterations,
      keyLength: expected.length,
    );

    return _constantTimeEquals(actual, expected);
  }

  Uint8List _pbkdf2Sha256({
    required List<int> password,
    required Uint8List salt,
    required int iterations,
    required int keyLength,
  }) {
    final hmac = Hmac(sha256, password);
    const hashLength = 32;
    final blockCount = (keyLength + hashLength - 1) ~/ hashLength;
    final output = Uint8List(blockCount * hashLength);

    for (var block = 1; block <= blockCount; block++) {
      final saltWithIndex = Uint8List(salt.length + 4)
        ..setAll(0, salt)
        ..[salt.length] = (block >> 24) & 0xff
        ..[salt.length + 1] = (block >> 16) & 0xff
        ..[salt.length + 2] = (block >> 8) & 0xff
        ..[salt.length + 3] = block & 0xff;

      var u = Uint8List.fromList(hmac.convert(saltWithIndex).bytes);
      final t = Uint8List.fromList(u);

      for (var i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < t.length; j++) {
          t[j] ^= u[j];
        }
      }

      output.setRange((block - 1) * hashLength, block * hashLength, t);
    }

    return Uint8List.sublistView(output, 0, keyLength);
  }

  String _bytesToHex(Uint8List bytes) {
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  Uint8List? _hexToBytes(String hex) {
    if (hex.length.isOdd) return null;
    final bytes = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < hex.length; i += 2) {
      final parsed = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (parsed == null) return null;
      bytes[i ~/ 2] = parsed;
    }
    return bytes;
  }

  bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
