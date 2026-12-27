import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../features/auth/auth_service.dart';
import '../../features/backup/external_backup_service.dart';
import '../../features/sync/drive_sync_service.dart';
import '../../features/sync/lan_sync_service.dart';
import '../../features/sync/merge_engine.dart';
import '../../features/sync/sync_coordinator.dart';
import '../crypto/vault_crypto.dart';
import '../models/vault_models.dart';
import '../storage/local_vault_store.dart';
import '../storage/secure_storage_service.dart';

const _uuid = Uuid();

class VaultController extends ChangeNotifier {
  final SecureStorageService secureStorage;
  final LocalVaultStore localStore;
  final AuthService authService;
  final SyncCoordinator syncCoordinator;
  final ExternalBackupService externalBackup;

  bool _initialized = false;
  bool _vaultExists = false;
  bool _isUnlocked = false;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;
  bool _pinConfigured = false;
  int _autoLockMinutes = 2;
  ThemeMode _themeMode = ThemeMode.system;
  String _deviceId = '';

  VaultData? _vault;
  String? _activePassphrase;
  LanAuthKeys? _activeLanKeys;
  Timer? _inactivityTimer;
  Timer? _clipboardClearTimer;
  bool _suspendBackgroundLock = false;

  VaultController({
    required this.secureStorage,
    required this.localStore,
    required this.authService,
    required this.syncCoordinator,
    required this.externalBackup,
  });

  factory VaultController.createDefault() {
    final secure = SecureStorageService();
    final local = LocalVaultStore();
    final auth = AuthService(secure);
    final lan = LanSyncService();
    final drive = GoogleDriveSyncService(secure);
    final sync = SyncCoordinator(
      storage: secure,
      lanSync: lan,
      driveSync: drive,
    );
    final backup = ExternalBackupService(secure);
    return VaultController(
      secureStorage: secure,
      localStore: local,
      authService: auth,
      syncCoordinator: sync,
      externalBackup: backup,
    );
  }

  bool get initialized => _initialized;
  bool get vaultExists => _vaultExists;
  bool get isUnlocked => _isUnlocked;
  bool get biometricAvailable => _biometricAvailable;
  bool get biometricEnabled => _biometricEnabled;
  bool get pinConfigured => _pinConfigured;
  int get autoLockMinutes => _autoLockMinutes;
  ThemeMode get themeMode => _themeMode;
  String get deviceId => _deviceId;
  VaultData? get vault => _vault;
  bool get isAndroid => Platform.isAndroid;
  bool get isWindows => Platform.isWindows;
  bool get suspendBackgroundLock => _suspendBackgroundLock;

  /// Temporarily pauses Android onPause auto-lock while opening Chrome for
  /// Google OAuth or the Android system folder/file picker.
  Future<T> runWithAutoLockSuspended<T>(Future<T> Function() action) async {
    _suspendBackgroundLock = true;
    try {
      return await action();
    } finally {
      _suspendBackgroundLock = false;
      _resetInactivityTimer();
    }
  }

  String get lanPairingFingerprint =>
      _activeLanKeys?.fingerprint ?? 'Locked';

  Future<void> initialize() async {
    _deviceId = await secureStorage.getOrCreateDeviceId();
    _vaultExists = await localStore.vaultExists();
    _biometricAvailable = await authService.canUseBiometrics();
    _biometricEnabled = await secureStorage.isBiometricEnabled();
    _pinConfigured = await secureStorage.hasPinConfigured();
    _autoLockMinutes = await secureStorage.getAutoLockMinutes();
    _themeMode = _parseThemeMode(await secureStorage.getThemeMode());
    await externalBackup.refreshPairedState();
    _initialized = true;
    notifyListeners();
  }

  /// Creates a brand new vault on first setup (Android: Fingerprint, Windows: PIN).
  Future<void> createNewVault({
    required String masterPassphrase,
    String? pin,
    bool enableBiometrics = false,
  }) async {
    final freshVault = VaultData.empty();
    await localStore.saveVault(vault: freshVault, passphrase: masterPassphrase);

    if (pin != null && pin.isNotEmpty) {
      await authService.configurePin(
        pin: pin,
        masterPassphrase: masterPassphrase,
      );
      _pinConfigured = true;
    }

    if (enableBiometrics && Platform.isAndroid) {
      final res = await authService.enableBiometricUnlock(masterPassphrase);
      _biometricEnabled = res.success;
    }

    _vaultExists = true;
    await _enterUnlockedSession(freshVault, masterPassphrase);
  }

  /// Onboarding restore: decrypts an uploaded `.privault` file and initializes this device.
  Future<void> onboardingRestoreFromFile({
    required Uint8List encryptedBytes,
    required String masterPassphrase,
    String? pin,
    bool enableBiometrics = false,
  }) async {
    final decrypted = await VaultCrypto.decryptVault(
      encryptedBytes: encryptedBytes,
      passphrase: masterPassphrase,
    );
    await localStore.saveVault(vault: decrypted, passphrase: masterPassphrase);

    if (pin != null && pin.isNotEmpty) {
      await authService.configurePin(
        pin: pin,
        masterPassphrase: masterPassphrase,
      );
      _pinConfigured = true;
    }

    if (enableBiometrics && Platform.isAndroid) {
      final res = await authService.enableBiometricUnlock(masterPassphrase);
      _biometricEnabled = res.success;
    }

    _vaultExists = true;
    await _enterUnlockedSession(decrypted, masterPassphrase);
  }

  Future<AuthResult> unlockWithBiometrics() async {
    final res = await authService.unlockWithBiometrics();
    if (!res.success || res.passphrase == null) return res;
    return unlockWithPassphrase(res.passphrase!);
  }

  Future<AuthResult> unlockWithPin(String pin) async {
    final res = await authService.unlockWithPin(pin);
    if (!res.success || res.passphrase == null) return res;
    return unlockWithPassphrase(res.passphrase!);
  }

  Future<AuthResult> unlockWithPassphrase(String passphrase) async {
    try {
      final loaded = await localStore.loadVault(passphrase);
      await _enterUnlockedSession(loaded, passphrase);
      return AuthResult(success: true, passphrase: passphrase);
    } on VaultCryptoException catch (e) {
      return AuthResult(success: false, errorMessage: e.message);
    } catch (e) {
      return AuthResult(success: false, errorMessage: 'Failed to open vault: $e');
    }
  }

  Future<void> _enterUnlockedSession(VaultData vault, String passphrase) async {
    final lanKeys = await VaultCrypto.deriveLanAuthKeys(passphrase);
    _vault = vault;
    _activePassphrase = passphrase;
    _activeLanKeys = lanKeys;
    _isUnlocked = true;
    notifyListeners();

    _resetInactivityTimer();

    await syncCoordinator.startSession(
      passphrase: passphrase,
      lanKeys: lanKeys,
      vaultProvider: () => _vault!,
      applyMergedVault: (merged) async {
        _vault = merged;
        await localStore.saveVault(vault: merged, passphrase: passphrase);
        notifyListeners();
        // If paired external USB is connected, push updated one-way backup
        unawaited(externalBackup.onVaultUpdated());
      },
    );

    await externalBackup.startMonitoring(
      passphrase: passphrase,
      vaultProvider: () => _vault!,
    );

    // Automatically run hybrid sync (LAN Wi-Fi -> Google Drive -> Offline) on unlock
    unawaited(syncCoordinator.syncNow());
  }

  Future<void> lockVault() async {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    await syncCoordinator.stopSession();
    externalBackup.stopMonitoring();
    _vault = null;
    _activePassphrase = null;
    _activeLanKeys = null;
    _isUnlocked = false;
    notifyListeners();
  }

  void recordUserActivity() {
    if (!_isUnlocked) return;
    _resetInactivityTimer();
  }

  void _resetInactivityTimer() {
    _inactivityTimer?.cancel();
    if (_autoLockMinutes <= 0) return;
    _inactivityTimer = Timer(
      Duration(minutes: _autoLockMinutes),
      () => lockVault(),
    );
  }

  /// Copies a secret to clipboard and automatically clears it after 30 seconds.
  Future<void> copySecretToClipboard(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    _clipboardClearTimer?.cancel();
    _clipboardClearTimer = Timer(const Duration(seconds: 30), () async {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text == value) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    });
  }

  // ---- Vault CRUD ----

  Future<void> upsertEntry(CredentialEntry entry) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final list = List<CredentialEntry>.from(_vault!.entries);
    final idx = list.indexWhere((e) => e.id == entry.id);
    final now = DateTime.now().toUtc();
    if (idx >= 0) {
      final previous = list[idx];
      var updatedHistory = List<CredentialSnapshot>.from(previous.history);
      // Save previous snapshot automatically whenever content actually changed
      if (!previous.hasSameContentAs(entry)) {
        updatedHistory.insert(0, CredentialSnapshot.fromEntry(previous));
        if (updatedHistory.length > CredentialEntry.maxHistorySnapshots) {
          updatedHistory =
              updatedHistory.sublist(0, CredentialEntry.maxHistorySnapshots);
        }
      }
      list[idx] = entry.copyWith(
        updatedAt: now,
        revision: previous.revision + 1,
        history: updatedHistory,
      );
    } else {
      // Place newly added credentials at the top (smallest sortOrder - 1) or 0
      final active = list.where((e) => !e.isDeleted).toList();
      final nextOrder = active.isEmpty
          ? 1
          : active
                  .map((e) => e.sortOrder)
                  .reduce((a, b) => a > b ? a : b) +
              1;
      list.add(entry.copyWith(
        sortOrder: nextOrder,
        createdAt: now,
        updatedAt: now,
        revision: 1,
      ));
    }
    await _persistAndTriggerSync(_vault!.copyWith(entries: list, updatedAt: now));
  }

  /// Reorders a visible subset (or full list) of credentials while preserving
  /// relative sort order of all other entries and syncing across devices.
  Future<void> reorderEntries(List<String> orderedVisibleIds) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    if (orderedVisibleIds.length < 2) return;

    final now = DateTime.now().toUtc();
    // Normalize any legacy entries with sortOrder == 0 so every active entry
    // has a distinct positive slot first.
    final activeSorted = _vault!.activeEntries
      ..sort((a, b) {
        final aHas = a.sortOrder > 0;
        final bHas = b.sortOrder > 0;
        if (aHas && bHas && a.sortOrder != b.sortOrder) {
          return a.sortOrder.compareTo(b.sortOrder);
        }
        if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });

    final orderById = <String, int>{};
    for (var i = 0; i < activeSorted.length; i++) {
      orderById[activeSorted[i].id] = i + 1;
    }

    // Collect the slots belonging to the visible subset and reassign in new order
    final subsetSlots = orderedVisibleIds
        .map((id) => orderById[id] ?? 0)
        .where((s) => s > 0)
        .toList()
      ..sort();

    if (subsetSlots.length != orderedVisibleIds.length) return;
    for (var i = 0; i < orderedVisibleIds.length; i++) {
      orderById[orderedVisibleIds[i]] = subsetSlots[i];
    }

    final updatedList = _vault!.entries.map((e) {
      final nextOrder = orderById[e.id];
      if (nextOrder == null || nextOrder == e.sortOrder) return e;
      return e.copyWith(
        sortOrder: nextOrder,
        updatedAt: now,
        revision: e.revision + 1,
      );
    }).toList();

    await _persistAndTriggerSync(
      _vault!.copyWith(entries: updatedList, updatedAt: now),
    );
  }

  /// Restores a previous version snapshot from an entry's history (preserving
  /// the current version in history as well so nothing is ever lost).
  Future<void> restoreEntrySnapshot({
    required String entryId,
    required CredentialSnapshot snapshot,
  }) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final matches = _vault!.entries.where((e) => e.id == entryId);
    if (matches.isEmpty) return;
    final current = matches.first;
    final restored = current.copyWith(
      categoryId: snapshot.categoryId,
      title: snapshot.title,
      subtitle: snapshot.subtitle,
      fields: List<CredentialField>.from(snapshot.fields),
      notes: snapshot.notes,
      clearDeletedAt: true,
    );
    await upsertEntry(restored);
  }

  /// Restores a soft-deleted entry from Recently Deleted (Trash) and syncs it back.
  Future<void> restoreDeletedEntry(String entryId) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final now = DateTime.now().toUtc();
    final list = _vault!.entries.map((e) {
      if (e.id != entryId) return e;
      return e.copyWith(
        clearDeletedAt: true,
        updatedAt: now,
        revision: e.revision + 1,
      );
    }).toList();
    await _persistAndTriggerSync(_vault!.copyWith(entries: list, updatedAt: now));
  }

  Future<void> deleteEntry(String entryId) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final now = DateTime.now().toUtc();
    final list = _vault!.entries.map((e) {
      if (e.id != entryId) return e;
      return e.copyWith(
        updatedAt: now,
        deletedAt: now,
        revision: e.revision + 1,
      );
    }).toList();
    await _persistAndTriggerSync(_vault!.copyWith(entries: list, updatedAt: now));
  }

  Future<void> toggleFavorite(String entryId) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final now = DateTime.now().toUtc();
    final list = _vault!.entries.map((e) {
      if (e.id != entryId) return e;
      return e.copyWith(
        isFavorite: !e.isFavorite,
        updatedAt: now,
        revision: e.revision + 1,
      );
    }).toList();
    await _persistAndTriggerSync(_vault!.copyWith(entries: list, updatedAt: now));
  }

  Future<void> addCustomCategory({
    required String name,
    required String iconKey,
    required int colorValue,
  }) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final now = DateTime.now().toUtc();
    final activeCats = _vault!.activeCategories;
    final nextOrder = activeCats.isEmpty
        ? 0
        : activeCats
                .map((c) => c.sortOrder)
                .reduce((a, b) => a > b ? a : b) +
            1;
    final cat = VaultCategory(
      id: 'cat_${_uuid.v4().substring(0, 8)}',
      name: name.trim(),
      iconKey: iconKey,
      colorValue: colorValue,
      isBuiltIn: false,
      sortOrder: nextOrder,
      updatedAt: now,
    );
    final list = List<VaultCategory>.from(_vault!.categories)..add(cat);
    await _persistAndTriggerSync(
      _vault!.copyWith(categories: list, updatedAt: now),
    );
  }

  Future<void> updateCategory({
    required String categoryId,
    required String name,
    required String iconKey,
    required int colorValue,
  }) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final now = DateTime.now().toUtc();
    final updatedCats = _vault!.categories.map((c) {
      if (c.id != categoryId) return c;
      return c.copyWith(
        name: c.isBuiltIn ? c.name : name.trim(),
        iconKey: iconKey,
        colorValue: colorValue,
        updatedAt: now,
      );
    }).toList();
    await _persistAndTriggerSync(
      _vault!.copyWith(categories: updatedCats, updatedAt: now),
    );
  }

  Future<void> reorderCategories(List<String> orderedCategoryIds) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final now = DateTime.now().toUtc();
    final orderMap = <String, int>{};
    for (var i = 0; i < orderedCategoryIds.length; i++) {
      orderMap[orderedCategoryIds[i]] = i;
    }
    final updatedCats = _vault!.categories.map((c) {
      final nextOrder = orderMap[c.id];
      if (nextOrder == null || nextOrder == c.sortOrder) return c;
      return c.copyWith(sortOrder: nextOrder, updatedAt: now);
    }).toList();
    await _persistAndTriggerSync(
      _vault!.copyWith(categories: updatedCats, updatedAt: now),
    );
  }

  Future<void> deleteCustomCategory(String categoryId) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return;
    final now = DateTime.now().toUtc();
    final updatedCats = _vault!.categories.map((c) {
      if (c.id != categoryId || c.isBuiltIn) return c;
      return c.copyWith(updatedAt: now, deletedAt: now);
    }).toList();
    // Move orphaned entries into 'Others'
    final updatedEntries = _vault!.entries.map((e) {
      if (e.categoryId != categoryId || e.isDeleted) return e;
      return e.copyWith(
        categoryId: VaultCategory.othersId,
        updatedAt: now,
        revision: e.revision + 1,
      );
    }).toList();
    await _persistAndTriggerSync(
      _vault!.copyWith(
        categories: updatedCats,
        entries: updatedEntries,
        updatedAt: now,
      ),
    );
  }

  Future<void> _persistAndTriggerSync(VaultData updated) async {
    final pass = _activePassphrase!;
    _vault = updated;
    await localStore.saveVault(vault: updated, passphrase: pass);
    notifyListeners();
    unawaited(syncCoordinator.markLocalChangeAndSync());
    unawaited(externalBackup.onVaultUpdated());
  }

  // ---- Manual `.privault` Upload & Decrypt ----

  Future<VaultData> decryptUploadedFile({
    required Uint8List encryptedBytes,
    required String passphrase,
  }) {
    return VaultCrypto.decryptVault(
      encryptedBytes: encryptedBytes,
      passphrase: passphrase,
    );
  }

  Future<VaultMergeResult?> applyImportedVault({
    required VaultData imported,
    required bool replaceExisting,
  }) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return null;
    if (replaceExisting) {
      final replaced = imported.copyWith(updatedAt: DateTime.now().toUtc());
      await _persistAndTriggerSync(replaced);
      return null;
    }
    final merge = VaultMerger.merge(
      local: _vault!,
      remote: imported,
      lastSyncedAt: syncCoordinator.status.lastSyncedAt,
    );
    await _persistAndTriggerSync(merge.merged);
    return merge;
  }

  Future<String?> exportManualBackup() async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return null;
    return externalBackup.exportManualBackup(
      vault: _vault!,
      passphrase: _activePassphrase!,
    );
  }

  // ---- Security & Preferences ----

  Future<void> updatePin(String newPin) async {
    if (!_isUnlocked || _activePassphrase == null) return;
    await authService.configurePin(
      pin: newPin,
      masterPassphrase: _activePassphrase!,
    );
    _pinConfigured = true;
    notifyListeners();
  }

  Future<AuthResult> setBiometricEnabled(bool enable) async {
    if (!_isUnlocked || _activePassphrase == null) {
      return const AuthResult(success: false, errorMessage: 'Vault is locked.');
    }
    if (!enable) {
      await secureStorage.clearBiometricPassphrase();
      _biometricEnabled = false;
      notifyListeners();
      return const AuthResult(success: true);
    }
    final res = await authService.enableBiometricUnlock(_activePassphrase!);
    if (res.success) {
      _biometricEnabled = true;
      notifyListeners();
    }
    return res;
  }

  Future<bool> changeMasterPassphrase({
    required String currentPassphrase,
    required String newPassphrase,
    String? currentPinToRewrap,
  }) async {
    if (!_isUnlocked || _vault == null || _activePassphrase == null) return false;
    if (currentPassphrase != _activePassphrase) return false;

    _activePassphrase = newPassphrase;
    await localStore.saveVault(vault: _vault!, passphrase: newPassphrase);
    if (_biometricEnabled && Platform.isAndroid) {
      await secureStorage.saveBiometricPassphrase(newPassphrase);
    }
    if (currentPinToRewrap != null && currentPinToRewrap.isNotEmpty) {
      await authService.configurePin(
        pin: currentPinToRewrap,
        masterPassphrase: newPassphrase,
      );
      _pinConfigured = true;
    }
    await syncCoordinator.stopSession();
    externalBackup.stopMonitoring();
    await _enterUnlockedSession(_vault!, newPassphrase);
    return true;
  }

  Future<void> setAutoLockMinutes(int minutes) async {
    _autoLockMinutes = minutes;
    await secureStorage.setAutoLockMinutes(minutes);
    _resetInactivityTimer();
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await secureStorage.setThemeMode(mode.name);
    notifyListeners();
  }

  static ThemeMode _parseThemeMode(String raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    _clipboardClearTimer?.cancel();
    syncCoordinator.dispose();
    externalBackup.dispose();
    super.dispose();
  }
}
