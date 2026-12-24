import 'dart:io';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../../core/crypto/vault_crypto.dart';
import '../../core/storage/secure_storage_service.dart';

class AuthResult {
  final bool success;
  final String? passphrase;
  final String? errorMessage;
  final Duration? lockoutRemaining;

  const AuthResult({
    required this.success,
    this.passphrase,
    this.errorMessage,
    this.lockoutRemaining,
  });
}

class AuthService {
  final SecureStorageService _secureStorage;
  final LocalAuthentication _localAuth = LocalAuthentication();

  AuthService(this._secureStorage);

  bool get isAndroid => Platform.isAndroid;
  bool get isWindows => Platform.isWindows;

  /// Checks whether device supports and has enrolled biometrics (Fingerprint/Face).
  Future<bool> canUseBiometrics() async {
    if (!Platform.isAndroid) return false;
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      if (!supported || !canCheck) return false;
      final available = await _localAuth.getAvailableBiometrics();
      return available.isNotEmpty;
    } on PlatformException {
      return false;
    }
  }

  /// Configures biometric quick-unlock on Android after verifying fingerprint.
  Future<AuthResult> enableBiometricUnlock(String masterPassphrase) async {
    if (!Platform.isAndroid) {
      return const AuthResult(
        success: false,
        errorMessage: 'Biometric unlock is used on Android.',
      );
    }
    try {
      final ok = await _localAuth.authenticate(
        localizedReason: 'Verify your fingerprint to enable Privault biometric unlock',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: true,
        ),
      );
      if (!ok) {
        return const AuthResult(
          success: false,
          errorMessage: 'Fingerprint verification was cancelled.',
        );
      }
      await _secureStorage.saveBiometricPassphrase(masterPassphrase);
      return AuthResult(success: true, passphrase: masterPassphrase);
    } on PlatformException catch (e) {
      return AuthResult(
        success: false,
        errorMessage: e.message ?? 'Biometric authentication failed.',
      );
    }
  }

  /// Prompts Android Fingerprint / BiometricPrompt and returns Master Passphrase on success.
  Future<AuthResult> unlockWithBiometrics() async {
    if (!Platform.isAndroid) {
      return const AuthResult(
        success: false,
        errorMessage: 'Biometric unlock is only available on Android.',
      );
    }
    final enabled = await _secureStorage.isBiometricEnabled();
    if (!enabled) {
      return const AuthResult(
        success: false,
        errorMessage: 'Biometric unlock is not enabled yet.',
      );
    }
    try {
      final ok = await _localAuth.authenticate(
        localizedReason: 'Unlock Privault with your fingerprint',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: true,
        ),
      );
      if (!ok) {
        return const AuthResult(
          success: false,
          errorMessage: 'Fingerprint not recognized or cancelled.',
        );
      }
      final passphrase = await _secureStorage.readBiometricPassphrase();
      if (passphrase == null || passphrase.isEmpty) {
        return const AuthResult(
          success: false,
          errorMessage:
              'Stored biometric key missing. Please unlock with your Master Passphrase.',
        );
      }
      return AuthResult(success: true, passphrase: passphrase);
    } on PlatformException catch (e) {
      return AuthResult(
        success: false,
        errorMessage: e.message ?? 'Biometric unlock error.',
      );
    }
  }

  /// Sets up (or updates) the Windows local PIN by encrypting the Master Passphrase with it.
  Future<void> configurePin({
    required String pin,
    required String masterPassphrase,
  }) async {
    final wrapped = await VaultCrypto.wrapSecretWithPin(
      secret: masterPassphrase,
      pin: pin,
    );
    await _secureStorage.savePinWrappedPassphrase(wrapped);
  }

  /// Verifies PIN with brute-force lockout protection and unwraps Master Passphrase.
  Future<AuthResult> unlockWithPin(String pin) async {
    final lockoutUntil = await _secureStorage.getPinLockoutUntil();
    final now = DateTime.now().toUtc();
    if (lockoutUntil != null && lockoutUntil.isAfter(now)) {
      final remaining = lockoutUntil.difference(now);
      return AuthResult(
        success: false,
        lockoutRemaining: remaining,
        errorMessage:
            'Too many failed PIN attempts. Try again in ${remaining.inSeconds}s or use Master Passphrase.',
      );
    }

    final wrapped = await _secureStorage.readPinWrappedPassphrase();
    if (wrapped == null || wrapped.isEmpty) {
      return const AuthResult(
        success: false,
        errorMessage: 'PIN is not configured. Please use Master Passphrase.',
      );
    }

    try {
      final passphrase = await VaultCrypto.unwrapSecretWithPin(
        wrappedBase64: wrapped,
        pin: pin,
      );
      await _secureStorage.resetPinFailures();
      return AuthResult(success: true, passphrase: passphrase);
    } on VaultCryptoException {
      final attempts = (await _secureStorage.getPinFailedAttempts()) + 1;
      DateTime? newLockout;
      if (attempts >= 10) {
        newLockout = now.add(const Duration(minutes: 5));
      } else if (attempts >= 8) {
        newLockout = now.add(const Duration(minutes: 2));
      } else if (attempts >= 5) {
        newLockout = now.add(const Duration(seconds: 30));
      }
      await _secureStorage.recordPinFailure(attempts, newLockout);

      if (newLockout != null) {
        final secs = newLockout.difference(now).inSeconds;
        return AuthResult(
          success: false,
          lockoutRemaining: newLockout.difference(now),
          errorMessage:
              'Incorrect PIN ($attempts attempts). Locked for ${secs}s.',
        );
      }
      final left = 5 - attempts;
      return AuthResult(
        success: false,
        errorMessage: 'Incorrect PIN. $left attempt${left == 1 ? '' : 's'} before temporary lockout.',
      );
    }
  }
}
