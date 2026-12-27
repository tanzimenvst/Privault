import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/models/vault_models.dart';
import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';
import '../totp/totp_code_tile.dart';
import 'credential_editor_screen.dart';

class CredentialDetailScreen extends StatefulWidget {
  final VaultController controller;
  final String entryId;

  const CredentialDetailScreen({
    super.key,
    required this.controller,
    required this.entryId,
  });

  @override
  State<CredentialDetailScreen> createState() => _CredentialDetailScreenState();
}

class _CredentialDetailScreenState extends State<CredentialDetailScreen> {
  final Set<String> _revealedFieldIds = {};

  Future<void> _copyField(CredentialField field) async {
    await widget.controller.copySecretToClipboard(field.value);
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          field.isSecret
              ? '${field.label} copied · Clipboard auto-clears in 30s'
              : '${field.label} copied to clipboard',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _showVersionHistory(CredentialEntry entry) async {
    final dateFmt = DateFormat('MMM d, yyyy · h:mm a');
    final revealedSnapshots = <int>{};

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.35,
          builder: (ctx, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  children: [
                    const Icon(Icons.history_rounded),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Version History (${entry.history.length})',
                            style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                          Text(
                            'Saved automatically before every edit · Synced across devices',
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: entry.history.isEmpty
                    ? const Center(
                        child: Text('No previous versions yet for this entry.'),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.all(16),
                        itemCount: entry.history.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (ctx, index) {
                          final snap = entry.history[index];
                          final revealed = revealedSnapshots.contains(index);
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              snap.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            Text(
                                              dateFmt.format(
                                                  snap.savedAt.toLocal()),
                                              style: Theme.of(ctx)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: revealed
                                            ? 'Hide secrets'
                                            : 'Reveal secrets',
                                        icon: Icon(
                                          revealed
                                              ? Icons.visibility_off_outlined
                                              : Icons.visibility_outlined,
                                          size: 20,
                                        ),
                                        onPressed: () => setModalState(() {
                                          if (revealed) {
                                            revealedSnapshots.remove(index);
                                          } else {
                                            revealedSnapshots.add(index);
                                          }
                                        }),
                                      ),
                                      FilledButton.tonalIcon(
                                        onPressed: () async {
                                          await widget.controller
                                              .restoreEntrySnapshot(
                                            entryId: entry.id,
                                            snapshot: snap,
                                          );
                                          if (ctx.mounted) {
                                            Navigator.pop(ctx);
                                          }
                                          if (mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'Restored previous version & syncing across devices.',
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.restore_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Restore'),
                                      ),
                                    ],
                                  ),
                                  const Divider(height: 16),
                                  for (final f in snap.fields)
                                    Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 4),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 130,
                                            child: Text(
                                              '${f.label}:',
                                              style: Theme.of(ctx)
                                                  .textTheme
                                                  .labelMedium,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              f.value.isEmpty
                                                  ? '—'
                                                  : (f.isSecret && !revealed
                                                      ? '••••••••'
                                                      : f.value),
                                              style: TextStyle(
                                                fontFamily: f.isSecret
                                                    ? 'monospace'
                                                    : null,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (snap.notes.trim().isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Notes: ${snap.notes}',
                                      style: Theme.of(ctx).textTheme.bodySmall,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(CredentialEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Credential?'),
        content: Text(
          'Delete "${entry.title}"? This deletion will also sync across your other device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.crimsonDanger,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteEntry(entry.id);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final vault = widget.controller.vault;
        if (vault == null) return const SizedBox.shrink();

        final matches =
            vault.activeEntries.where((e) => e.id == widget.entryId);
        if (matches.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Credential')),
            body: const Center(child: Text('This credential was deleted.')),
          );
        }
        final entry = matches.first;
        final category = vault.categories.firstWhere(
          (c) => c.id == entry.categoryId,
          orElse: () => VaultCategory.builtInDefaults().last,
        );
        final theme = Theme.of(context);
        final dateFmt = DateFormat('MMM d, yyyy · h:mm a');

        return Scaffold(
          appBar: AppBar(
            title: Text(entry.title),
            actions: [
              if (entry.history.isNotEmpty)
                IconButton(
                  tooltip: 'Version History (${entry.history.length})',
                  icon: Badge.count(
                    count: entry.history.length,
                    child: const Icon(Icons.history_rounded),
                  ),
                  onPressed: () => _showVersionHistory(entry),
                ),
              IconButton(
                tooltip: entry.isFavorite ? 'Remove favorite' : 'Favorite',
                icon: Icon(
                  entry.isFavorite
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  color: entry.isFavorite ? Colors.amber : null,
                ),
                onPressed: () => widget.controller.toggleFavorite(entry.id),
              ),
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_rounded),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CredentialEditorScreen(
                      controller: widget.controller,
                      existingEntry: entry,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () => _confirmDelete(entry),
              ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: Color(category.colorValue)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              AppTheme.categoryIcon(category.iconKey),
                              color: Color(category.colorValue),
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.title,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Chip(
                                      label: Text(category.name),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    if (entry.subtitle.isNotEmpty)
                                      Text(
                                        entry.subtitle,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          color: theme
                                              .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < entry.fields.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _buildFieldTile(entry.fields[i], theme),
                        ],
                      ],
                    ),
                  ),
                  if (entry.notes.trim().isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Notes',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SelectableText(entry.notes),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (entry.history.isNotEmpty) ...[
                    Center(
                      child: OutlinedButton.icon(
                        onPressed: () => _showVersionHistory(entry),
                        icon: const Icon(Icons.history_rounded, size: 18),
                        label: Text(
                          'View Previous Versions (${entry.history.length})',
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'Last updated: ${dateFmt.format(entry.updatedAt.toLocal())}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFieldTile(CredentialField field, ThemeData theme) {
    if (field.type == CredentialFieldType.totp && field.value.trim().isNotEmpty) {
      return TotpCodeTile(
        label: field.label,
        rawSecretOrUri: field.value,
        onCopyCode: (code) async {
          await widget.controller.copySecretToClipboard(code);
          if (!mounted) return;
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${field.label} code copied · Clipboard auto-clears in 30s',
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        },
      );
    }

    final isRevealed = !field.isSecret || _revealedFieldIds.contains(field.id);
    final displayValue = field.value.isEmpty
        ? '—'
        : (isRevealed ? field.value : '••••••••••••');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      title: Text(
        field.label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: SelectableText(
          displayValue,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontFamily: field.isSecret ? 'monospace' : null,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (field.isSecret && field.value.isNotEmpty)
            IconButton(
              tooltip: isRevealed ? 'Hide' : 'Reveal',
              icon: Icon(
                isRevealed
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: () {
                setState(() {
                  if (isRevealed) {
                    _revealedFieldIds.remove(field.id);
                  } else {
                    _revealedFieldIds.add(field.id);
                  }
                });
              },
            ),
          if (field.value.isNotEmpty)
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () => _copyField(field),
            ),
        ],
      ),
    );
  }
}
