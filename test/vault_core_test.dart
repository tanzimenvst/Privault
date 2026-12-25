import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:privault/core/crypto/vault_crypto.dart';
import 'package:privault/core/models/vault_models.dart';
import 'package:privault/core/storage/local_vault_store.dart';
import 'package:privault/core/storage/windows_dpapi.dart';
import 'package:privault/features/sync/merge_engine.dart';

void main() {
  group('VaultCrypto (.privault format)', () {
    test('encrypts and decrypts VaultData cleanly with Argon2id + AES-256-GCM',
        () async {
      final entry = CredentialEntry.create(
        categoryId: VaultCategory.bankId,
        title: 'Primary Checking',
        subtitle: 'My Bank',
        fields: [
          CredentialField.create(label: 'Account Number', value: '1234567890', isSecret: true),
          CredentialField.create(label: 'PIN', value: '9876', isSecret: true),
        ],
        notes: 'Branch downtown',
      );
      final vault = VaultData.empty().copyWith(entries: [entry]);

      final sw = Stopwatch()..start();
      final encrypted = await VaultCrypto.encryptVault(
        vault: vault,
        passphrase: 'Correct-Horse-Battery-Staple!',
        kdf: KdfParams.standard,
      );
      sw.stop();
      // Log benchmark duration for standard KDF
      // ignore: avoid_print
      print('Argon2id standard encrypt took ${sw.elapsedMilliseconds} ms');

      expect(VaultCrypto.isPrivaultFile(encrypted), isTrue);
      // Plaintext must never leak into ciphertext
      final asString = String.fromCharCodes(encrypted);
      expect(asString.contains('1234567890'), isFalse);
      expect(asString.contains('Primary Checking'), isFalse);

      final decrypted = await VaultCrypto.decryptVault(
        encryptedBytes: encrypted,
        passphrase: 'Correct-Horse-Battery-Staple!',
      );
      expect(decrypted.vaultId, vault.vaultId);
      expect(decrypted.activeEntries.length, 1);
      expect(decrypted.activeEntries.first.title, 'Primary Checking');
      expect(decrypted.activeEntries.first.fields.first.value, '1234567890');
    });

    test('fails with wrong passphrase and rejects tampered ciphertext or header',
        () async {
      final vault = VaultData.empty();
      final encrypted = await VaultCrypto.encryptVault(
        vault: vault,
        passphrase: 'MyStrongPassphrase#1',
        kdf: KdfParams.testFast,
      );

      expect(
        () => VaultCrypto.decryptVault(
          encryptedBytes: encrypted,
          passphrase: 'WrongPassphrase',
        ),
        throwsA(isA<VaultCryptoException>()),
      );

      // Tamper a ciphertext byte
      final tamperedCipher = Uint8List.fromList(encrypted);
      tamperedCipher[VaultCrypto.headerLength + 2] ^= 0xFF;
      expect(
        () => VaultCrypto.decryptVault(
          encryptedBytes: tamperedCipher,
          passphrase: 'MyStrongPassphrase#1',
        ),
        throwsA(isA<VaultCryptoException>()),
      );

      // Tamper a header byte (AAD verification)
      final tamperedHeader = Uint8List.fromList(encrypted);
      tamperedHeader[14] ^= 0x01;
      expect(
        () => VaultCrypto.decryptVault(
          encryptedBytes: tamperedHeader,
          passphrase: 'MyStrongPassphrase#1',
        ),
        throwsA(isA<VaultCryptoException>()),
      );
    });

    test('wraps and unwraps Master Passphrase with PIN', () async {
      final wrapped = await VaultCrypto.wrapSecretWithPin(
        secret: 'UltraSecretMasterPass!',
        pin: '482910',
        kdf: KdfParams.testFast,
      );
      final unwrapped = await VaultCrypto.unwrapSecretWithPin(
        wrappedBase64: wrapped,
        pin: '482910',
      );
      expect(unwrapped, 'UltraSecretMasterPass!');

      expect(
        () => VaultCrypto.unwrapSecretWithPin(
          wrappedBase64: wrapped,
          pin: '000000',
        ),
        throwsA(isA<VaultCryptoException>()),
      );
    });
  });

  group('LocalVaultStore atomic writes', () {
    test('writes main file and rotates .bak on subsequent save', () async {
      final tempDir = await Directory.systemTemp.createTemp('privault_test_');
      try {
        final store = LocalVaultStore(overrideDirectory: tempDir);
        final v1 = VaultData.empty();
        await store.saveVault(
          vault: v1,
          passphrase: 'pass1234',
          kdf: KdfParams.testFast,
        );
        expect(await store.vaultExists(), isTrue);

        final v2 = v1.copyWith(
          entries: [
            CredentialEntry.create(
              categoryId: VaultCategory.emailId,
              title: 'Personal Gmail',
              fields: [
                CredentialField.create(label: 'Email', value: 'me@gmail.com'),
              ],
            ),
          ],
        );
        await store.saveVault(
          vault: v2,
          passphrase: 'pass1234',
          kdf: KdfParams.testFast,
        );

        final bak = File('${tempDir.path}${Platform.pathSeparator}${LocalVaultStore.backupFileName}');
        expect(await bak.exists(), isTrue);

        final loaded = await store.loadVault('pass1234');
        expect(loaded.activeEntries.length, 1);
        expect(loaded.activeEntries.first.title, 'Personal Gmail');
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('VaultMerger (latest-wins & conflict copies)', () {
    test('merges distinct offline additions from Android and Windows cleanly', () {
      final base = VaultData.empty();
      final phoneEntry = CredentialEntry.create(
        categoryId: VaultCategory.bankId,
        title: 'Phone Bank Entry',
        fields: [CredentialField.create(label: 'Acct', value: '111')],
      );
      final laptopEntry = CredentialEntry.create(
        categoryId: VaultCategory.emailId,
        title: 'Laptop Email Entry',
        fields: [CredentialField.create(label: 'Email', value: 'a@b.com')],
      );

      final phoneVault = base.copyWith(entries: [phoneEntry]);
      final laptopVault = base.copyWith(entries: [laptopEntry]);

      final res = VaultMerger.merge(local: laptopVault, remote: phoneVault);
      expect(res.merged.activeEntries.length, 2);
      expect(res.addedFromRemote, 1);
      expect(res.localChanged, isTrue);
      expect(res.remoteNeedsUpdate, isTrue);
      expect(res.conflictCopiesCreated, 0);
    });

    test('newer edit wins and preserves conflict copy when both edited offline', () {
      final t0 = DateTime.utc(2026, 12, 20, 10, 0);
      final tSync = DateTime.utc(2026, 12, 20, 11, 0);
      final tPhone = DateTime.utc(2026, 12, 20, 12, 0);
      final tLaptop = DateTime.utc(2026, 12, 20, 13, 0);

      final original = CredentialEntry(
        id: 'entry-1',
        categoryId: VaultCategory.emailId,
        title: 'Main Gmail',
        fields: const [
          CredentialField(id: 'f1', label: 'Password', value: 'oldPass', isSecret: true),
        ],
        createdAt: t0,
        updatedAt: t0,
      );

      final phoneEdited = original.copyWith(
        fields: const [
          CredentialField(id: 'f1', label: 'Password', value: 'phonePass', isSecret: true),
        ],
        updatedAt: tPhone,
        revision: 2,
      );
      final laptopEdited = original.copyWith(
        fields: const [
          CredentialField(id: 'f1', label: 'Password', value: 'laptopPass', isSecret: true),
        ],
        updatedAt: tLaptop,
        revision: 2,
      );

      final res = VaultMerger.merge(
        local: VaultData.empty().copyWith(entries: [laptopEdited]),
        remote: VaultData.empty().copyWith(entries: [phoneEdited]),
        lastSyncedAt: tSync,
      );

      expect(res.conflictCopiesCreated, 1);
      expect(res.merged.activeEntries.length, 2);
      final primary = res.merged.activeEntries.firstWhere((e) => e.id == 'entry-1');
      expect(primary.fields.first.value, 'laptopPass');
      final conflict = res.merged.activeEntries.firstWhere((e) => e.id != 'entry-1');
      expect(conflict.title, 'Main Gmail (Conflict Copy)');
      expect(conflict.fields.first.value, 'phonePass');
    });

    test('propagates soft deletion tombstones cleanly', () {
      final t1 = DateTime.utc(2026, 12, 20, 10, 0);
      final t2 = DateTime.utc(2026, 12, 20, 12, 0);
      final active = CredentialEntry(
        id: 'entry-del',
        categoryId: VaultCategory.othersId,
        title: 'Old Account',
        fields: const [],
        createdAt: t1,
        updatedAt: t1,
      );
      final deleted = active.copyWith(updatedAt: t2, deletedAt: t2, revision: 2);

      final res = VaultMerger.merge(
        local: VaultData.empty().copyWith(entries: [active]),
        remote: VaultData.empty().copyWith(entries: [deleted]),
      );
      expect(res.merged.activeEntries, isEmpty);
      expect(res.merged.deletedEntries.length, 1);
      expect(res.localChanged, isTrue);
    });

    test('preserves and merges entry version history snapshots across devices',
        () async {
      final t1 = DateTime.utc(2026, 12, 20, 10, 0);
      final t2 = DateTime.utc(2026, 12, 20, 11, 0);
      final t3 = DateTime.utc(2026, 12, 20, 12, 0);

      final snap1 = CredentialSnapshot(
        savedAt: t1,
        categoryId: VaultCategory.bankId,
        title: 'Main Bank',
        fields: const [
          CredentialField(id: 'f1', label: 'PIN', value: '1234', isSecret: true),
        ],
      );
      final snap2 = CredentialSnapshot(
        savedAt: t2,
        categoryId: VaultCategory.bankId,
        title: 'Main Bank',
        fields: const [
          CredentialField(id: 'f1', label: 'PIN', value: '5678', isSecret: true),
        ],
      );

      final localEntry = CredentialEntry(
        id: 'bank-1',
        categoryId: VaultCategory.bankId,
        title: 'Main Bank',
        fields: const [
          CredentialField(id: 'f1', label: 'PIN', value: '5678', isSecret: true),
        ],
        createdAt: t1,
        updatedAt: t2,
        history: [snap1],
      );

      final remoteEntry = localEntry.copyWith(
        fields: const [
          CredentialField(id: 'f1', label: 'PIN', value: '9999', isSecret: true),
        ],
        updatedAt: t3,
        revision: 3,
        history: [snap2],
      );

      final merged = VaultMerger.merge(
        local: VaultData.empty().copyWith(entries: [localEntry]),
        remote: VaultData.empty().copyWith(entries: [remoteEntry]),
      );

      final entry = merged.merged.activeEntries.first;
      expect(entry.fields.first.value, '9999');
      expect(entry.history.length, 2);
      expect(entry.history.first.fields.first.value, '5678');
      expect(entry.history.last.fields.first.value, '1234');

      // Verify history survives full encrypted `.privault` round-trip
      final enc = await VaultCrypto.encryptVault(
        vault: merged.merged,
        passphrase: 'HistoryPassphrase!',
        kdf: KdfParams.testFast,
      );
      final dec = await VaultCrypto.decryptVault(
        encryptedBytes: enc,
        passphrase: 'HistoryPassphrase!',
      );
      expect(dec.activeEntries.first.history.length, 2);
    });

    test('propagates drag-reordered sortOrder cleanly without conflict copies',
        () {
      final t1 = DateTime.utc(2026, 12, 20, 10, 0);
      final t2 = DateTime.utc(2026, 12, 20, 11, 0);
      final eLocal = CredentialEntry(
        id: 'sort-1',
        categoryId: VaultCategory.bankId,
        title: 'My Bank',
        fields: const [],
        sortOrder: 2,
        createdAt: t1,
        updatedAt: t1,
      );
      final eRemoteReordered = eLocal.copyWith(
        sortOrder: 1,
        updatedAt: t2,
        revision: 2,
      );

      final res = VaultMerger.merge(
        local: VaultData.empty().copyWith(entries: [eLocal]),
        remote: VaultData.empty().copyWith(entries: [eRemoteReordered]),
      );
      expect(res.localChanged, isTrue);
      expect(res.conflictCopiesCreated, 0);
      expect(res.merged.activeEntries.first.sortOrder, 1);
    });
  });

  if (Platform.isWindows) {
    group('WindowsDpapi (native crypt32.dll)', () {
      test('protects and unprotects secret bytes cleanly', () {
        final plain = Uint8List.fromList(utf8.encode('Privault-DPAPI-Secret-Test!'));
        final protected = WindowsDpapi.protect(plain);
        expect(protected, isNot(equals(plain)));
        final restored = WindowsDpapi.unprotect(protected);
        expect(utf8.decode(restored), 'Privault-DPAPI-Secret-Test!');
      });
    });
  }
}
