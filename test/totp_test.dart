import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:privault/core/crypto/totp_engine.dart';

void main() {
  group('TotpEngine — Official RFC 6238 Appendix B Test Vectors', () {
    // Official RFC 6238 ASCII seeds:
    // SHA-1 (20 bytes):   "12345678901234567890"
    // SHA-256 (32 bytes): "12345678901234567890123456789012"
    // SHA-512 (64 bytes): "1234567890123456789012345678901234567890123456789012345678901234"
    final sha1Seed = Uint8List.fromList(utf8.encode('12345678901234567890'));
    final sha256Seed =
        Uint8List.fromList(utf8.encode('12345678901234567890123456789012'));
    final sha512Seed = Uint8List.fromList(
      utf8.encode(
        '1234567890123456789012345678901234567890123456789012345678901234',
      ),
    );

    final vectors = <(int, String, String, String)>[
      (59, '94287082', '46119246', '90693936'),
      (1111111109, '07081804', '68084774', '25091201'),
      (1111111111, '14050471', '67062674', '99943326'),
      (1234567890, '89005924', '91819424', '93441116'),
      (2000000000, '69279037', '90698825', '38618901'),
      (20000000000, '65353130', '77737706', '47863826'),
    ];

    test('matches all RFC 6238 8-digit vectors for SHA-1, SHA-256, and SHA-512',
        () {
      for (final (ts, expSha1, expSha256, expSha512) in vectors) {
        expect(
          TotpEngine.generateFromSecretBytes(
            secretBytes: sha1Seed,
            unixSeconds: ts,
            algorithm: TotpAlgorithm.sha1,
            digits: 8,
            period: 30,
          ),
          expSha1,
          reason: 'SHA-1 mismatch at t=$ts',
        );
        expect(
          TotpEngine.generateFromSecretBytes(
            secretBytes: sha256Seed,
            unixSeconds: ts,
            algorithm: TotpAlgorithm.sha256,
            digits: 8,
            period: 30,
          ),
          expSha256,
          reason: 'SHA-256 mismatch at t=$ts',
        );
        expect(
          TotpEngine.generateFromSecretBytes(
            secretBytes: sha512Seed,
            unixSeconds: ts,
            algorithm: TotpAlgorithm.sha512,
            digits: 8,
            period: 30,
          ),
          expSha512,
          reason: 'SHA-512 mismatch at t=$ts',
        );
      }
    });
  });

  group('TotpConfig — Base32 & otpauth:// URI Parsing', () {
    test('parses standard otpauth://totp URI with custom algorithm, digits & period',
        () {
      const uri =
          'otpauth://totp/GitHub:tanzimenvst?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&algorithm=SHA256&digits=8&period=60';
      final cfg = TotpConfig.parse(uri);

      expect(cfg.secret, 'JBSWY3DPEHPK3PXP');
      expect(cfg.issuer, 'GitHub');
      expect(cfg.account, 'tanzimenvst');
      expect(cfg.algorithm, TotpAlgorithm.sha256);
      expect(cfg.digits, 8);
      expect(cfg.period, 60);

      // Round-trip serialization produces identical codes
      final roundTrip = TotpConfig.parse(cfg.toOtpAuthUri());
      final fixedTime = DateTime.utc(2026, 12, 27, 12, 0, 0);
      expect(
        TotpEngine.generateCode(roundTrip, timestamp: fixedTime),
        TotpEngine.generateCode(cfg, timestamp: fixedTime),
      );
    });

    test('parses formatted manual Base32 setup key (spaces, dashes, lowercase)',
        () {
      final cfg = TotpConfig.parse('jbsw-y3dp ehpk 3pxp====');
      expect(cfg.secret, 'JBSWY3DPEHPK3PXP');
      expect(cfg.algorithm, TotpAlgorithm.sha1);
      expect(cfg.digits, 6);
      expect(cfg.period, 30);

      // Cross-platform determinism check
      final fixedTime = DateTime.utc(2026, 12, 27, 12, 0, 15);
      final code = TotpEngine.generateCode(cfg, timestamp: fixedTime);
      expect(code.length, 6);
      expect(TotpEngine.formatCode(code), '${code.substring(0, 3)} ${code.substring(3)}');
    });

    test('rejects invalid Base32 characters and non-TOTP otpauth URIs', () {
      expect(() => TotpConfig.parse('INVALID!KEY#1908'),
          throwsA(isA<TotpException>()));
      expect(
        () => TotpConfig.parse('otpauth://hotp/Test?secret=JBSWY3DPEHPK3PXP'),
        throwsA(isA<TotpException>()),
      );
    });
  });
}
