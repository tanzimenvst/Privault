import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:privault/core/crypto/vault_crypto.dart';
import 'package:privault/core/models/vault_models.dart';
import 'package:privault/features/backup/external_backup_service.dart';
import 'package:privault/features/sync/lan_sync_service.dart';

void main() {
  group('LanSyncService (Option A - Local Wi-Fi Direct Sync)', () {
    test('syncs two devices over authenticated TCP and merges latest entries',
        () async {
      const passphrase = 'SharedMasterPassphrase!2026';

      var windowsVault = VaultData.empty().copyWith(
        entries: [
          CredentialEntry.create(
            categoryId: VaultCategory.bankId,
            title: 'Laptop Bank',
            fields: [CredentialField.create(label: 'Acct', value: '9999')],
          ),
        ],
      );

      final androidVault = VaultData.empty().copyWith(
        entries: [
          CredentialEntry.create(
            categoryId: VaultCategory.emailId,
            title: 'Phone Gmail',
            fields: [CredentialField.create(label: 'Email', value: 'p@g.com')],
          ),
        ],
      );

      final windowsListener = LanSyncService();
      final androidClient = LanSyncService();
      final lanKeys = await VaultCrypto.deriveLanAuthKeys(
        passphrase,
        kdf: KdfParams.testFast,
      );

      try {
        await windowsListener.startListener(
          deviceId: 'windows-laptop-1',
          passphrase: passphrase,
          lanKeys: lanKeys,
          vaultProvider: () => windowsVault,
          lastSyncedProvider: () => null,
          onIncomingMerged: (res) async {
            if (res.localChanged) {
              windowsVault = res.merged;
            }
          },
        );

        expect(windowsListener.isListening, isTrue);

        // Android discovers Windows peer over local loopback/Wi-Fi and syncs
        final result = await androidClient.discoverAndSync(
          deviceId: 'android-phone-1',
          passphrase: passphrase,
          lanKeys: lanKeys,
          localVault: androidVault,
          discoveryTimeout: const Duration(seconds: 3),
        );

        expect(result.peerFound, isTrue);
        expect(result.synced, isTrue);
        expect(result.mergeResult, isNotNull);

        // Android now has BOTH entries
        final androidTitles =
            result.mergeResult!.merged.activeEntries.map((e) => e.title).toSet();
        expect(androidTitles, containsAll(['Laptop Bank', 'Phone Gmail']));

        // Windows listener also merged BOTH entries
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final windowsTitles =
            windowsVault.activeEntries.map((e) => e.title).toSet();
        expect(windowsTitles, containsAll(['Laptop Bank', 'Phone Gmail']));
      } finally {
        await windowsListener.stopListener();
        await androidClient.stopListener();
      }
    });

    test('rejects LAN peer using a different Master Passphrase', () async {
      final listener = LanSyncService();
      final intruder = LanSyncService();
      final ownerKeys = await VaultCrypto.deriveLanAuthKeys(
        'OwnerRealPassphrase!',
        kdf: KdfParams.testFast,
      );
      final intruderKeys = await VaultCrypto.deriveLanAuthKeys(
        'WrongPassphrase!',
        kdf: KdfParams.testFast,
      );

      try {
        await listener.startListener(
          deviceId: 'owner-laptop',
          passphrase: 'OwnerRealPassphrase!',
          lanKeys: ownerKeys,
          vaultProvider: () => VaultData.empty(),
          lastSyncedProvider: () => null,
          onIncomingMerged: (_) async {},
        );

        final res = await intruder.discoverAndSync(
          deviceId: 'intruder-device',
          passphrase: 'WrongPassphrase!',
          lanKeys: intruderKeys,
          localVault: VaultData.empty(),
          discoveryTimeout: const Duration(milliseconds: 1200),
        );

        expect(res.peerFound, isFalse);
        expect(res.synced, isFalse);
      } finally {
        await listener.stopListener();
        await intruder.stopListener();
      }
    });
  });

  group('ExternalBackupService (One-Way Device -> External atomic write)', () {
    test('writes encrypted .privault and rotates .bak safely', () async {
      final usbDir = await Directory.systemTemp.createTemp('privault_usb_');
      try {
        final v1 = VaultData.empty().copyWith(
          entries: [
            CredentialEntry.create(
              categoryId: VaultCategory.bankId,
              title: 'Bank V1',
              fields: [CredentialField.create(label: 'PIN', value: '1111', isSecret: true)],
            ),
          ],
        );
        final enc1 = await VaultCrypto.encryptVault(
          vault: v1,
          passphrase: 'MasterPass#1',
          kdf: KdfParams.testFast,
        );
        await ExternalBackupService.writeAtomicToDirectory(usbDir.path, enc1);

        final mainFile =
            File(p.join(usbDir.path, ExternalBackupService.backupFileName));
        final bakFile =
            File(p.join(usbDir.path, ExternalBackupService.prevBackupFileName));
        expect(await mainFile.exists(), isTrue);
        expect(await bakFile.exists(), isFalse);

        // Second one-way push rotates v1 -> .bak and writes v2 -> .privault
        final v2 = v1.copyWith(
          entries: [
            ...v1.entries,
            CredentialEntry.create(
              categoryId: VaultCategory.emailId,
              title: 'Email V2',
              fields: [CredentialField.create(label: 'Email', value: 'x@y.com')],
            ),
          ],
        );
        final enc2 = await VaultCrypto.encryptVault(
          vault: v2,
          passphrase: 'MasterPass#1',
          kdf: KdfParams.testFast,
        );
        await ExternalBackupService.writeAtomicToDirectory(usbDir.path, enc2);

        expect(await mainFile.exists(), isTrue);
        expect(await bakFile.exists(), isTrue);

        // Main file decrypts to 2 entries, .bak decrypts to 1 entry
        final decMain = await VaultCrypto.decryptVault(
          encryptedBytes: await mainFile.readAsBytes(),
          passphrase: 'MasterPass#1',
        );
        final decBak = await VaultCrypto.decryptVault(
          encryptedBytes: await bakFile.readAsBytes(),
          passphrase: 'MasterPass#1',
        );
        expect(decMain.activeEntries.length, 2);
        expect(decBak.activeEntries.length, 1);
      } finally {
        await usbDir.delete(recursive: true);
      }
    });
  });
}
