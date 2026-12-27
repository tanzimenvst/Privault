import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as dart_crypto;
import 'package:cryptography/cryptography.dart';

import '../models/vault_models.dart';

class VaultCryptoException implements Exception {
  final String message;
  const VaultCryptoException(this.message);

  @override
  String toString() => 'VaultCryptoException: $message';
}

class KdfParams {
  final int memoryKiB;
  final int iterations;
  final int parallelism;

  const KdfParams({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
  });

  /// Strong interactive defaults (16 MiB, 3 iterations, 2 lanes).
  /// Balanced for pure-Dart Argon2id across both Windows and Android mobile CPUs.
  static const KdfParams standard = KdfParams(
    memoryKiB: 16384,
    iterations: 3,
    parallelism: 2,
  );

  /// Lightweight parameters for PIN local wrap (rate-limited by app + OS keystore).
  static const KdfParams pinWrap = KdfParams(
    memoryKiB: 8192,
    iterations: 3,
    parallelism: 1,
  );

  /// Fast parameters strictly for automated unit tests.
  static const KdfParams testFast = KdfParams(
    memoryKiB: 256,
    iterations: 1,
    parallelism: 1,
  );
}

/// Argon2id-hardened LAN pairing & mutual-authentication keys cached in RAM
/// during an unlocked session (prevents offline GPU brute-force of UDP discovery
/// packets on shared Wi-Fi networks).
class LanAuthKeys {
  final String fingerprint;
  final Uint8List authKey;

  const LanAuthKeys({
    required this.fingerprint,
    required this.authKey,
  });
}

/// Binary container format `.privault` (version 1):
/// [0..3]   Magic bytes: "PVLT" (0x50 0x56 0x4C 0x54)
/// [4]      Format version: 0x01
/// [5]      KDF algorithm: 0x01 (Argon2id)
/// [6..9]   Argon2id memoryKiB (uint32 big-endian)
/// [10..11] Argon2id iterations (uint16 big-endian)
/// [12]     Argon2id parallelism (uint8)
/// [13..44] 32-byte random salt
/// [45..56] 12-byte random AES-256-GCM nonce
/// [57..N-17] Ciphertext (UTF-8 JSON)
/// [N-16..N-1] 16-byte GCM authentication tag
class VaultCrypto {
  static const List<int> magicBytes = [0x50, 0x56, 0x4C, 0x54]; // "PVLT"
  static const int formatVersion = 1;
  static const int kdfArgon2id = 1;
  static const int saltLength = 32;
  static const int nonceLength = 12;
  static const int macLength = 16;
  static const int headerLength = 4 + 1 + 1 + 4 + 2 + 1 + saltLength + nonceLength; // 57

  static final Random _secureRandom = Random.secure();

  static Uint8List randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _secureRandom.nextInt(256);
    }
    return out;
  }

  /// Checks whether bytes begin with the `.privault` magic header.
  static bool isPrivaultFile(Uint8List bytes) {
    if (bytes.length < headerLength + macLength) return false;
    for (var i = 0; i < magicBytes.length; i++) {
      if (bytes[i] != magicBytes[i]) return false;
    }
    return bytes[4] == formatVersion;
  }

  /// Derives Argon2id-hardened LAN pairing fingerprint & mutual HMAC auth key
  /// inside a background Isolate (cached once on unlock; never weak SHA-256).
  static Future<LanAuthKeys> deriveLanAuthKeys(
    String masterPassphrase, {
    KdfParams kdf = KdfParams.standard,
  }) async {
    return Isolate.run(() async {
      final domainSalt = Uint8List.fromList(
        dart_crypto.sha256.convert(utf8.encode('privault:lan-kdf-salt:v2')).bytes,
      );
      final argon2 = Argon2id(
        parallelism: kdf.parallelism,
        memory: kdf.memoryKiB,
        iterations: kdf.iterations,
        hashLength: 32,
      );
      final derived = await argon2.deriveKeyFromPassword(
        password: masterPassphrase,
        nonce: domainSalt,
      );
      final rootBytes = Uint8List.fromList(await derived.extractBytes());
      final fpDigest = dart_crypto.Hmac(dart_crypto.sha256, rootBytes)
          .convert(utf8.encode('lan-fingerprint'))
          .toString()
          .substring(0, 16);
      final authKeyBytes = Uint8List.fromList(
        dart_crypto.Hmac(dart_crypto.sha256, rootBytes)
            .convert(utf8.encode('lan-auth-key'))
            .bytes,
      );
      return LanAuthKeys(fingerprint: fpDigest, authKey: authKeyBytes);
    });
  }

  /// Computes an HMAC-SHA256 authentication response for LAN peer challenge-response.
  static String computeLanChallengeMac(
    Uint8List lanAuthKey,
    String challengeHex,
  ) {
    final hmac = dart_crypto.Hmac(dart_crypto.sha256, lanAuthKey);
    return hmac.convert(utf8.encode(challengeHex)).toString();
  }

  /// Encrypts [VaultData] into a self-contained `.privault` binary blob using
  /// Argon2id + AES-256-GCM inside a background Isolate so UI stays smooth.
  static Future<Uint8List> encryptVault({
    required VaultData vault,
    required String passphrase,
    KdfParams kdf = KdfParams.standard,
  }) async {
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(vault.toJson())));
    return encryptBytes(plaintext: plaintext, passphrase: passphrase, kdf: kdf);
  }

  /// Decrypts a `.privault` binary blob into [VaultData] using [passphrase].
  static Future<VaultData> decryptVault({
    required Uint8List encryptedBytes,
    required String passphrase,
  }) async {
    final plaintext = await decryptBytes(
      encryptedBytes: encryptedBytes,
      passphrase: passphrase,
    );
    try {
      final map = jsonDecode(utf8.decode(plaintext)) as Map<String, dynamic>;
      return VaultData.fromJson(map);
    } catch (e) {
      throw VaultCryptoException('Decrypted vault payload is corrupted: $e');
    }
  }

  /// Generic `.privault` encryption for arbitrary UTF-8 or binary payloads.
  static Future<Uint8List> encryptBytes({
    required Uint8List plaintext,
    required String passphrase,
    KdfParams kdf = KdfParams.standard,
  }) async {
    if (passphrase.isEmpty) {
      throw const VaultCryptoException('Passphrase cannot be empty.');
    }
    final salt = randomBytes(saltLength);
    final nonce = randomBytes(nonceLength);

    return Isolate.run(() async {
      final argon2 = Argon2id(
        parallelism: kdf.parallelism,
        memory: kdf.memoryKiB,
        iterations: kdf.iterations,
        hashLength: 32,
      );
      final secretKey = await argon2.deriveKeyFromPassword(
        password: passphrase,
        nonce: salt,
      );
      final aesGcm = AesGcm.with256bits();
      final header = _buildHeader(
        kdf: kdf,
        salt: salt,
        nonce: nonce,
      );
      final box = await aesGcm.encrypt(
        plaintext,
        secretKey: secretKey,
        nonce: nonce,
        aad: header,
      );

      final builder = BytesBuilder(copy: false)
        ..add(header)
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      return builder.toBytes();
    });
  }

  /// Generic `.privault` decryption with authenticated header verification (AAD).
  static Future<Uint8List> decryptBytes({
    required Uint8List encryptedBytes,
    required String passphrase,
  }) async {
    if (passphrase.isEmpty) {
      throw const VaultCryptoException('Passphrase cannot be empty.');
    }
    if (!isPrivaultFile(encryptedBytes)) {
      throw const VaultCryptoException(
        'Invalid or unsupported .privault file format.',
      );
    }

    final header = Uint8List.sublistView(encryptedBytes, 0, headerLength);
    final bd = ByteData.sublistView(header);
    final kdfId = header[5];
    if (kdfId != kdfArgon2id) {
      throw VaultCryptoException('Unsupported KDF type: $kdfId');
    }
    final memoryKiB = bd.getUint32(6, Endian.big);
    final iterations = bd.getUint16(10, Endian.big);
    final parallelism = header[12];
    final salt = Uint8List.fromList(header.sublist(13, 13 + saltLength));
    final nonce = Uint8List.fromList(header.sublist(45, 45 + nonceLength));

    final cipherEnd = encryptedBytes.length - macLength;
    final cipherText = Uint8List.fromList(
      encryptedBytes.sublist(headerLength, cipherEnd),
    );
    final macBytes = Uint8List.fromList(encryptedBytes.sublist(cipherEnd));
    final aadCopy = Uint8List.fromList(header);

    return Isolate.run(() async {
      final argon2 = Argon2id(
        parallelism: parallelism,
        memory: memoryKiB,
        iterations: iterations,
        hashLength: 32,
      );
      final secretKey = await argon2.deriveKeyFromPassword(
        password: passphrase,
        nonce: salt,
      );
      final aesGcm = AesGcm.with256bits();
      final box = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));
      try {
        final clear = await aesGcm.decrypt(
          box,
          secretKey: secretKey,
          aad: aadCopy,
        );
        return Uint8List.fromList(clear);
      } on SecretBoxAuthenticationError {
        throw const VaultCryptoException(
          'Incorrect passphrase or corrupted/tampered vault file.',
        );
      }
    });
  }

  /// Wraps a string secret (e.g. Master Passphrase) using a local PIN.
  static Future<String> wrapSecretWithPin({
    required String secret,
    required String pin,
    KdfParams kdf = KdfParams.pinWrap,
  }) async {
    final encrypted = await encryptBytes(
      plaintext: Uint8List.fromList(utf8.encode(secret)),
      passphrase: pin,
      kdf: kdf,
    );
    return base64Encode(encrypted);
  }

  /// Unwraps a previously PIN-wrapped secret string.
  static Future<String> unwrapSecretWithPin({
    required String wrappedBase64,
    required String pin,
  }) async {
    final bytes = base64Decode(wrappedBase64);
    final clear = await decryptBytes(encryptedBytes: bytes, passphrase: pin);
    return utf8.decode(clear);
  }

  static Uint8List _buildHeader({
    required KdfParams kdf,
    required Uint8List salt,
    required Uint8List nonce,
  }) {
    final header = Uint8List(headerLength);
    final bd = ByteData.sublistView(header);
    for (var i = 0; i < magicBytes.length; i++) {
      header[i] = magicBytes[i];
    }
    header[4] = formatVersion;
    header[5] = kdfArgon2id;
    bd.setUint32(6, kdf.memoryKiB, Endian.big);
    bd.setUint16(10, kdf.iterations, Endian.big);
    header[12] = kdf.parallelism;
    header.setRange(13, 13 + saltLength, salt);
    header.setRange(45, 45 + nonceLength, nonce);
    return header;
  }

  /// Generates a strong random password with configurable character sets.
  static String generatePassword({
    int length = 18,
    bool uppercase = true,
    bool lowercase = true,
    bool digits = true,
    bool symbols = true,
  }) {
    const upperChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lowerChars = 'abcdefghijkmnopqrstuvwxyz';
    const digitChars = '23456789';
    const symbolChars = '!@#\$%^&*()-_=+[]{}';

    final pools = <String>[];
    if (uppercase) pools.add(upperChars);
    if (lowercase) pools.add(lowerChars);
    if (digits) pools.add(digitChars);
    if (symbols) pools.add(symbolChars);
    if (pools.isEmpty) pools.add(lowerChars + digitChars);

    final allChars = pools.join();
    final chars = <String>[];
    // Guarantee at least one character from each enabled pool
    for (final pool in pools) {
      if (chars.length < length) {
        chars.add(pool[_secureRandom.nextInt(pool.length)]);
      }
    }
    while (chars.length < length) {
      chars.add(allChars[_secureRandom.nextInt(allChars.length)]);
    }
    // Fisher-Yates shuffle with secure random
    for (var i = chars.length - 1; i > 0; i--) {
      final j = _secureRandom.nextInt(i + 1);
      final tmp = chars[i];
      chars[i] = chars[j];
      chars[j] = tmp;
    }
    return chars.join();
  }
}
