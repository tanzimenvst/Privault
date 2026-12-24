import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'windows_dpapi.dart';

const _uuid = Uuid();

/// Platform-native OS secure key-value storage:
/// - Android: Hardware-backed Android Keystore (AES-256-GCM) via MethodChannel.
/// - Windows: Native Windows DPAPI (`CryptProtectData` / `CryptUnprotectData`).
class SecureStorageService {
  static const MethodChannel _androidKeystoreChannel =
      MethodChannel('com.privault.app/android_keystore');
  static const String _windowsStoreFile = 'privault_keystore.dpapi';

  Map<String, String>? _windowsCache;

  // Keys
  static const _kDeviceId = 'privault_device_id';
  static const _kBiometricPassphrase = 'privault_biometric_passphrase';
  static const _kBiometricEnabled = 'privault_biometric_enabled';
  static const _kPinWrappedPassphrase = 'privault_pin_wrapped_passphrase';
  static const _kPinFailedAttempts = 'privault_pin_failed_attempts';
  static const _kPinLockoutUntil = 'privault_pin_lockout_until';
  static const _kLastSyncedAt = 'privault_last_synced_at';
  static const _kPendingSync = 'privault_pending_sync';
  static const _kAutoLockMinutes = 'privault_auto_lock_minutes';
  static const _kThemeMode = 'privault_theme_mode';
  static const _kExternalPath = 'privault_external_path';
  static const _kExternalLabel = 'privault_external_label';
  static const _kExternalDriveToken = 'privault_external_drive_token';
  static const _kExternalRelativeDir = 'privault_external_relative_dir';
  static const _kExternalLastBackupAt = 'privault_external_last_backup_at';
  static const _kGoogleClientId = 'privault_google_client_id';
  static const _kGoogleClientSecret = 'privault_google_client_secret';
  static const _kGoogleAccessToken = 'privault_google_access_token';
  static const _kGoogleRefreshToken = 'privault_google_refresh_token';
  static const _kGoogleTokenExpiry = 'privault_google_token_expiry';
  static const _kGoogleUserEmail = 'privault_google_user_email';

  Future<String?> _read(String key) async {
    if (Platform.isAndroid) {
      return _androidKeystoreChannel.invokeMethod<String>('read', {'key': key});
    }
    final map = await _loadWindowsMap();
    return map[key];
  }

  Future<void> _write(String key, String value) async {
    if (Platform.isAndroid) {
      await _androidKeystoreChannel.invokeMethod<void>(
        'write',
        {'key': key, 'value': value},
      );
      return;
    }
    final map = await _loadWindowsMap();
    map[key] = value;
    await _saveWindowsMap(map);
  }

  Future<void> _delete(String key) async {
    if (Platform.isAndroid) {
      await _androidKeystoreChannel.invokeMethod<void>('delete', {'key': key});
      return;
    }
    final map = await _loadWindowsMap();
    map.remove(key);
    await _saveWindowsMap(map);
  }

  Future<Map<String, String>> _loadWindowsMap() async {
    if (_windowsCache != null) return _windowsCache!;
    final dir = await getApplicationSupportDirectory();
    final file = File(p.join(dir.path, _windowsStoreFile));
    if (!await file.exists()) {
      _windowsCache = <String, String>{};
      return _windowsCache!;
    }
    try {
      final raw = await file.readAsBytes();
      final decrypted = WindowsDpapi.unprotect(raw);
      final decoded = jsonDecode(utf8.decode(decrypted)) as Map<String, dynamic>;
      _windowsCache = decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      _windowsCache = <String, String>{};
    }
    return _windowsCache!;
  }

  Future<void> _saveWindowsMap(Map<String, String> map) async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(map)));
    final protected = WindowsDpapi.protect(plain);
    final tmp = File(p.join(dir.path, '$_windowsStoreFile.tmp'));
    final main = File(p.join(dir.path, _windowsStoreFile));
    await tmp.writeAsBytes(protected, flush: true);
    if (await main.exists()) {
      await main.delete();
    }
    await tmp.rename(main.path);
  }

  Future<String> getOrCreateDeviceId() async {
    var id = await _read(_kDeviceId);
    if (id == null || id.isEmpty) {
      id = _uuid.v4();
      await _write(_kDeviceId, id);
    }
    return id;
  }

  // Biometric (Android)
  Future<void> saveBiometricPassphrase(String passphrase) async {
    await _write(_kBiometricPassphrase, passphrase);
    await _write(_kBiometricEnabled, 'true');
  }

  Future<String?> readBiometricPassphrase() => _read(_kBiometricPassphrase);

  Future<bool> isBiometricEnabled() async =>
      (await _read(_kBiometricEnabled)) == 'true';

  Future<void> clearBiometricPassphrase() async {
    await _delete(_kBiometricPassphrase);
    await _write(_kBiometricEnabled, 'false');
  }

  // PIN (Windows & optional fallback)
  Future<void> savePinWrappedPassphrase(String wrappedBase64) async {
    await _write(_kPinWrappedPassphrase, wrappedBase64);
    await resetPinFailures();
  }

  Future<String?> readPinWrappedPassphrase() => _read(_kPinWrappedPassphrase);

  Future<bool> hasPinConfigured() async {
    final val = await _read(_kPinWrappedPassphrase);
    return val != null && val.isNotEmpty;
  }

  Future<int> getPinFailedAttempts() async {
    final val = await _read(_kPinFailedAttempts);
    return int.tryParse(val ?? '0') ?? 0;
  }

  Future<DateTime?> getPinLockoutUntil() async {
    final val = await _read(_kPinLockoutUntil);
    if (val == null || val.isEmpty) return null;
    return DateTime.tryParse(val)?.toUtc();
  }

  Future<void> recordPinFailure(int attempts, DateTime? lockoutUntil) async {
    await _write(_kPinFailedAttempts, attempts.toString());
    if (lockoutUntil != null) {
      await _write(_kPinLockoutUntil, lockoutUntil.toUtc().toIso8601String());
    }
  }

  Future<void> resetPinFailures() async {
    await _write(_kPinFailedAttempts, '0');
    await _delete(_kPinLockoutUntil);
  }

  // Sync metadata
  Future<DateTime?> getLastSyncedAt() async {
    final val = await _read(_kLastSyncedAt);
    return val != null ? DateTime.tryParse(val)?.toUtc() : null;
  }

  Future<void> setLastSyncedAt(DateTime time) =>
      _write(_kLastSyncedAt, time.toUtc().toIso8601String());

  Future<bool> hasPendingSync() async => (await _read(_kPendingSync)) == 'true';

  Future<void> setPendingSync(bool pending) =>
      _write(_kPendingSync, pending ? 'true' : 'false');

  // Preferences
  Future<int> getAutoLockMinutes() async {
    final val = await _read(_kAutoLockMinutes);
    return int.tryParse(val ?? '2') ?? 2;
  }

  Future<void> setAutoLockMinutes(int minutes) =>
      _write(_kAutoLockMinutes, minutes.toString());

  Future<String> getThemeMode() async => (await _read(_kThemeMode)) ?? 'system';

  Future<void> setThemeMode(String mode) => _write(_kThemeMode, mode);

  // External USB backup pairing
  Future<void> saveExternalBackupConfig({
    required String pathOrUri,
    required String label,
    String? driveToken,
    String? relativeDir,
  }) async {
    await _write(_kExternalPath, pathOrUri);
    await _write(_kExternalLabel, label);
    if (driveToken != null) {
      await _write(_kExternalDriveToken, driveToken);
    }
    if (relativeDir != null) {
      await _write(_kExternalRelativeDir, relativeDir);
    }
  }

  Future<String?> getExternalBackupPath() => _read(_kExternalPath);
  Future<String?> getExternalBackupLabel() => _read(_kExternalLabel);
  Future<String?> getExternalDriveToken() => _read(_kExternalDriveToken);
  Future<String?> getExternalRelativeDir() => _read(_kExternalRelativeDir);

  Future<DateTime?> getExternalLastBackupAt() async {
    final val = await _read(_kExternalLastBackupAt);
    return val != null ? DateTime.tryParse(val)?.toUtc() : null;
  }

  Future<void> setExternalLastBackupAt(DateTime time) =>
      _write(_kExternalLastBackupAt, time.toUtc().toIso8601String());

  Future<void> clearExternalBackupConfig() async {
    await _delete(_kExternalPath);
    await _delete(_kExternalLabel);
    await _delete(_kExternalDriveToken);
    await _delete(_kExternalRelativeDir);
    await _delete(_kExternalLastBackupAt);
  }

  // Google Drive OAuth & Credentials
  Future<void> saveGoogleOAuthConfig({
    required String clientId,
    required String clientSecret,
  }) async {
    await _write(_kGoogleClientId, clientId.trim());
    await _write(_kGoogleClientSecret, clientSecret.trim());
  }

  Future<String?> getGoogleClientId() => _read(_kGoogleClientId);
  Future<String?> getGoogleClientSecret() => _read(_kGoogleClientSecret);

  Future<void> saveGoogleTokens({
    required String accessToken,
    String? refreshToken,
    required DateTime expiresAt,
    String? email,
  }) async {
    await _write(_kGoogleAccessToken, accessToken);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _write(_kGoogleRefreshToken, refreshToken);
    }
    await _write(_kGoogleTokenExpiry, expiresAt.toUtc().toIso8601String());
    if (email != null && email.isNotEmpty) {
      await _write(_kGoogleUserEmail, email);
    }
  }

  Future<String?> getGoogleAccessToken() => _read(_kGoogleAccessToken);
  Future<String?> getGoogleRefreshToken() => _read(_kGoogleRefreshToken);
  Future<String?> getGoogleUserEmail() => _read(_kGoogleUserEmail);

  Future<DateTime?> getGoogleTokenExpiry() async {
    final val = await _read(_kGoogleTokenExpiry);
    return val != null ? DateTime.tryParse(val)?.toUtc() : null;
  }

  Future<void> clearGoogleTokens() async {
    await _delete(_kGoogleAccessToken);
    await _delete(_kGoogleRefreshToken);
    await _delete(_kGoogleTokenExpiry);
    await _delete(_kGoogleUserEmail);
  }
}
