import 'package:material_ui/material_ui.dart';

import '../../core/models/vault_models.dart';
import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';
import '../settings/settings_screen.dart';
import '../sync/sync_backup_screen.dart';
import '../sync/sync_coordinator.dart';
import '../totp/authenticator_screen.dart';
import 'credential_detail_screen.dart';
import 'credential_editor_screen.dart';

class VaultHomeScreen extends StatefulWidget {
  final VaultController controller;

  const VaultHomeScreen({super.key, required this.controller});

  @override
  State<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends State<VaultHomeScreen> {
  int _navIndex = 0; // 0 = Vault, 1 = 2FA Codes, 2 = Sync & USB, 3 = Settings
  String _selectedCategoryId = 'favorites'; // 'favorites' (default), 'all', or categoryId
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openEditor({String? initialCatId}) {
    final resolvedCat = (initialCatId != null &&
            initialCatId != 'all' &&
            initialCatId != 'favorites')
        ? initialCatId
        : VaultCategory.bankId;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CredentialEditorScreen(
          controller: widget.controller,
          initialCategoryId: resolvedCat,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 820;

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.controller,
        widget.controller.syncCoordinator,
        widget.controller.externalBackup,
      ]),
      builder: (context, _) {
        final vault = widget.controller.vault;
        if (vault == null) return const SizedBox.shrink();

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset('Icon.png', width: 28, height: 28),
                ),
                const SizedBox(width: 10),
                Text(
                  _navIndex == 0
                      ? 'Privault'
                      : (_navIndex == 1
                          ? '2FA Authenticator'
                          : (_navIndex == 2
                              ? 'Sync & External Backup'
                              : 'Settings')),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            actions: [
              _buildStatusPill(context),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Lock Privault',
                icon: const Icon(Icons.lock_outline_rounded),
                onPressed: () => widget.controller.lockVault(),
              ),
              const SizedBox(width: 6),
            ],
          ),
          body: isWide
              ? Row(
                  children: [
                    _buildDesktopSidebar(context, vault),
                    const VerticalDivider(width: 1),
                    Expanded(child: _buildActiveBody(vault, isWide: true)),
                  ],
                )
              : _buildActiveBody(vault, isWide: false),
          floatingActionButton: _navIndex == 0
              ? FloatingActionButton.extended(
                  onPressed: () =>
                      _openEditor(initialCatId: _selectedCategoryId),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add Credential'),
                )
              : null,
          bottomNavigationBar: isWide
              ? null
              : NavigationBar(
                  selectedIndex: _navIndex,
                  onDestinationSelected: (i) => setState(() => _navIndex = i),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.shield_outlined),
                      selectedIcon: Icon(Icons.shield_rounded),
                      label: 'Vault',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.phonelink_lock_outlined),
                      selectedIcon: Icon(Icons.phonelink_lock_rounded),
                      label: '2FA',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.sync_outlined),
                      selectedIcon: Icon(Icons.sync_rounded),
                      label: 'Sync & USB',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings_rounded),
                      label: 'Settings',
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildStatusPill(BuildContext context) {
    final sync = widget.controller.syncCoordinator.status;
    final usb = widget.controller.externalBackup.status;

    IconData icon;
    Color color;
    String label;

    if (sync.phase == SyncPhase.checkingLan ||
        sync.phase == SyncPhase.syncingDrive) {
      icon = Icons.sync_rounded;
      color = AppTheme.navyLight;
      label = sync.phase == SyncPhase.checkingLan ? 'Wi-Fi...' : 'Drive...';
    } else if (sync.phase == SyncPhase.offlinePending) {
      icon = Icons.cloud_off_rounded;
      color = AppTheme.amberWarn;
      label = 'Offline';
    } else if (usb.isConnected) {
      icon = Icons.usb_rounded;
      color = AppTheme.emeraldOk;
      label = 'USB Ready';
    } else if (sync.phase == SyncPhase.synced) {
      icon = Icons.check_circle_outline_rounded;
      color = AppTheme.emeraldOk;
      label = sync.lastChannel ?? 'Synced';
    } else {
      icon = Icons.shield_outlined;
      color = Theme.of(context).colorScheme.onSurfaceVariant;
      label = 'Local';
    }

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() => _navIndex = 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopSidebar(BuildContext context, VaultData vault) {
    final theme = Theme.of(context);
    final categories = vault.activeCategories;
    final allEntries = vault.activeEntries;

    Widget sideItem({
      required IconData icon,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      int? count,
      Color? iconColor,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          selected: selected,
          selectedTileColor: theme.colorScheme.primary.withValues(alpha: 0.12),
          leading: Icon(
            icon,
            size: 20,
            color: selected ? theme.colorScheme.primary : iconColor,
          ),
          title: Text(
            label,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          trailing: count != null
              ? Text(
                  '$count',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              : null,
          onTap: onTap,
        ),
      );
    }

    return SizedBox(
      width: 250,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
            child: Text(
              'CATEGORIES',
              style: theme.textTheme.labelSmall?.copyWith(
                letterSpacing: 1.1,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          sideItem(
            icon: Icons.star_rounded,
            label: 'Favorites',
            iconColor: Colors.amber,
            count: allEntries.where((e) => e.isFavorite).length,
            selected: _navIndex == 0 && _selectedCategoryId == 'favorites',
            onTap: () => setState(() {
              _navIndex = 0;
              _selectedCategoryId = 'favorites';
            }),
          ),
          sideItem(
            icon: Icons.all_inbox_rounded,
            label: 'All Credentials',
            count: allEntries.length,
            selected: _navIndex == 0 && _selectedCategoryId == 'all',
            onTap: () => setState(() {
              _navIndex = 0;
              _selectedCategoryId = 'all';
            }),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Divider(height: 1),
          ),
          for (final cat in categories)
            sideItem(
              icon: AppTheme.categoryIcon(cat.iconKey),
              iconColor: Color(cat.colorValue),
              label: cat.name,
              count: allEntries.where((e) => e.categoryId == cat.id).length,
              selected: _navIndex == 0 && _selectedCategoryId == cat.id,
              onTap: () => setState(() {
                _navIndex = 0;
                _selectedCategoryId = cat.id;
              }),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Divider(height: 1),
          ),
          sideItem(
            icon: Icons.phonelink_lock_rounded,
            label: '2FA Authenticator',
            count: allEntries
                .expand((e) => e.fields)
                .where((f) =>
                    f.type == CredentialFieldType.totp &&
                    f.value.trim().isNotEmpty)
                .length,
            selected: _navIndex == 1,
            onTap: () => setState(() => _navIndex = 1),
          ),
          sideItem(
            icon: Icons.sync_lock_rounded,
            label: 'Sync & External USB',
            selected: _navIndex == 2,
            onTap: () => setState(() => _navIndex = 2),
          ),
          sideItem(
            icon: Icons.settings_rounded,
            label: 'Settings',
            selected: _navIndex == 3,
            onTap: () => setState(() => _navIndex = 3),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveBody(VaultData vault, {required bool isWide}) {
    if (_navIndex == 1) {
      return AuthenticatorScreen(controller: widget.controller);
    }
    if (_navIndex == 2) {
      return SyncBackupScreen(controller: widget.controller);
    }
    if (_navIndex == 3) {
      return SettingsScreen(controller: widget.controller);
    }
    return _buildVaultList(vault, isWide: isWide);
  }

  Widget _buildVaultList(VaultData vault, {required bool isWide}) {
    final theme = Theme.of(context);
    final categories = vault.activeCategories;
    final catMap = {for (final c in categories) c.id: c};

    final filtered = vault.activeEntries.where((e) {
      if (_selectedCategoryId == 'favorites' && !e.isFavorite) return false;
      if (_selectedCategoryId != 'all' &&
          _selectedCategoryId != 'favorites' &&
          e.categoryId != _selectedCategoryId) {
        return false;
      }
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        final inTitle = e.title.toLowerCase().contains(q);
        final inSub = e.subtitle.toLowerCase().contains(q);
        final inNotes = e.notes.toLowerCase().contains(q);
        final inFields = e.fields.any((f) =>
            f.label.toLowerCase().contains(q) ||
            (!f.isSecret && f.value.toLowerCase().contains(q)));
        return inTitle || inSub || inNotes || inFields;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        final aHas = a.sortOrder > 0;
        final bHas = b.sortOrder > 0;
        if (aHas && bHas && a.sortOrder != b.sortOrder) {
          return a.sortOrder.compareTo(b.sortOrder);
        }
        if (aHas != bHas) return aHas ? -1 : 1;
        if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _query = v.trim()),
            decoration: InputDecoration(
              hintText: 'Search bank info, emails, credentials...',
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
        if (!isWide)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: const Icon(Icons.star_rounded,
                        size: 16, color: Colors.amber),
                    label: const Text('Favorites'),
                    selected: _selectedCategoryId == 'favorites',
                    onSelected: (_) =>
                        setState(() => _selectedCategoryId = 'favorites'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All'),
                    selected: _selectedCategoryId == 'all',
                    onSelected: (_) =>
                        setState(() => _selectedCategoryId = 'all'),
                  ),
                ),
                for (final cat in categories)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: Icon(
                        AppTheme.categoryIcon(cat.iconKey),
                        size: 16,
                        color: Color(cat.colorValue),
                      ),
                      label: Text(cat.name),
                      selected: _selectedCategoryId == cat.id,
                      onSelected: (_) =>
                          setState(() => _selectedCategoryId = cat.id),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_person_outlined,
                          size: 64,
                          color: theme.colorScheme.onSurfaceVariant
                              .withValues(alpha: 0.4),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _query.isNotEmpty
                              ? 'No matching credentials'
                              : (_selectedCategoryId == 'favorites'
                                  ? 'No favorite credentials yet'
                                  : 'Your encrypted vault is ready'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _query.isNotEmpty
                              ? 'Try a different keyword or category.'
                              : (_selectedCategoryId == 'favorites'
                                  ? 'Tap the ★ star on any credential to pin it here, or browse All.'
                                  : 'Tap "Add Credential" to store Bank Info, Email logins, or other secrets.'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_query.isEmpty &&
                            _selectedCategoryId == 'favorites' &&
                            vault.activeEntries.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: () =>
                                setState(() => _selectedCategoryId = 'all'),
                            icon: const Icon(Icons.all_inbox_rounded, size: 18),
                            label: Text(
                              'View All (${vault.activeEntries.length})',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : (_query.isEmpty
                  ? ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
                      itemCount: filtered.length,
                      onReorderItem: (oldIndex, newIndex) {
                        if (oldIndex == newIndex) return;
                        final ids = filtered.map((e) => e.id).toList();
                        final moved = ids.removeAt(oldIndex);
                        ids.insert(newIndex, moved);
                        widget.controller.reorderEntries(ids);
                      },
                      itemBuilder: (context, index) {
                        final entry = filtered[index];
                        final cat = catMap[entry.categoryId] ??
                            VaultCategory.builtInDefaults().last;
                        return Padding(
                          key: ValueKey(entry.id),
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _buildCredentialCard(
                            context: context,
                            entry: entry,
                            cat: cat,
                            dragIndex: index,
                          ),
                        );
                      },
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final entry = filtered[index];
                        final cat = catMap[entry.categoryId] ??
                            VaultCategory.builtInDefaults().last;
                        return _buildCredentialCard(
                          context: context,
                          entry: entry,
                          cat: cat,
                          dragIndex: null,
                        );
                      },
                    )),
        ),
      ],
    );
  }

  Widget _buildCredentialCard({
    required BuildContext context,
    required CredentialEntry entry,
    required VaultCategory cat,
    required int? dragIndex,
  }) {
    final previewField = entry.fields.firstWhere(
      (f) => !f.isSecret && f.value.isNotEmpty,
      orElse: () => entry.fields.isNotEmpty
          ? entry.fields.first
          : const CredentialField(id: '', label: '', value: ''),
    );
    final subtitleText = entry.subtitle.isNotEmpty
        ? entry.subtitle
        : (previewField.isSecret
            ? '${previewField.label}: ••••••••'
            : previewField.value);

    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 8,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dragIndex != null)
              ReorderableDragStartListener(
                index: dragIndex,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 20,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurfaceVariant
                        .withValues(alpha: 0.6),
                  ),
                ),
              ),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Color(cat.colorValue).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                AppTheme.categoryIcon(cat.iconKey),
                color: Color(cat.colorValue),
              ),
            ),
          ],
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                entry.title,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (entry.isFavorite)
              const Icon(
                Icons.star_rounded,
                size: 18,
                color: Colors.amber,
              ),
          ],
        ),
        subtitle: Text(
          subtitleText.isEmpty ? cat.name : subtitleText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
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
  }
}
