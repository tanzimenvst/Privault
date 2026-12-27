import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';
import '../vault/credential_detail_screen.dart';
import 'totp_code_tile.dart';
import 'totp_setup_dialog.dart';

/// Dedicated Authenticator screen listing every active 2FA TOTP code across
/// the entire vault with live 30s countdowns and 1-tap copy.
class AuthenticatorScreen extends StatefulWidget {
  final VaultController controller;

  const AuthenticatorScreen({super.key, required this.controller});

  @override
  State<AuthenticatorScreen> createState() => _AuthenticatorScreenState();
}

class _AuthenticatorScreenState extends State<AuthenticatorScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _addQuickTotpEntry() async {
    final result = await showTotpSetupDialog(
      context,
      controller: widget.controller,
      initialLabel: '2FA Authenticator',
    );
    if (result == null || !mounted) return;

    final vault = widget.controller.vault;
    if (vault == null) return;

    final activeEntries = List<CredentialEntry>.from(vault.activeEntries)
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final activeCats = vault.activeCategories;
    final catMap = {for (final c in activeCats) c.id: c};

    final issuerTitle = result.config.issuer.isNotEmpty
        ? result.config.issuer
        : result.label.replaceAll(RegExp(r'\s*2FA$', caseSensitive: false), '');

    // Auto-match existing entry if its title matches the QR issuer (e.g. "GitHub")
    CredentialEntry? matchedEntry;
    if (issuerTitle.trim().isNotEmpty) {
      final needle = issuerTitle.trim().toLowerCase();
      for (final e in activeEntries) {
        if (e.title.toLowerCase().contains(needle) ||
            needle.contains(e.title.toLowerCase())) {
          matchedEntry = e;
          break;
        }
      }
    }

    var attachToExisting = activeEntries.isNotEmpty;
    String? selectedEntryId =
        matchedEntry?.id ?? (activeEntries.isNotEmpty ? activeEntries.first.id : null);
    final titleCtrl = TextEditingController(
      text: issuerTitle.trim().isEmpty ? '2FA Account' : issuerTitle.trim(),
    );
    var selectedCategoryId = VaultCategory.othersId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Save 2FA Authenticator'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (activeEntries.isNotEmpty) ...[
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.link_rounded, size: 16),
                        label: Text('Attach Existing'),
                      ),
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.add_rounded, size: 16),
                        label: Text('Create New'),
                      ),
                    ],
                    selected: {attachToExisting},
                    onSelectionChanged: (s) =>
                        setModalState(() => attachToExisting = s.first),
                  ),
                  const SizedBox(height: 14),
                ],
                if (attachToExisting && activeEntries.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    initialValue: activeEntries.any((e) => e.id == selectedEntryId)
                        ? selectedEntryId
                        : activeEntries.first.id,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Select Existing Credential',
                      prefixIcon: Icon(Icons.lock_outline_rounded),
                    ),
                    items: activeEntries.map((e) {
                      final catName = catMap[e.categoryId]?.name ?? 'Others';
                      return DropdownMenuItem(
                        value: e.id,
                        child: Text(
                          '${e.title}  ($catName)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedEntryId = v);
                    },
                  ),
                ] else ...[
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Service / Account Name *',
                      hintText: 'e.g., GitHub, Google, AWS',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue:
                        activeCats.any((c) => c.id == selectedCategoryId)
                            ? selectedCategoryId
                            : activeCats.first.id,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: activeCats
                        .map((c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(c.name),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedCategoryId = v);
                    },
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(attachToExisting ? 'Attach & Save' : 'Create & Save'),
            ),
          ],
        ),
      ),
    );

    final finalTitle = titleCtrl.text.trim();
    titleCtrl.dispose();
    if (confirmed != true) return;

    final totpField = CredentialField.create(
      label: result.label,
      value: result.config.toOtpAuthUri(),
      isSecret: true,
      type: CredentialFieldType.totp,
    );

    if (attachToExisting && selectedEntryId != null) {
      final matches = activeEntries.where((e) => e.id == selectedEntryId);
      if (matches.isEmpty) return;
      final existing = matches.first;
      final updated = existing.copyWith(
        fields: [...existing.fields, totpField],
      );
      await widget.controller.upsertEntry(updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Attached 2FA Authenticator to "${existing.title}" · Syncing',
            ),
          ),
        );
      }
      return;
    }

    if (finalTitle.isEmpty) return;
    final entry = CredentialEntry.create(
      categoryId: selectedCategoryId,
      title: finalTitle,
      subtitle: result.config.account,
      fields: [
        if (result.config.account.isNotEmpty)
          CredentialField.create(
            label: 'Account / Username',
            value: result.config.account,
          ),
        totpField,
      ],
    );

    await widget.controller.upsertEntry(entry);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Added 2FA Authenticator for "$finalTitle" · Syncing across devices',
          ),
        ),
      );
    }
  }

  Future<void> _copyCode(String title, String code) async {
    await widget.controller.copySecretToClipboard(code);
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$title 2FA code copied · Clipboard clears in 30s'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final vault = widget.controller.vault;
        if (vault == null) return const SizedBox.shrink();

        final catMap = {for (final c in vault.activeCategories) c.id: c};
        final items = <(CredentialEntry, CredentialField)>[];
        for (final entry in vault.activeEntries) {
          for (final field in entry.fields) {
            if (field.type == CredentialFieldType.totp &&
                field.value.trim().isNotEmpty) {
              if (_query.isNotEmpty) {
                final q = _query.toLowerCase();
                final hit = entry.title.toLowerCase().contains(q) ||
                    entry.subtitle.toLowerCase().contains(q) ||
                    field.label.toLowerCase().contains(q);
                if (!hit) continue;
              }
              items.add((entry, field));
            }
          }
        }

        items.sort((a, b) {
          if (a.$1.isFavorite != b.$1.isFavorite) {
            return a.$1.isFavorite ? -1 : 1;
          }
          return a.$1.title.toLowerCase().compareTo(b.$1.title.toLowerCase());
        });

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _query = v.trim()),
                          decoration: InputDecoration(
                            hintText: 'Search 2FA accounts (GitHub, Google, AWS...)',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _query.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _query = '');
                                    },
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: _addQuickTotpEntry,
                        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                        label: const Text('Add 2FA'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.phonelink_lock_rounded,
                                  size: 64,
                                  color: theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.4),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  _query.isNotEmpty
                                      ? 'No matching 2FA authenticators'
                                      : 'Built-in 2FA Authenticator (RFC 6238)',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _query.isNotEmpty
                                      ? 'Try a different search term.'
                                      : 'Scan a QR code on Android or paste any Base32 setup key from GitHub, Google, GitLab, or AWS. Codes stay 100% offline & sync encrypted across devices.',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                if (_query.isEmpty) ...[
                                  const SizedBox(height: 16),
                                  FilledButton.icon(
                                    onPressed: _addQuickTotpEntry,
                                    icon: const Icon(Icons.add_rounded),
                                    label: const Text('Add Your First 2FA Code'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final (entry, field) = items[index];
                            final cat = catMap[entry.categoryId] ??
                                VaultCategory.builtInDefaults().last;
                            return Card(
                              child: TotpCodeTile(
                                label: entry.title,
                                subtitle: entry.subtitle.isNotEmpty
                                    ? '${entry.subtitle} · ${field.label}'
                                    : field.label,
                                rawSecretOrUri: field.value,
                                leading: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Color(cat.colorValue)
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    AppTheme.categoryIcon(cat.iconKey),
                                    color: Color(cat.colorValue),
                                  ),
                                ),
                                onCopyCode: (code) =>
                                    _copyCode(entry.title, code),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CredentialDetailScreen(
                                      controller: widget.controller,
                                      entryId: entry.id,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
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
