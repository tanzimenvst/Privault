import 'package:uuid/uuid.dart';

import '../../core/models/vault_models.dart';

const _uuid = Uuid();

class VaultMergeResult {
  final VaultData merged;
  final int addedFromRemote;
  final int updatedFromRemote;
  final int conflictCopiesCreated;
  final bool localChanged;
  final bool remoteNeedsUpdate;

  const VaultMergeResult({
    required this.merged,
    required this.addedFromRemote,
    required this.updatedFromRemote,
    required this.conflictCopiesCreated,
    required this.localChanged,
    required this.remoteNeedsUpdate,
  });
}

/// Entry-level latest-wins merger supporting offline edits on both Android and Windows.
class VaultMerger {
  /// Merges [local] and [remote] vaults.
  ///
  /// - Categories and entries are matched by UUID `id`.
  /// - Newer `updatedAt` wins.
  /// - Soft deletions (`deletedAt`) propagate cleanly so deleted records do not reappear.
  /// - If [lastSyncedAt] is provided and BOTH sides modified the exact same entry
  ///   independently since [lastSyncedAt] with differing content, the newer edit
  ///   remains primary and the older edit is saved as a `(Conflict Copy)` so no
  ///   credential is ever silently lost.
  static VaultMergeResult merge({
    required VaultData local,
    required VaultData remote,
    DateTime? lastSyncedAt,
  }) {
    var localChanged = false;
    var remoteNeedsUpdate = false;
    var addedFromRemote = 0;
    var updatedFromRemote = 0;
    var conflictCopiesCreated = 0;

    // 1. Merge Categories
    final mergedCategories = <String, VaultCategory>{};
    for (final cat in local.categories) {
      mergedCategories[cat.id] = cat;
    }
    for (final rCat in remote.categories) {
      final lCat = mergedCategories[rCat.id];
      if (lCat == null) {
        mergedCategories[rCat.id] = rCat;
        localChanged = true;
      } else if (rCat.updatedAt.isAfter(lCat.updatedAt)) {
        mergedCategories[rCat.id] = rCat;
        localChanged = true;
      } else if (lCat.updatedAt.isAfter(rCat.updatedAt)) {
        remoteNeedsUpdate = true;
      }
    }
    // Check categories present only in local
    final remoteCatIds = remote.categories.map((c) => c.id).toSet();
    for (final lCat in local.categories) {
      if (!remoteCatIds.contains(lCat.id)) {
        remoteNeedsUpdate = true;
      }
    }

    // 2. Merge Entries
    final mergedEntries = <String, CredentialEntry>{};
    for (final entry in local.entries) {
      mergedEntries[entry.id] = entry;
    }

    final remoteEntryIds = <String>{};
    for (final rEntry in remote.entries) {
      remoteEntryIds.add(rEntry.id);
      final lEntry = mergedEntries[rEntry.id];
      if (lEntry == null) {
        mergedEntries[rEntry.id] = rEntry;
        addedFromRemote++;
        localChanged = true;
      } else if (lEntry.hasSameContentAs(rEntry)) {
        // Identical content; propagate newer sortOrder/timestamp metadata
        if (rEntry.updatedAt.isAfter(lEntry.updatedAt)) {
          mergedEntries[rEntry.id] = rEntry;
          if (rEntry.sortOrder != lEntry.sortOrder) {
            localChanged = true;
          }
        } else if (lEntry.updatedAt.isAfter(rEntry.updatedAt) &&
            lEntry.sortOrder != rEntry.sortOrder) {
          remoteNeedsUpdate = true;
        }
      } else {
        // Both exist and content differs.
        final bothEditedAfterLastSync = lastSyncedAt != null &&
            lEntry.updatedAt.isAfter(lastSyncedAt) &&
            rEntry.updatedAt.isAfter(lastSyncedAt) &&
            !lEntry.isDeleted &&
            !rEntry.isDeleted;

        if (rEntry.updatedAt.isAfter(lEntry.updatedAt)) {
          final combinedHistory = _mergeHistory(rEntry.history, lEntry.history);
          mergedEntries[rEntry.id] = rEntry.copyWith(history: combinedHistory);
          updatedFromRemote++;
          localChanged = true;
          if (bothEditedAfterLastSync) {
            final conflictCopy = _buildConflictCopy(lEntry);
            mergedEntries[conflictCopy.id] = conflictCopy;
            conflictCopiesCreated++;
            remoteNeedsUpdate = true;
          }
        } else if (lEntry.updatedAt.isAfter(rEntry.updatedAt)) {
          final combinedHistory = _mergeHistory(lEntry.history, rEntry.history);
          mergedEntries[rEntry.id] = lEntry.copyWith(history: combinedHistory);
          remoteNeedsUpdate = true;
          if (bothEditedAfterLastSync) {
            final conflictCopy = _buildConflictCopy(rEntry);
            mergedEntries[conflictCopy.id] = conflictCopy;
            conflictCopiesCreated++;
            localChanged = true;
          }
        } else {
          // Exact tie on timestamp: deterministic tie-breaker by higher revision
          if (rEntry.revision > lEntry.revision) {
            mergedEntries[rEntry.id] = rEntry;
            updatedFromRemote++;
            localChanged = true;
          } else {
            remoteNeedsUpdate = true;
          }
        }
      }
    }

    // Entries existing only locally need to be pushed to remote
    for (final lEntry in local.entries) {
      if (!remoteEntryIds.contains(lEntry.id)) {
        remoteNeedsUpdate = true;
      }
    }

    // Preserve deterministic canonical vaultId (prefer local if already synced, else remote)
    final canonicalVaultId = local.vaultId;
    final latestUpdatedAt = local.updatedAt.isAfter(remote.updatedAt)
        ? local.updatedAt
        : remote.updatedAt;

    final merged = VaultData(
      vaultId: canonicalVaultId,
      schemaVersion: local.schemaVersion >= remote.schemaVersion
          ? local.schemaVersion
          : remote.schemaVersion,
      categories: mergedCategories.values.toList(),
      entries: mergedEntries.values.toList(),
      updatedAt: (localChanged || remoteNeedsUpdate)
          ? DateTime.now().toUtc()
          : latestUpdatedAt,
    );

    return VaultMergeResult(
      merged: merged,
      addedFromRemote: addedFromRemote,
      updatedFromRemote: updatedFromRemote,
      conflictCopiesCreated: conflictCopiesCreated,
      localChanged: localChanged,
      remoteNeedsUpdate: remoteNeedsUpdate,
    );
  }

  static List<CredentialSnapshot> _mergeHistory(
    List<CredentialSnapshot> primary,
    List<CredentialSnapshot> secondary,
  ) {
    final byTimestamp = <String, CredentialSnapshot>{};
    for (final s in [...primary, ...secondary]) {
      byTimestamp[s.savedAt.toUtc().toIso8601String()] = s;
    }
    final merged = byTimestamp.values.toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    if (merged.length > CredentialEntry.maxHistorySnapshots) {
      return merged.sublist(0, CredentialEntry.maxHistorySnapshots);
    }
    return merged;
  }

  static CredentialEntry _buildConflictCopy(CredentialEntry older) {
    final now = DateTime.now().toUtc();
    final suffix = older.title.endsWith('(Conflict Copy)')
        ? ''
        : ' (Conflict Copy)';
    return older.copyWith(
      id: _uuid.v4(),
      title: '${older.title}$suffix',
      updatedAt: now,
      createdAt: now,
      clearDeletedAt: true,
      revision: 1,
    );
  }
}
