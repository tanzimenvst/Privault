import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../crypto/vault_crypto.dart';
import '../models/vault_models.dart';

/// Persists the local encrypted `.privault` file atomically with rolling `.bak` backup.
class LocalVaultStore {
  static const String vaultFileName = 'privault_local.privault';
  static const String backupFileName = 'privault_local.privault.bak';
  static const String tempFileName = 'privault_local.privault.tmp';

  final Directory? _overrideDir;

  LocalVaultStore({Directory? overrideDirectory})
      : _overrideDir = overrideDirectory;

  Future<Directory> _resolveDir() async {
    if (_overrideDir != null) {
      if (!await _overrideDir.exists()) {
        await _overrideDir.create(recursive: true);
      }
      return _overrideDir;
    }
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _vaultFile() async {
    final dir = await _resolveDir();
    return File(p.join(dir.path, vaultFileName));
  }

  Future<bool> vaultExists() async {
    final file = await _vaultFile();
    return file.exists();
  }

  Future<Uint8List> readEncryptedBytes() async {
    final file = await _vaultFile();
    if (!await file.exists()) {
      throw const VaultCryptoException('No local vault file found.');
    }
    return file.readAsBytes();
  }

  Future<VaultData> loadVault(String passphrase) async {
    final bytes = await readEncryptedBytes();
    return VaultCrypto.decryptVault(
      encryptedBytes: bytes,
      passphrase: passphrase,
    );
  }

  /// Encrypts [vault] and saves atomically (`tmp -> rotate .bak -> rename`).
  /// Returns the encrypted bytes so callers can also reuse them if needed.
  Future<Uint8List> saveVault({
    required VaultData vault,
    required String passphrase,
    KdfParams kdf = KdfParams.standard,
  }) async {
    final encrypted = await VaultCrypto.encryptVault(
      vault: vault,
      passphrase: passphrase,
      kdf: kdf,
    );
    await writeEncryptedBytesAtomic(encrypted);
    return encrypted;
  }

  /// Writes raw `.privault` bytes atomically to disk with rolling `.bak` protection.
  Future<void> writeEncryptedBytesAtomic(Uint8List bytes) async {
    final dir = await _resolveDir();
    final tmpFile = File(p.join(dir.path, tempFileName));
    final mainFile = File(p.join(dir.path, vaultFileName));
    final bakFile = File(p.join(dir.path, backupFileName));

    // Write & flush temporary file first
    await tmpFile.writeAsBytes(bytes, flush: true);

    // Rotate existing main file into .bak
    if (await mainFile.exists()) {
      if (await bakFile.exists()) {
        await bakFile.delete();
      }
      await mainFile.copy(bakFile.path);
    }

    // Replace main file atomically
    if (await mainFile.exists()) {
      await mainFile.delete();
    }
    await tmpFile.rename(mainFile.path);
  }
}
