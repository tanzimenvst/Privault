import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../../core/crypto/vault_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/storage/secure_storage_service.dart';
import 'drive_sync_service.dart';
import 'lan_sync_service.dart';

enum SyncPhase {
  idle,
  checkingLan,
  syncingDrive,
  synced,
  offlinePending,
  error,
}

class SyncStatus {
  final SyncPhase phase;
  final String message;
  final String? lastChannel; // 'Local Wi-Fi' or 'Google Drive'
  final DateTime? lastSyncedAt;
  final bool pendingChanges;

  const SyncStatus({
    required this.phase,
    required this.message,
    this.lastChannel,
    this.lastSyncedAt,
    this.pendingChanges = false,
  });

  SyncStatus copyWith({
    SyncPhase? phase,
    String? message,
    String? lastChannel,
    DateTime? lastSyncedAt,
    bool? pendingChanges,
  }) {
    return SyncStatus(
      phase: phase ?? this.phase,
      message: message ?? this.message,
      lastChannel: lastChannel ?? this.lastChannel,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      pendingChanges: pendingChanges ?? this.pendingChanges,
    );
  }
}

/// Hybrid Sync Coordinator:
/// 1. Checks if Android & Windows are on the same Wi-Fi -> Direct LAN Sync (Option A)
/// 2. Otherwise checks internet + Google Drive -> Encrypted Cloud Fallback (Option B)
/// 3. If neither is available -> Saves locally with pendingSync flag & auto-syncs on reconnect
class SyncCoordinator extends ChangeNotifier {
  final SecureStorageService storage;
  final LanSyncService lanSync;
  final GoogleDriveSyncService driveSync;

  SyncStatus _status = const SyncStatus(
    phase: SyncPhase.idle,
    message: 'Ready to sync',
  );
  SyncStatus get status => _status;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _syncInFlight = false;
  bool _isUnlocked = false;
  String? _passphrase;
  LanAuthKeys? _lanKeys;
  VaultData Function()? _vaultProvider;
  Future<void> Function(VaultData merged)? _applyMergedVault;

  SyncCoordinator({
    required this.storage,
    required this.lanSync,
    required this.driveSync,
  });

  Future<void> startSession({
    required String passphrase,
    required LanAuthKeys lanKeys,
    required VaultData Function() vaultProvider,
    required Future<void> Function(VaultData merged) applyMergedVault,
  }) async {
    _isUnlocked = true;
    _passphrase = passphrase;
    _lanKeys = lanKeys;
    _vaultProvider = vaultProvider;
    _applyMergedVault = applyMergedVault;

    final deviceId = await storage.getOrCreateDeviceId();
    final lastSynced = await storage.getLastSyncedAt();
    final pending = await storage.hasPendingSync();

    _setStatus(SyncStatus(
      phase: pending ? SyncPhase.offlinePending : SyncPhase.idle,
      message: pending ? 'Saved locally · Sync pending' : 'Ready to sync',
      lastSyncedAt: lastSynced,
      pendingChanges: pending,
    ));

    // Start LAN listener so the other device can discover and sync directly over Wi-Fi
    await lanSync.startListener(
      deviceId: deviceId,
      passphrase: passphrase,
      lanKeys: lanKeys,
      vaultProvider: vaultProvider,
      lastSyncedProvider: () => _status.lastSyncedAt,
      onIncomingMerged: (mergeResult) async {
        final now = DateTime.now().toUtc();
        if (mergeResult.localChanged) {
          await applyMergedVault(mergeResult.merged);
        }
        await storage.setLastSyncedAt(now);
        await storage.setPendingSync(false);
        _setStatus(SyncStatus(
          phase: SyncPhase.synced,
          message: 'Synced directly via Local Wi-Fi',
          lastChannel: 'Local Wi-Fi',
          lastSyncedAt: now,
          pendingChanges: false,
        ));
      },
    );

    // Watch for Wi-Fi / internet reconnection to flush offline pending changes
    await _connectivitySub?.cancel();
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasNetwork =
          results.any((r) => r != ConnectivityResult.none);
      if (hasNetwork && _isUnlocked && _status.pendingChanges) {
        syncNow();
      }
    });
  }

  Future<void> stopSession() async {
    _isUnlocked = false;
    _passphrase = null;
    _lanKeys = null;
    await _connectivitySub?.cancel();
    _connectivitySub = null;
    await lanSync.stopListener();
  }

  Future<void> markLocalChangeAndSync() async {
    await storage.setPendingSync(true);
    _setStatus(_status.copyWith(
      pendingChanges: true,
      phase: SyncPhase.offlinePending,
      message: 'Saved locally · Syncing...',
    ));
    await syncNow();
  }

  /// Runs the Hybrid Cascade: Option A (Same Wi-Fi LAN) -> Option B (Google Drive) -> Offline Queue.
  Future<void> syncNow() async {
    if (!_isUnlocked || _syncInFlight) return;
    final pass = _passphrase;
    final lanKeys = _lanKeys;
    final getVault = _vaultProvider;
    final applyMerged = _applyMergedVault;
    if (pass == null || lanKeys == null || getVault == null || applyMerged == null) {
      return;
    }

    _syncInFlight = true;
    try {
      final connectivity = await Connectivity().checkConnectivity();
      final hasAnyNetwork =
          connectivity.any((r) => r != ConnectivityResult.none);
      if (!hasAnyNetwork) {
        await storage.setPendingSync(true);
        _setStatus(_status.copyWith(
          phase: SyncPhase.offlinePending,
          message: 'Offline — Saved locally (sync pending)',
          pendingChanges: true,
        ));
        return;
      }

      final deviceId = await storage.getOrCreateDeviceId();
      final lastSynced = await storage.getLastSyncedAt();

      // Step 1: Option A — Check same Wi-Fi for paired Privault peer
      _setStatus(_status.copyWith(
        phase: SyncPhase.checkingLan,
        message: 'Checking Local Wi-Fi for paired device...',
      ));
      final lanResult = await lanSync.discoverAndSync(
        deviceId: deviceId,
        passphrase: pass,
        lanKeys: lanKeys,
        localVault: getVault(),
        lastSyncedAt: lastSynced,
      );

      if (lanResult.synced && lanResult.mergeResult != null) {
        final merge = lanResult.mergeResult!;
        if (merge.localChanged) {
          await applyMerged(merge.merged);
        }
        final now = DateTime.now().toUtc();
        await storage.setLastSyncedAt(now);
        await storage.setPendingSync(false);
        _setStatus(SyncStatus(
          phase: SyncPhase.synced,
          message: 'Synced via Local Wi-Fi (${lanResult.peerHost})',
          lastChannel: 'Local Wi-Fi',
          lastSyncedAt: now,
          pendingChanges: false,
        ));

        // Silently mirror latest encrypted vault to Google Drive in background if connected
        unawaited(_backgroundMirrorToDrive(pass, getVault(), now));
        return;
      }

      // Step 2: Option B — Fallback to Google Drive encrypted sync
      final driveConnected = await driveSync.isConnected();
      if (driveConnected) {
        _setStatus(_status.copyWith(
          phase: SyncPhase.syncingDrive,
          message: 'No Wi-Fi peer found · Syncing via Google Drive...',
        ));
        final driveResult = await driveSync.syncWithDrive(
          localVault: getVault(),
          passphrase: pass,
          lastSyncedAt: lastSynced,
        );

        if (driveResult.success && driveResult.mergeResult != null) {
          final merge = driveResult.mergeResult!;
          if (merge.localChanged) {
            await applyMerged(merge.merged);
          }
          final now = DateTime.now().toUtc();
          await storage.setLastSyncedAt(now);
          await storage.setPendingSync(false);
          _setStatus(SyncStatus(
            phase: SyncPhase.synced,
            message: 'Synced via Google Drive (Encrypted)',
            lastChannel: 'Google Drive',
            lastSyncedAt: now,
            pendingChanges: false,
          ));
          return;
        }

        // Drive failed (e.g., no internet on LAN-only Wi-Fi)
        await storage.setPendingSync(true);
        _setStatus(_status.copyWith(
          phase: SyncPhase.offlinePending,
          message: driveResult.error ?? 'Offline — Saved locally (sync pending)',
          pendingChanges: true,
        ));
        return;
      }

      // Neither LAN peer nor Google Drive configured
      final pending = await storage.hasPendingSync();
      _setStatus(_status.copyWith(
        phase: pending ? SyncPhase.offlinePending : SyncPhase.idle,
        message: pending
            ? 'Saved locally · Waiting for Wi-Fi peer or Google Drive'
            : 'No Wi-Fi peer found (connect Google Drive for cloud fallback)',
        pendingChanges: pending,
      ));
    } finally {
      _syncInFlight = false;
    }
  }

  Future<void> _backgroundMirrorToDrive(
    String passphrase,
    VaultData vault,
    DateTime lastSynced,
  ) async {
    try {
      if (!await driveSync.isConnected()) return;
      await driveSync.syncWithDrive(
        localVault: vault,
        passphrase: passphrase,
        lastSyncedAt: lastSynced,
      );
    } catch (_) {
      // Best-effort background refresh
    }
  }

  void _setStatus(SyncStatus next) {
    _status = next;
    notifyListeners();
  }

  @override
  void dispose() {
    stopSession();
    super.dispose();
  }
}
