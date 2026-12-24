import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';

class SettingsScreen extends StatelessWidget {
  final VaultController controller;

  const SettingsScreen({super.key, required this.controller});

  Future<void> _showUpdatePinDialog(BuildContext context) async {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Set / Change Windows PIN'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                decoration: const InputDecoration(
                  labelText: 'New PIN (4–8 digits)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                decoration: const InputDecoration(
                  labelText: 'Confirm New PIN',
                  counterText: '',
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!, style: const TextStyle(color: AppTheme.crimsonDanger)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final p = pinCtrl.text.trim();
                if (p.length < 4 || p.length > 8 || int.tryParse(p) == null) {
                  setModalState(() => error = 'Enter a 4 to 8 digit PIN.');
                  return;
                }
                if (p != confirmCtrl.text.trim()) {
                  setModalState(() => error = 'PINs do not match.');
                  return;
                }
                await controller.updatePin(p);
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('PIN updated successfully.')),
                  );
                }
              },
              child: const Text('Save PIN'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _showChangeMasterPassphraseDialog(BuildContext context) async {
    final curCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Change Master Passphrase'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Note: Both your Phone and Laptop must use the same Master Passphrase to sync together.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: curCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Current Master Passphrase',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New Master Passphrase (min 8 chars)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm New Master Passphrase',
                    ),
                  ),
                  if (controller.isWindows && controller.pinConfigured) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: pinCtrl,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 8,
                      decoration: const InputDecoration(
                        labelText: 'Windows PIN (to re-seal locally)',
                        counterText: '',
                      ),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!,
                        style: const TextStyle(color: AppTheme.crimsonDanger)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (newCtrl.text.length < 8) {
                  setModalState(
                      () => error = 'New passphrase must be at least 8 chars.');
                  return;
                }
                if (newCtrl.text != confirmCtrl.text) {
                  setModalState(() => error = 'New passphrases do not match.');
                  return;
                }
                final ok = await controller.changeMasterPassphrase(
                  currentPassphrase: curCtrl.text,
                  newPassphrase: newCtrl.text,
                  currentPinToRewrap: pinCtrl.text.trim(),
                );
                if (!ok) {
                  setModalState(
                      () => error = 'Current Master Passphrase is incorrect.');
                  return;
                }
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Master Passphrase updated & vault re-encrypted.'),
                    ),
                  );
                }
              },
              child: const Text('Update Passphrase'),
            ),
          ],
        ),
      ),
    );

    curCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
    pinCtrl.dispose();
  }

  Future<void> _showTrashDialog(BuildContext context) async {
    final dateFmt = DateFormat('MMM d, yyyy · h:mm a');
    await showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (ctx, _) {
          final deleted = controller.vault?.deletedEntries ?? const [];
          return AlertDialog(
            title: Text('Recently Deleted (${deleted.length})'),
            content: SizedBox(
              width: 440,
              height: deleted.isEmpty ? 100 : 340,
              child: deleted.isEmpty
                  ? const Center(
                      child: Text('No deleted credentials in Trash.'),
                    )
                  : ListView.separated(
                      itemCount: deleted.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (ctx, idx) {
                        final entry = deleted[idx];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(entry.title),
                          subtitle: Text(
                            'Deleted ${dateFmt.format((entry.deletedAt ?? entry.updatedAt).toLocal())}',
                          ),
                          trailing: FilledButton.tonalIcon(
                            onPressed: () async {
                              await controller.restoreDeletedEntry(entry.id);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Restored "${entry.title}" & syncing.',
                                    ),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.restore_rounded, size: 18),
                            label: const Text('Restore'),
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showAddCategoryDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    var iconKey = 'folder';
    var colorVal = AppTheme.availableColorValues.first;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('New Category'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Category Name',
                    hintText: 'e.g., Social Media, Work, Crypto',
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Icon'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: AppTheme.availableIconKeys.map((k) {
                    final selected = iconKey == k;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setModalState(() => iconKey = k),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: selected
                              ? Color(colorVal).withValues(alpha: 0.18)
                              : null,
                          border: Border.all(
                            color: selected
                                ? Color(colorVal)
                                : Colors.grey.withValues(alpha: 0.3),
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          AppTheme.categoryIcon(k),
                          size: 20,
                          color: selected ? Color(colorVal) : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Text('Color'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: AppTheme.availableColorValues.map((c) {
                    final selected = colorVal == c;
                    return GestureDetector(
                      onTap: () => setModalState(() => colorVal = c),
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: Color(c),
                        child: selected
                            ? const Icon(Icons.check, size: 16, color: Colors.white)
                            : null,
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await controller.addCustomCategory(
                  name: nameCtrl.text.trim(),
                  iconKey: iconKey,
                  colorValue: colorVal,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final categories = controller.vault?.activeCategories ?? const [];
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Security & Unlock',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      if (controller.isAndroid)
                        SwitchListTile(
                          secondary: const Icon(Icons.fingerprint_rounded),
                          title: const Text('Fingerprint Biometric Unlock'),
                          subtitle: Text(
                            controller.biometricAvailable
                                ? 'Require fingerprint whenever Privault opens'
                                : 'No fingerprint/biometric enrolled on this phone',
                          ),
                          value: controller.biometricEnabled,
                          onChanged: controller.biometricAvailable
                              ? (v) async {
                                  final res =
                                      await controller.setBiometricEnabled(v);
                                  if (!res.success && context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(res.errorMessage ??
                                            'Could not update biometric setting.'),
                                      ),
                                    );
                                  }
                                }
                              : null,
                        ),
                      if (controller.isWindows)
                        ListTile(
                          leading: const Icon(Icons.pin_rounded),
                          title: const Text('Laptop Unlock PIN'),
                          subtitle: Text(
                            controller.pinConfigured
                                ? 'PIN protection enabled (with failed-attempt lockout)'
                                : 'Set up a quick PIN for Windows unlock',
                          ),
                          trailing: OutlinedButton(
                            onPressed: () => _showUpdatePinDialog(context),
                            child: Text(
                                controller.pinConfigured ? 'Change' : 'Set PIN'),
                          ),
                        ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.key_rounded),
                        title: const Text('Master Passphrase'),
                        subtitle: const Text(
                          'Encrypts .privault backups & authenticates sync',
                        ),
                        trailing: OutlinedButton(
                          onPressed: () =>
                              _showChangeMasterPassphraseDialog(context),
                          child: const Text('Change'),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.restore_from_trash_rounded),
                        title: const Text('Recently Deleted (Trash)'),
                        subtitle: Text(
                          '${controller.vault?.deletedEntries.length ?? 0} deleted credential(s) available to restore',
                        ),
                        trailing: OutlinedButton(
                          onPressed: () => _showTrashDialog(context),
                          child: const Text('Open'),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.timer_outlined),
                        title: const Text('Auto-Lock Inactivity Timer'),
                        subtitle: Text(
                          'Automatically lock after ${controller.autoLockMinutes} minute(s) idle',
                        ),
                        trailing: DropdownButton<int>(
                          value: controller.autoLockMinutes,
                          underline: const SizedBox.shrink(),
                          items: const [1, 2, 5, 10, 30]
                              .map((m) => DropdownMenuItem(
                                    value: m,
                                    child: Text('$m min'),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) controller.setAutoLockMinutes(v);
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Credential Categories',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _showAddCategoryDialog(context),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Category'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < categories.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: Icon(
                            AppTheme.categoryIcon(categories[i].iconKey),
                            color: Color(categories[i].colorValue),
                          ),
                          title: Text(categories[i].name),
                          trailing: categories[i].isBuiltIn
                              ? const Chip(
                                  label: Text('Built-in'),
                                  visualDensity: VisualDensity.compact,
                                )
                              : IconButton(
                                  tooltip: 'Delete custom category',
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  onPressed: () => controller
                                      .deleteCustomCategory(categories[i].id),
                                ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 20),
                Text(
                  'Appearance & Device Info',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.palette_outlined),
                        title: const Text('Theme'),
                        trailing: SegmentedButton<ThemeMode>(
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.system,
                              label: Text('Auto'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              label: Text('Light'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              label: Text('Dark'),
                            ),
                          ],
                          selected: {controller.themeMode},
                          onSelectionChanged: (s) =>
                              controller.setThemeMode(s.first),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.verified_user_outlined),
                        title: const Text('LAN Pairing Fingerprint'),
                        subtitle: Text(
                          '${controller.lanPairingFingerprint.toUpperCase()} · Must match on Phone & Laptop for Wi-Fi sync',
                          style: const TextStyle(fontFamily: 'monospace'),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.lock_rounded),
                        title: const Text('Lock Privault Now'),
                        subtitle: const Text(
                          'Clears decrypted vault and passphrase from memory immediately',
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: () => controller.lockVault(),
                          child: const Text('Lock'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
