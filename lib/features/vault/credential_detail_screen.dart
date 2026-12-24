import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/models/vault_models.dart';
import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';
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
