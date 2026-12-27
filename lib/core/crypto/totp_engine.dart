import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as dart_crypto;

enum TotpAlgorithm {
  sha1,
  sha256,
  sha512;

  String get label {
    switch (this) {
      case TotpAlgorithm.sha1:
        return 'SHA-1';
      case TotpAlgorithm.sha256:
        return 'SHA-256';
      case TotpAlgorithm.sha512:
        return 'SHA-512';
    }
  }

  String get uriValue {
    switch (this) {
      case TotpAlgorithm.sha1:
        return 'SHA1';
      case TotpAlgorithm.sha256:
        return 'SHA256';
      case TotpAlgorithm.sha512:
        return 'SHA512';
    }
  }

  static TotpAlgorithm fromString(String? raw) {
    final normalized = (raw ?? 'SHA1').toUpperCase().replaceAll('-', '').trim();
    switch (normalized) {
      case 'SHA256':
        return TotpAlgorithm.sha256;
      case 'SHA512':
        return TotpAlgorithm.sha512;
      default:
        return TotpAlgorithm.sha1;
    }
  }
}

class TotpException implements Exception {
  final String message;
  const TotpException(this.message);

  @override
  String toString() => 'TotpException: $message';
}

class TotpConfig {
  final String secret; // Normalized uppercase Base32 without spaces/hyphens
  final TotpAlgorithm algorithm;
  final int digits;
  final int period;
  final String issuer;
  final String account;

  const TotpConfig({
    required this.secret,
    this.algorithm = TotpAlgorithm.sha1,
    this.digits = 6,
    this.period = 30,
    this.issuer = '',
    this.account = '',
  });

  /// Parses either a standard `otpauth://totp/...` URI (from QR scan or paste)
  /// or a raw Base32 setup key string.
  factory TotpConfig.parse(
    String rawInput, {
    TotpAlgorithm defaultAlgorithm = TotpAlgorithm.sha1,
    int defaultDigits = 6,
    int defaultPeriod = 30,
    String defaultIssuer = '',
    String defaultAccount = '',
  }) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const TotpException('Setup key or otpauth:// URI cannot be empty.');
    }

    if (trimmed.toLowerCase().startsWith('otpauth://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null) {
        throw const TotpException('Invalid otpauth:// URI format.');
      }
      if (uri.host.toLowerCase() != 'totp') {
        throw TotpException(
          'Only TOTP authenticators are supported (got "${uri.host}").',
        );
      }

      final params = uri.queryParameters;
      final rawSecret = params['secret'];
      if (rawSecret == null || rawSecret.trim().isEmpty) {
        throw const TotpException('Missing "secret" parameter in otpauth URI.');
      }

      final normalizedSecret = TotpEngine.normalizeBase32(rawSecret);
      // Validate Base32 decoding upfront
      TotpEngine.decodeBase32(normalizedSecret);

      // Extract issuer & account from path (`/Issuer:account` or `/account`)
      final rawPath = Uri.decodeComponent(uri.path).replaceFirst(RegExp(r'^/+'), '');
      var parsedIssuer = (params['issuer'] ?? '').trim();
      var parsedAccount = rawPath.trim();
      if (rawPath.contains(':')) {
        final idx = rawPath.indexOf(':');
        final pathIssuer = rawPath.substring(0, idx).trim();
        parsedAccount = rawPath.substring(idx + 1).trim();
        if (parsedIssuer.isEmpty) parsedIssuer = pathIssuer;
      }

      final algorithm = TotpAlgorithm.fromString(params['algorithm']);
      final digits = int.tryParse(params['digits'] ?? '') ?? defaultDigits;
      final period = int.tryParse(params['period'] ?? '') ?? defaultPeriod;

      if (digits < 6 || digits > 8) {
        throw const TotpException('TOTP digits must be between 6 and 8.');
      }
      if (period < 5 || period > 300) {
        throw const TotpException('TOTP period must be between 5 and 300 seconds.');
      }

      return TotpConfig(
        secret: normalizedSecret,
        algorithm: algorithm,
        digits: digits,
        period: period,
        issuer: parsedIssuer.isNotEmpty ? parsedIssuer : defaultIssuer,
        account: parsedAccount.isNotEmpty ? parsedAccount : defaultAccount,
      );
    }

    // Raw manual Base32 setup key
    final normalized = TotpEngine.normalizeBase32(trimmed);
    TotpEngine.decodeBase32(normalized);
    if (defaultDigits < 6 || defaultDigits > 8) {
      throw const TotpException('TOTP digits must be between 6 and 8.');
    }
    if (defaultPeriod < 5 || defaultPeriod > 300) {
      throw const TotpException('TOTP period must be between 5 and 300 seconds.');
    }

    return TotpConfig(
      secret: normalized,
      algorithm: defaultAlgorithm,
      digits: defaultDigits,
      period: defaultPeriod,
      issuer: defaultIssuer,
      account: defaultAccount,
    );
  }

  /// Safe parser returning null if [rawInput] is invalid.
  static TotpConfig? tryParse(String rawInput) {
    try {
      return TotpConfig.parse(rawInput);
    } catch (_) {
      return null;
    }
  }

  /// Serializes to standard `otpauth://totp/...` URI so all parameters
  /// (secret, algorithm, digits, period, issuer, account) persist cleanly.
  String toOtpAuthUri() {
    final labelPart = issuer.isNotEmpty && account.isNotEmpty
        ? '$issuer:$account'
        : (issuer.isNotEmpty
            ? issuer
            : (account.isNotEmpty ? account : 'Privault'));
    final query = <String, String>{
      'secret': secret,
      if (issuer.isNotEmpty) 'issuer': issuer,
      'algorithm': algorithm.uriValue,
      'digits': digits.toString(),
      'period': period.toString(),
    };
    return Uri(
      scheme: 'otpauth',
      host: 'totp',
      path: '/$labelPart',
      queryParameters: query,
    ).toString();
  }
}

/// Pure-Dart Universal RFC 6238 / RFC 4226 TOTP generator.
/// Produces 100% bit-for-bit identical codes on Android and Windows.
class TotpEngine {
  static const String _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  static String normalizeBase32(String input) {
    return input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-]+'), '')
        .replaceAll(RegExp(r'=+$'), '');
  }

  /// Decodes an RFC 4648 Base32 secret (padded or unpadded) into raw key bytes.
  static Uint8List decodeBase32(String input) {
    final clean = normalizeBase32(input);
    if (clean.isEmpty) {
      throw const TotpException('Base32 secret is empty.');
    }

    final output = <int>[];
    var buffer = 0;
    var bitsLeft = 0;

    for (var i = 0; i < clean.length; i++) {
      final char = clean[i];
      final val = _base32Alphabet.indexOf(char);
      if (val == -1) {
        throw TotpException(
          'Invalid Base32 character "$char" in setup key (allowed: A–Z, 2–7).',
        );
      }
      buffer = (buffer << 5) | val;
      bitsLeft += 5;
      if (bitsLeft >= 8) {
        bitsLeft -= 8;
        output.add((buffer >> bitsLeft) & 0xFF);
      }
    }

    if (output.isEmpty) {
      throw const TotpException('Base32 secret is too short.');
    }
    return Uint8List.fromList(output);
  }

  /// Generates a TOTP code from a [TotpConfig] at UTC [timestamp] (defaults to now).
  static String generateCode(TotpConfig config, {DateTime? timestamp}) {
    final secretBytes = decodeBase32(config.secret);
    final nowUtc = (timestamp ?? DateTime.now()).toUtc();
    final unixSeconds = nowUtc.millisecondsSinceEpoch ~/ 1000;
    return generateFromSecretBytes(
      secretBytes: secretBytes,
      unixSeconds: unixSeconds,
      algorithm: config.algorithm,
      digits: config.digits,
      period: config.period,
    );
  }

  /// Low-level RFC 6238 generator using raw secret bytes & exact Unix timestamp.
  /// Used both at runtime and directly against official RFC 6238 Appendix B vectors.
  static String generateFromSecretBytes({
    required Uint8List secretBytes,
    required int unixSeconds,
    TotpAlgorithm algorithm = TotpAlgorithm.sha1,
    int digits = 6,
    int period = 30,
  }) {
    final counter = unixSeconds ~/ period;

    // Encode 64-bit counter in big-endian (split high/low 32-bit for portability)
    final counterBytes = Uint8List(8);
    final bd = ByteData.sublistView(counterBytes);
    final high = (counter >> 32) & 0xFFFFFFFF;
    final low = counter & 0xFFFFFFFF;
    bd.setUint32(0, high, Endian.big);
    bd.setUint32(4, low, Endian.big);

    final dart_crypto.Hash hashFn;
    switch (algorithm) {
      case TotpAlgorithm.sha1:
        hashFn = dart_crypto.sha1;
      case TotpAlgorithm.sha256:
        hashFn = dart_crypto.sha256;
      case TotpAlgorithm.sha512:
        hashFn = dart_crypto.sha512;
    }

    final hmac = dart_crypto.Hmac(hashFn, secretBytes);
    final digest = hmac.convert(counterBytes).bytes;

    // RFC 4226 dynamic truncation
    final offset = digest[digest.length - 1] & 0x0F;
    final binary = ((digest[offset] & 0x7F) << 24) |
        ((digest[offset + 1] & 0xFF) << 16) |
        ((digest[offset + 2] & 0xFF) << 8) |
        (digest[offset + 3] & 0xFF);

    final mod = math.pow(10, digits).toInt();
    final otp = binary % mod;
    return otp.toString().padLeft(digits, '0');
  }

  /// Seconds remaining until the current TOTP window rotates.
  static int remainingSeconds(int period, {DateTime? timestamp}) {
    final nowSec = (timestamp ?? DateTime.now()).toUtc().millisecondsSinceEpoch ~/ 1000;
    final elapsed = nowSec % period;
    return period - elapsed;
  }

  /// Progress fraction in `(0.0, 1.0]` representing time remaining in current period.
  static double remainingFraction(int period, {DateTime? timestamp}) {
    final rem = remainingSeconds(period, timestamp: timestamp);
    return (rem / period).clamp(0.0, 1.0);
  }

  /// Formats codes for readability (e.g. `482917` -> `482 917`, `12345678` -> `1234 5678`).
  static String formatCode(String code) {
    if (code.length == 6) {
      return '${code.substring(0, 3)} ${code.substring(3)}';
    }
    if (code.length == 8) {
      return '${code.substring(0, 4)} ${code.substring(4)}';
    }
    if (code.length == 7) {
      return '${code.substring(0, 3)} ${code.substring(3)}';
    }
    return code;
  }
}
