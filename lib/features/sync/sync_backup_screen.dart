import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/crypto/vault_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';
import 'sync_coordinator.dart';

class SyncBackupScreen extends StatefulWidget {
  final VaultController controller;

  const SyncBackupScreen({super.key, required this.controller});

  @override
  State<SyncBackupScreen> createState() => _SyncBackupScreenState();
}

class _SyncBackupScreenState extends State<SyncBackupScreen> {
  bool _driveConnected = false;
  String? _driveEmail;
  bool _driveBusy = false;

  @override
  void initState() {
    super.initState();
    _loadDriveStatus();
  }

  Future<void> _loadDriveStatus() async {
    final drive = widget.controller.syncCoordinator.driveSync;
    final connected = await drive.isConnected();
    final email = await drive.connectedEmail();
    if (mounted) {
      setState(() {
        _driveConnected = connected;
        _driveEmail = email;
      });
    }
  }

  Future<void> _connectGoogleDrive() async {
    final drive = widget.controller.syncCoordinator.driveSync;
    final existingId = await drive.getEffectiveClientId();
    final existingSecret = await drive.getEffectiveClientSecret();

    final idCtrl = TextEditingController(text: existingId);
    final secretCtrl = TextEditingController(text: existingSecret);

    if (!mounted) return;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect Google Drive (Encrypted Fallback)'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Privault uses the direct Google Drive API (no desktop app required) and stores only an encrypted .privault file inside Drive\'s hidden App Data folder.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Google OAuth Client ID *',
                    hintText: 'xxxx.apps.googleusercontent.com',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: secretCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Client Secret (Desktop OAuth client)',
                  ),
                ),
                const SizedBox(height: 12),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text(
                    'How to get a free OAuth Client ID (3 mins)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  children: const [
                    Text(
                      '1. Open console.cloud.google.com and create a free project (no credit card needed).\n'
                      '2. Enable "Google Drive API" in APIs & Services.\n'
                      '3. Configure OAuth Consent Screen (External, add your Gmail under Test Users).\n'
                      '4. Create Credentials → OAuth client ID → Application type: Desktop app.\n'
                      '5. Paste the Client ID & Client Secret above and click Connect.',
                      style: TextStyle(fontSize: 12.5, height: 1.45),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign In with Google'),
          ),
        ],
      ),
    );

    if (proceed != true) {
      idCtrl.dispose();
      secretCtrl.dispose();
      return;
    }

    setState(() => _driveBusy = true);
    try {
      final email = await widget.controller.runWithAutoLockSuspended(
        () => drive.connectAccount(
          overrideClientId: idCtrl.text,
          overrideClientSecret: secretCtrl.text,
        ),
      );
      await _loadDriveStatus();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Connected Google Drive ($email)')),
        );
      }
      await widget.controller.syncCoordinator.syncNow();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Google Drive sign-in failed: $e'),
            backgroundColor: AppTheme.crimsonDanger,
          ),
        );
      }
    } finally {
      idCtrl.dispose();
      secretCtrl.dispose();
      if (mounted) setState(() => _driveBusy = false);
    }
  }

  Future<void> _disconnectGoogleDrive() async {
    await widget.controller.syncCoordinator.driveSync.disconnect();
    await _loadDriveStatus();
  }

  Future<void> _uploadAndDecryptFile() async {
    final Uint8List? bytes = await widget.controller.runWithAutoLockSuspended(
      () => widget.controller.externalBackup.pickEncryptedVaultFile(),
    );
    if (bytes == null || !mounted) return;

    if (!VaultCrypto.isPrivaultFile(bytes)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selected file is not a valid encrypted .privault file.'),
          backgroundColor: AppTheme.crimsonDanger,
        ),
      );
      return;
    }

    final passCtrl = TextEditingController();
    VaultData? decrypted;
    String? error;
    var decrypting = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return AlertDialog(
            title: const Text('Decrypt .privault Backup'),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter the Master Passphrase that encrypted this external backup file:',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Master Passphrase',
                      prefixIcon: Icon(Icons.key_rounded),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: const TextStyle(color: AppTheme.crimsonDanger),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: decrypting
                    ? null
                    : () async {
                        setModalState(() {
                          decrypting = true;
                          error = null;
                        });
                        try {
                          decrypted =
                              await widget.controller.decryptUploadedFile(
                            encryptedBytes: bytes,
                            passphrase: passCtrl.text,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                        } on VaultCryptoException catch (e) {
                          setModalState(() {
                            decrypting = false;
                            error = e.message;
                          });
                        }
                      },
                child: const Text('Decrypt File'),
              ),
            ],
          );
        },
      ),
    );
    passCtrl.dispose();

    if (decrypted == null || !mounted) return;
    final importedVault = decrypted!;

    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Backup Decrypted Successfully'),
        content: Text(
          'Found ${importedVault.activeEntries.length} credentials across '
          '${importedVault.activeCategories.length} categories.\n\n'
          'How would you like to import this data?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'replace'),
            child: const Text('Replace Current Vault'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'merge'),
            child: const Text('Merge Latest (Recommended)'),
          ),
        ],
      ),
    );

    if (mode == null) return;
    final result = await widget.controller.applyImportedVault(
      imported: importedVault,
      replaceExisting: mode == 'replace',
    );
    if (!mounted) return;
    final msg = mode == 'replace'
        ? 'Vault restored from external backup.'
        : 'Merged backup (${result?.addedFromRemote ?? 0} added, ${result?.updatedFromRemote ?? 0} updated).';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _exportManualCopy() async {
    final path = await widget.controller.runWithAutoLockSuspended(
      () => widget.controller.exportManualBackup(),
    );
    if (!mounted) return;
    if (path != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Encrypted backup exported to $path')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fmt = DateFormat('MMM d, yyyy · h:mm a');

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.controller.syncCoordinator,
        widget.controller.externalBackup,
      ]),
      builder: (context, _) {
        final sync = widget.controller.syncCoordinator.status;
        final usb = widget.controller.externalBackup.status;
        final isSyncing = sync.phase == SyncPhase.checkingLan ||
            sync.phase == SyncPhase.syncingDrive;

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // 1. Hybrid Sync Card (Option A LAN -> Option B Google Drive)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              sync.phase == SyncPhase.offlinePending
                                  ? Icons.cloud_off_rounded
                                  : Icons.sync_lock_rounded,
                              color: _syncColor(sync.phase),
                              size: 28,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Device Sync (Android ↔ Windows)',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    sync.message,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: _syncColor(sync.phase),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: isSyncing
                                  ? null
                                  : () => widget.controller.syncCoordinator
                                      .syncNow(),
                              icon: isSyncing
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.sync_rounded, size: 18),
                              label: const Text('Sync Now'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            const Chip(
                              avatar: Icon(Icons.wifi_rounded, size: 16),
                              label: Text('1. Same Wi-Fi Direct (LAN)'),
                            ),
                            Chip(
                              avatar: Icon(
                                _driveConnected
                                    ? Icons.cloud_done_rounded
                                    : Icons.cloud_outlined,
                                size: 16,
                              ),
                              label: Text(
                                _driveConnected
                                    ? '2. Google Drive Ready'
                                    : '2. Google Drive Fallback (Not linked)',
                              ),
                            ),
                            if (sync.lastSyncedAt != null)
                              Chip(
                                avatar: const Icon(Icons.schedule_rounded, size: 16),
                                label: Text(
                                  'Last sync: ${fmt.format(sync.lastSyncedAt!.toLocal())}',
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Divider(),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.add_to_drive_rounded),
                          title: Text(
                            _driveConnected
                                ? 'Google Drive Connected'
                                : 'Google Drive Encrypted Fallback',
                          ),
                          subtitle: Text(
                            _driveConnected
                                ? (_driveEmail ?? 'Hidden appDataFolder linked')
                                : 'Auto-syncs encrypted .privault when devices are not on the same Wi-Fi (no Drive desktop app needed)',
                          ),
                          trailing: _driveBusy
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : (_driveConnected
                                  ? OutlinedButton(
                                      onPressed: _disconnectGoogleDrive,
                                      child: const Text('Disconnect'),
                                    )
                                  : FilledButton.tonal(
                                      onPressed: _connectGoogleDrive,
                                      child: const Text('Connect'),
                                    )),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // 2. External Storage One-Way Backup Card (Device -> External ONLY)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              usb.isConnected
                                  ? Icons.usb_rounded
                                  : Icons.usb_off_rounded,
                              color: usb.isConnected
                                  ? AppTheme.emeraldOk
                                  : theme.colorScheme.onSurfaceVariant,
                              size: 28,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'External Storage Backup (Device → External)',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    usb.statusMessage,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: usb.isConnected
                                          ? AppTheme.emeraldOk
                                          : theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.arrow_forward_rounded, size: 18),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Strict one-way auto-sync: connects → automatically writes encrypted privault_backup.privault (+ .bak copy). External files are never read back unless you upload them below.',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (usb.lastBackupAt != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Last external backup: ${fmt.format(usb.lastBackupAt!.toLocal())}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            FilledButton.icon(
                              onPressed: () async {
                                final ok = await widget.controller
                                    .runWithAutoLockSuspended(
                                  () => widget.controller.externalBackup
                                      .pairExternalStorage(),
                                );
                                if (ok && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'External storage paired! Automatic one-way backup is active.',
                                      ),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.sd_storage_rounded, size: 18),
                              label: Text(
                                usb.isPaired
                                    ? 'Change Paired External Drive'
                                    : 'Pair External Drive / USB',
                              ),
                            ),
                            if (usb.isPaired)
                              OutlinedButton.icon(
                                onPressed: usb.isBackingUp
                                    ? null
                                    : () => widget.controller.externalBackup
                                        .backupNow(),
                                icon: const Icon(Icons.backup_rounded, size: 18),
                                label: const Text('Push Backup Now'),
                              ),
                            if (usb.isPaired)
                              TextButton(
                                onPressed: () => widget
                                    .controller.externalBackup
                                    .unpairExternalStorage(),
                                child: const Text('Unpair'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // 3. Manual Upload & Decrypt `.privault` Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.upload_file_rounded, size: 26),
                            const SizedBox(width: 12),
                            Text(
                              'Decrypt / Restore Encrypted Backup File',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Files on your external storage are encrypted with Argon2id + AES-256-GCM and can only be decrypted by uploading them here with your Master Passphrase.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: _uploadAndDecryptFile,
                              icon: const Icon(Icons.lock_open_rounded),
                              label: const Text('Upload & Decrypt .privault File'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _exportManualCopy,
                              icon: const Icon(Icons.download_rounded),
                              label: const Text('Export Encrypted Copy'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Color _syncColor(SyncPhase phase) {
    switch (phase) {
      case SyncPhase.synced:
        return AppTheme.emeraldOk;
      case SyncPhase.offlinePending:
        return AppTheme.amberWarn;
      case SyncPhase.error:
        return AppTheme.crimsonDanger;
      default:
        return AppTheme.navyPrimary;
    }
  }
}
