import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

class SecureStorageService {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
    ),
  );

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

  Future<String> getOrCreateDeviceId() async {
    var id = await _storage.read(key: _kDeviceId);
    if (id == null || id.isEmpty) {
      id = _uuid.v4();
      await _storage.write(key: _kDeviceId, value: id);
    }
    return id;
  }

  // Biometric (Android)
  Future<void> saveBiometricPassphrase(String passphrase) async {
    await _storage.write(key: _kBiometricPassphrase, value: passphrase);
    await _storage.write(key: _kBiometricEnabled, value: 'true');
  }

  Future<String?> readBiometricPassphrase() =>
      _storage.read(key: _kBiometricPassphrase);

  Future<bool> isBiometricEnabled() async =>
      (await _storage.read(key: _kBiometricEnabled)) == 'true';

  Future<void> clearBiometricPassphrase() async {
    await _storage.delete(key: _kBiometricPassphrase);
    await _storage.write(key: _kBiometricEnabled, value: 'false');
  }

  // PIN (Windows & optional fallback)
  Future<void> savePinWrappedPassphrase(String wrappedBase64) async {
    await _storage.write(key: _kPinWrappedPassphrase, value: wrappedBase64);
    await resetPinFailures();
  }

  Future<String?> readPinWrappedPassphrase() =>
      _storage.read(key: _kPinWrappedPassphrase);

  Future<bool> hasPinConfigured() async {
    final val = await _storage.read(key: _kPinWrappedPassphrase);
    return val != null && val.isNotEmpty;
  }

  Future<int> getPinFailedAttempts() async {
    final val = await _storage.read(key: _kPinFailedAttempts);
    return int.tryParse(val ?? '0') ?? 0;
  }

  Future<DateTime?> getPinLockoutUntil() async {
    final val = await _storage.read(key: _kPinLockoutUntil);
    if (val == null || val.isEmpty) return null;
    return DateTime.tryParse(val)?.toUtc();
  }

  Future<void> recordPinFailure(int attempts, DateTime? lockoutUntil) async {
    await _storage.write(key: _kPinFailedAttempts, value: attempts.toString());
    if (lockoutUntil != null) {
      await _storage.write(
        key: _kPinLockoutUntil,
        value: lockoutUntil.toUtc().toIso8601String(),
      );
    }
  }

  Future<void> resetPinFailures() async {
    await _storage.write(key: _kPinFailedAttempts, value: '0');
    await _storage.delete(key: _kPinLockoutUntil);
  }

  // Sync metadata
  Future<DateTime?> getLastSyncedAt() async {
    final val = await _storage.read(key: _kLastSyncedAt);
    return val != null ? DateTime.tryParse(val)?.toUtc() : null;
  }

  Future<void> setLastSyncedAt(DateTime time) => _storage.write(
        key: _kLastSyncedAt,
        value: time.toUtc().toIso8601String(),
      );

  Future<bool> hasPendingSync() async =>
      (await _storage.read(key: _kPendingSync)) == 'true';

  Future<void> setPendingSync(bool pending) =>
      _storage.write(key: _kPendingSync, value: pending ? 'true' : 'false');

  // Preferences
  Future<int> getAutoLockMinutes() async {
    final val = await _storage.read(key: _kAutoLockMinutes);
    return int.tryParse(val ?? '2') ?? 2;
  }

  Future<void> setAutoLockMinutes(int minutes) =>
      _storage.write(key: _kAutoLockMinutes, value: minutes.toString());

  Future<String> getThemeMode() async =>
      (await _storage.read(key: _kThemeMode)) ?? 'system';

  Future<void> setThemeMode(String mode) =>
      _storage.write(key: _kThemeMode, value: mode);

  // External USB backup pairing
  Future<void> saveExternalBackupConfig({
    required String pathOrUri,
    required String label,
    String? driveToken,
    String? relativeDir,
  }) async {
    await _storage.write(key: _kExternalPath, value: pathOrUri);
    await _storage.write(key: _kExternalLabel, value: label);
    if (driveToken != null) {
      await _storage.write(key: _kExternalDriveToken, value: driveToken);
    }
    if (relativeDir != null) {
      await _storage.write(key: _kExternalRelativeDir, value: relativeDir);
    }
  }

  Future<String?> getExternalBackupPath() => _storage.read(key: _kExternalPath);
  Future<String?> getExternalBackupLabel() => _storage.read(key: _kExternalLabel);
  Future<String?> getExternalDriveToken() =>
      _storage.read(key: _kExternalDriveToken);
  Future<String?> getExternalRelativeDir() =>
      _storage.read(key: _kExternalRelativeDir);

  Future<DateTime?> getExternalLastBackupAt() async {
    final val = await _storage.read(key: _kExternalLastBackupAt);
    return val != null ? DateTime.tryParse(val)?.toUtc() : null;
  }

  Future<void> setExternalLastBackupAt(DateTime time) => _storage.write(
        key: _kExternalLastBackupAt,
        value: time.toUtc().toIso8601String(),
      );

  Future<void> clearExternalBackupConfig() async {
    await _storage.delete(key: _kExternalPath);
    await _storage.delete(key: _kExternalLabel);
    await _storage.delete(key: _kExternalDriveToken);
    await _storage.delete(key: _kExternalRelativeDir);
    await _storage.delete(key: _kExternalLastBackupAt);
  }

  // Google Drive OAuth & Credentials
  Future<void> saveGoogleOAuthConfig({
    required String clientId,
    required String clientSecret,
  }) async {
    await _storage.write(key: _kGoogleClientId, value: clientId.trim());
    await _storage.write(key: _kGoogleClientSecret, value: clientSecret.trim());
  }

  Future<String?> getGoogleClientId() => _storage.read(key: _kGoogleClientId);
  Future<String?> getGoogleClientSecret() =>
      _storage.read(key: _kGoogleClientSecret);

  Future<void> saveGoogleTokens({
    required String accessToken,
    String? refreshToken,
    required DateTime expiresAt,
    String? email,
  }) async {
    await _storage.write(key: _kGoogleAccessToken, value: accessToken);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _storage.write(key: _kGoogleRefreshToken, value: refreshToken);
    }
    await _storage.write(
      key: _kGoogleTokenExpiry,
      value: expiresAt.toUtc().toIso8601String(),
    );
    if (email != null && email.isNotEmpty) {
      await _storage.write(key: _kGoogleUserEmail, value: email);
    }
  }

  Future<String?> getGoogleAccessToken() =>
      _storage.read(key: _kGoogleAccessToken);
  Future<String?> getGoogleRefreshToken() =>
      _storage.read(key: _kGoogleRefreshToken);
  Future<String?> getGoogleUserEmail() =>
      _storage.read(key: _kGoogleUserEmail);

  Future<DateTime?> getGoogleTokenExpiry() async {
    final val = await _storage.read(key: _kGoogleTokenExpiry);
    return val != null ? DateTime.tryParse(val)?.toUtc() : null;
  }

  Future<void> clearGoogleTokens() async {
    await _storage.delete(key: _kGoogleAccessToken);
    await _storage.delete(key: _kGoogleRefreshToken);
    await _storage.delete(key: _kGoogleTokenExpiry);
    await _storage.delete(key: _kGoogleUserEmail);
  }
}
