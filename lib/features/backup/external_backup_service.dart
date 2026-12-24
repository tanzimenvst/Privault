import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/crypto/vault_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/secure_storage_service.dart';

const _uuid = Uuid();

class ExternalBackupStatus {
  final bool isPaired;
  final bool isConnected;
  final bool isBackingUp;
  final String? driveLabel;
  final String? activeTargetPath;
  final DateTime? lastBackupAt;
  final String statusMessage;

  const ExternalBackupStatus({
    this.isPaired = false,
    this.isConnected = false,
    this.isBackingUp = false,
    this.driveLabel,
    this.activeTargetPath,
    this.lastBackupAt,
    this.statusMessage = 'No external storage paired',
  });

  ExternalBackupStatus copyWith({
    bool? isPaired,
    bool? isConnected,
    bool? isBackingUp,
    String? driveLabel,
    String? activeTargetPath,
    DateTime? lastBackupAt,
    String? statusMessage,
  }) {
    return ExternalBackupStatus(
      isPaired: isPaired ?? this.isPaired,
      isConnected: isConnected ?? this.isConnected,
      isBackingUp: isBackingUp ?? this.isBackingUp,
      driveLabel: driveLabel ?? this.driveLabel,
      activeTargetPath: activeTargetPath ?? this.activeTargetPath,
      lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      statusMessage: statusMessage ?? this.statusMessage,
    );
  }
}

/// Strict One-Way External Storage Backup (`Device -> External` ONLY).
///
/// - Automatically detects when the paired external drive is connected
///   (Windows drive watcher matching `.privault_drive` marker across drive letters;
///   Android USB attach broadcast + persistent SAF folder URI).
/// - Always pushes an encrypted `.privault` file one-way with atomic `.bak` rotation.
/// - Decryption/restore happens ONLY when the user manually uploads/selects a
///   `.privault` file inside Privault and enters the Master Passphrase.
class ExternalBackupService extends ChangeNotifier {
  static const String backupFileName = 'privault_backup.privault';
  static const String prevBackupFileName = 'privault_backup.privault.bak';
  static const String tempBackupFileName = 'privault_backup.privault.tmp';
  static const String markerFileName = '.privault_drive';
  static const MethodChannel _androidChannel =
      MethodChannel('com.privault.app/android_usb');

  final SecureStorageService _storage;

  ExternalBackupStatus _status = const ExternalBackupStatus();
  ExternalBackupStatus get status => _status;

  Timer? _windowsPollTimer;
  bool _isUnlocked = false;
  bool _wasConnected = false;
  String? _passphrase;
  VaultData Function()? _vaultProvider;
  bool _backupInFlight = false;

  ExternalBackupService(this._storage) {
    if (Platform.isAndroid) {
      _androidChannel.setMethodCallHandler(_handleAndroidCallback);
    }
  }

  Future<dynamic> _handleAndroidCallback(MethodCall call) async {
    if (call.method == 'onUsbConnected') {
      await _checkConnectionAndAutoPush(forcePush: true);
    } else if (call.method == 'onUsbDisconnected') {
      _wasConnected = false;
      _setStatus(_status.copyWith(
        isConnected: false,
        statusMessage: 'External storage disconnected (waiting for USB)',
      ));
    }
  }

  Future<void> startMonitoring({
    required String passphrase,
    required VaultData Function() vaultProvider,
  }) async {
    _isUnlocked = true;
    _passphrase = passphrase;
    _vaultProvider = vaultProvider;
    await refreshPairedState();

    // Check immediately on unlock
    await _checkConnectionAndAutoPush(forcePush: true);

    if (Platform.isWindows) {
      _windowsPollTimer?.cancel();
      _windowsPollTimer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => _checkConnectionAndAutoPush(forcePush: false),
      );
    }
  }

  void stopMonitoring() {
    _isUnlocked = false;
    _passphrase = null;
    _wasConnected = false;
    _windowsPollTimer?.cancel();
    _windowsPollTimer = null;
  }

  Future<void> refreshPairedState() async {
    final pathOrUri = await _storage.getExternalBackupPath();
    final label = await _storage.getExternalBackupLabel();
    final lastAt = await _storage.getExternalLastBackupAt();
    if (pathOrUri == null || pathOrUri.isEmpty) {
      _setStatus(const ExternalBackupStatus(
        isPaired: false,
        isConnected: false,
        statusMessage: 'No external storage paired',
      ));
      return;
    }
    _setStatus(_status.copyWith(
      isPaired: true,
      driveLabel: label ?? pathOrUri,
      lastBackupAt: lastAt,
      statusMessage: _status.isConnected
          ? 'External storage connected (One-way auto-backup active)'
          : 'Waiting for "${label ?? 'External Drive'}" to connect',
    ));
  }

  /// Pairs an external drive/folder on Windows or Android (SAF tree URI).
  Future<bool> pairExternalStorage() async {
    if (Platform.isAndroid) {
      final treeUri =
          await _androidChannel.invokeMethod<String>('pickExternalFolder');
      if (treeUri == null || treeUri.isEmpty) return false;
      final label = Uri.decodeComponent(treeUri).split(':').last;
      await _storage.saveExternalBackupConfig(
        pathOrUri: treeUri,
        label: label.isEmpty ? 'USB External Storage' : label,
      );
      await refreshPairedState();
      await _checkConnectionAndAutoPush(forcePush: true);
      return true;
    }

    // Windows / Desktop folder picker
    final selectedDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Backup Folder on Your External Drive',
    );
    if (selectedDir == null || selectedDir.isEmpty) return false;

    final token = _uuid.v4();
    final markerFile = File(p.join(selectedDir, markerFileName));
    await markerFile.writeAsString(token, flush: true);

    // Extract relative path after drive root (e.g. "E:\PrivaultBackup" -> "PrivaultBackup")
    var relativeDir = '';
    if (selectedDir.length >= 3 && selectedDir[1] == ':') {
      relativeDir = selectedDir.substring(3);
    }
    final label = p.basename(selectedDir).isEmpty
        ? selectedDir
        : '${p.basename(selectedDir)} ($selectedDir)';

    await _storage.saveExternalBackupConfig(
      pathOrUri: selectedDir,
      label: label,
      driveToken: token,
      relativeDir: relativeDir,
    );
    await refreshPairedState();
    await _checkConnectionAndAutoPush(forcePush: true);
    return true;
  }

  Future<void> unpairExternalStorage() async {
    await _storage.clearExternalBackupConfig();
    _wasConnected = false;
    await refreshPairedState();
  }

  /// Called automatically whenever local vault changes while unlocked.
  /// Only writes if the paired external drive is currently connected.
  Future<void> onVaultUpdated() async {
    if (!_isUnlocked) return;
    await _checkConnectionAndAutoPush(forcePush: true);
  }

  /// Manually triggers one-way backup (`Device -> External`) right now.
  Future<bool> backupNow() async {
    return _checkConnectionAndAutoPush(forcePush: true);
  }

  Future<bool> _checkConnectionAndAutoPush({required bool forcePush}) async {
    if (!_isUnlocked || _backupInFlight) return false;
    final pass = _passphrase;
    final getVault = _vaultProvider;
    if (pass == null || getVault == null) return false;

    final pathOrUri = await _storage.getExternalBackupPath();
    if (pathOrUri == null || pathOrUri.isEmpty) return false;

    if (Platform.isAndroid) {
      final accessible = await _androidChannel.invokeMethod<bool>(
            'isTreeUriAccessible',
            {'treeUri': pathOrUri},
          ) ??
          false;
      if (!accessible) {
        _wasConnected = false;
        _setStatus(_status.copyWith(
          isConnected: false,
          statusMessage: 'Waiting for external USB storage to connect',
        ));
        return false;
      }
      final newlyConnected = !_wasConnected;
      _wasConnected = true;
      if (newlyConnected || forcePush) {
        return _pushOneWayAndroid(pathOrUri, getVault(), pass);
      }
      return true;
    }

    // Windows: detect drive even if Windows reassigned its drive letter
    final resolvedDir = await _resolveConnectedWindowsDir(pathOrUri);
    if (resolvedDir == null) {
      _wasConnected = false;
      _setStatus(_status.copyWith(
        isConnected: false,
        activeTargetPath: null,
        statusMessage:
            'Waiting for "${_status.driveLabel ?? 'External Drive'}" to connect',
      ));
      return false;
    }

    final newlyConnected = !_wasConnected;
    _wasConnected = true;
    _setStatus(_status.copyWith(
      isConnected: true,
      activeTargetPath: resolvedDir,
    ));

    if (newlyConnected || forcePush) {
      return _pushOneWayWindows(resolvedDir, getVault(), pass);
    }
    return true;
  }

  /// Scans exact paired path first, then scans D:\..Z:\ matching `.privault_drive` token.
  Future<String?> _resolveConnectedWindowsDir(String savedPath) async {
    final token = await _storage.getExternalDriveToken();
    final relDir = await _storage.getExternalRelativeDir() ?? '';

    if (await _dirMatchesToken(savedPath, token)) {
      return savedPath;
    }

    if (token == null || token.isEmpty) return null;

    // Scan removable/external drive letters D through Z
    for (var code = 68; code <= 90; code++) {
      final driveRoot = '${String.fromCharCode(code)}:\\';
      final candidate = relDir.isEmpty ? driveRoot : p.join(driveRoot, relDir);
      if (candidate.toLowerCase() == savedPath.toLowerCase()) continue;
      if (await _dirMatchesToken(candidate, token)) {
        return candidate;
      }
    }
    return null;
  }

  Future<bool> _dirMatchesToken(String dirPath, String? expectedToken) async {
    try {
      final dir = Directory(dirPath);
      if (!await dir.exists()) return false;
      if (expectedToken == null || expectedToken.isEmpty) return true;
      final marker = File(p.join(dirPath, markerFileName));
      if (!await marker.exists()) return false;
      final content = (await marker.readAsString()).trim();
      return content == expectedToken;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _pushOneWayWindows(
    String targetDir,
    VaultData vault,
    String passphrase,
  ) async {
    _backupInFlight = true;
    _setStatus(_status.copyWith(
      isConnected: true,
      isBackingUp: true,
      activeTargetPath: targetDir,
      statusMessage: 'Pushing encrypted backup (Device → External)...',
    ));
    try {
      final encrypted = await VaultCrypto.encryptVault(
        vault: vault,
        passphrase: passphrase,
      );
      await writeAtomicToDirectory(targetDir, encrypted);

      final now = DateTime.now().toUtc();
      await _storage.setExternalLastBackupAt(now);
      _setStatus(_status.copyWith(
        isConnected: true,
        isBackingUp: false,
        lastBackupAt: now,
        activeTargetPath: targetDir,
        statusMessage: 'External drive backed up (Device → External)',
      ));
      return true;
    } catch (e) {
      _setStatus(_status.copyWith(
        isBackingUp: false,
        statusMessage: 'External backup error: $e',
      ));
      return false;
    } finally {
      _backupInFlight = false;
    }
  }

  Future<bool> _pushOneWayAndroid(
    String treeUri,
    VaultData vault,
    String passphrase,
  ) async {
    _backupInFlight = true;
    _setStatus(_status.copyWith(
      isConnected: true,
      isBackingUp: true,
      statusMessage: 'Pushing encrypted backup (Phone → External USB)...',
    ));
    try {
      final encrypted = await VaultCrypto.encryptVault(
        vault: vault,
        passphrase: passphrase,
      );
      await _androidChannel.invokeMethod('writeBackupToTreeUri', {
        'treeUri': treeUri,
        'fileName': backupFileName,
        'backupFileName': prevBackupFileName,
        'bytes': encrypted,
      });

      final now = DateTime.now().toUtc();
      await _storage.setExternalLastBackupAt(now);
      _setStatus(_status.copyWith(
        isConnected: true,
        isBackingUp: false,
        lastBackupAt: now,
        statusMessage: 'External USB backed up (Phone → External)',
      ));
      return true;
    } catch (e) {
      _setStatus(_status.copyWith(
        isBackingUp: false,
        statusMessage: 'USB backup error: $e',
      ));
      return false;
    } finally {
      _backupInFlight = false;
    }
  }

  /// Atomic one-way write helper (public for unit testing).
  static Future<void> writeAtomicToDirectory(
    String targetDir,
    Uint8List encryptedBytes,
  ) async {
    final tmpFile = File(p.join(targetDir, tempBackupFileName));
    final mainFile = File(p.join(targetDir, backupFileName));
    final bakFile = File(p.join(targetDir, prevBackupFileName));

    await tmpFile.writeAsBytes(encryptedBytes, flush: true);

    if (await mainFile.exists()) {
      if (await bakFile.exists()) {
        await bakFile.delete();
      }
      await mainFile.copy(bakFile.path);
    }

    if (await mainFile.exists()) {
      await mainFile.delete();
    }
    await tmpFile.rename(mainFile.path);
  }

  /// Lets the user manually pick any `.privault` file (from external drive or disk)
  /// to upload & decrypt inside Privault.
  Future<Uint8List?> pickEncryptedVaultFile() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Encrypted .privault Backup File',
      type: FileType.any,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final picked = result.files.first;
    if (picked.bytes != null) {
      return picked.bytes;
    }
    if (picked.path != null) {
      return File(picked.path!).readAsBytes();
    }
    return null;
  }

  /// Exports a one-off encrypted `.privault` file to any user-chosen location.
  Future<String?> exportManualBackup({
    required VaultData vault,
    required String passphrase,
  }) async {
    final encrypted = await VaultCrypto.encryptVault(
      vault: vault,
      passphrase: passphrase,
    );
    final savePath = await FilePicker.platform.saveFile(
      dialogTitle: 'Export Encrypted Privault Backup',
      fileName: 'privault_export_${DateTime.now().millisecondsSinceEpoch}.privault',
      bytes: encrypted,
    );
    if (savePath == null) return null;
    if (Platform.isWindows) {
      await File(savePath).writeAsBytes(encrypted, flush: true);
    }
    return savePath;
  }

  void _setStatus(ExternalBackupStatus next) {
    _status = next;
    notifyListeners();
  }

  @override
  void dispose() {
    stopMonitoring();
    super.dispose();
  }
}
