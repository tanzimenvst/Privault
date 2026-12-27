import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/crypto/totp_engine.dart';
import '../../core/crypto/vault_crypto.dart';
import '../../core/models/vault_models.dart';
import '../../core/state/vault_controller.dart';
import '../../core/theme/app_theme.dart';
import '../totp/totp_setup_dialog.dart';

const _uuid = Uuid();

class _EditableField {
  final String id;
  final TextEditingController labelCtrl;
  final TextEditingController valueCtrl;
  bool isSecret;
  CredentialFieldType type;

  _EditableField({
    required this.id,
    required String label,
    required String value,
    required this.isSecret,
    required this.type,
  })  : labelCtrl = TextEditingController(text: label),
        valueCtrl = TextEditingController(text: value);

  void dispose() {
    labelCtrl.dispose();
    valueCtrl.dispose();
  }
}

class CredentialEditorScreen extends StatefulWidget {
  final VaultController controller;
  final CredentialEntry? existingEntry;
  final String? initialCategoryId;

  const CredentialEditorScreen({
    super.key,
    required this.controller,
    this.existingEntry,
    this.initialCategoryId,
  });

  @override
  State<CredentialEditorScreen> createState() => _CredentialEditorScreenState();
}

class _CredentialEditorScreenState extends State<CredentialEditorScreen> {
  late String _categoryId;
  late TextEditingController _titleCtrl;
  late TextEditingController _subtitleCtrl;
  late TextEditingController _notesCtrl;
  late bool _isFavorite;
  final List<_EditableField> _fields = [];
  bool _saving = false;

  bool get _isEditing => widget.existingEntry != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingEntry;
    if (existing != null) {
      _categoryId = existing.categoryId;
      _titleCtrl = TextEditingController(text: existing.title);
      _subtitleCtrl = TextEditingController(text: existing.subtitle);
      _notesCtrl = TextEditingController(text: existing.notes);
      _isFavorite = existing.isFavorite;
      for (final f in existing.fields) {
        _fields.add(_EditableField(
          id: f.id,
          label: f.label,
          value: f.value,
          isSecret: f.isSecret,
          type: f.type,
        ));
      }
    } else {
      _categoryId = widget.initialCategoryId ?? VaultCategory.bankId;
      _titleCtrl = TextEditingController();
      _subtitleCtrl = TextEditingController();
      _notesCtrl = TextEditingController();
      _isFavorite = false;
      _loadTemplateFields(_categoryId);
    }
  }

  void _loadTemplateFields(String catId) {
    for (final f in _fields) {
      f.dispose();
    }
    _fields.clear();
    for (final tmpl in CredentialField.templateForCategory(catId)) {
      _fields.add(_EditableField(
        id: tmpl.id,
        label: tmpl.label,
        value: tmpl.value,
        isSecret: tmpl.isSecret,
        type: tmpl.type,
      ));
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    _notesCtrl.dispose();
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  void _addCustomField() {
    setState(() {
      _fields.add(_EditableField(
        id: _uuid.v4(),
        label: '',
        value: '',
        isSecret: false,
        type: CredentialFieldType.text,
      ));
    });
  }

  Future<void> _addTotpField() async {
    final result = await showTotpSetupDialog(
      context,
      controller: widget.controller,
      initialLabel: _titleCtrl.text.trim().isNotEmpty
          ? '${_titleCtrl.text.trim()} 2FA'
          : '2FA Authenticator',
    );
    if (result == null || !mounted) return;
    setState(() {
      if (_titleCtrl.text.trim().isEmpty && result.config.issuer.isNotEmpty) {
        _titleCtrl.text = result.config.issuer;
      }
      _fields.add(_EditableField(
        id: _uuid.v4(),
        label: result.label,
        value: result.config.toOtpAuthUri(),
        isSecret: true,
        type: CredentialFieldType.totp,
      ));
    });
  }

  Future<void> _editTotpField(_EditableField target) async {
    final result = await showTotpSetupDialog(
      context,
      controller: widget.controller,
      initialLabel: target.labelCtrl.text.trim().isEmpty
          ? '2FA Authenticator'
          : target.labelCtrl.text.trim(),
      initialRawValue: target.valueCtrl.text,
    );
    if (result == null || !mounted) return;
    setState(() {
      target.labelCtrl.text = result.label;
      target.valueCtrl.text = result.config.toOtpAuthUri();
      target.isSecret = true;
      target.type = CredentialFieldType.totp;
    });
  }

  void _removeField(int index) {
    setState(() {
      _fields[index].dispose();
      _fields.removeAt(index);
    });
  }

  Future<void> _openPasswordGenerator(_EditableField target) async {
    var length = 18;
    var upper = true;
    var lower = true;
    var digits = true;
    var symbols = true;
    var generated = VaultCrypto.generatePassword(length: length);

    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Strong Password Generator'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    generated,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Length: $length'),
                    Expanded(
                      child: Slider(
                        min: 8,
                        max: 32,
                        divisions: 24,
                        value: length.toDouble(),
                        onChanged: (v) {
                          setModalState(() {
                            length = v.round();
                            generated = VaultCrypto.generatePassword(
                              length: length,
                              uppercase: upper,
                              lowercase: lower,
                              digits: digits,
                              symbols: symbols,
                            );
                          });
                        },
                      ),
                    ),
                  ],
                ),
                CheckboxListTile(
                  dense: true,
                  title: const Text('Uppercase (A–Z)'),
                  value: upper,
                  onChanged: (v) => setModalState(() {
                    upper = v ?? true;
                    generated = VaultCrypto.generatePassword(
                      length: length,
                      uppercase: upper,
                      lowercase: lower,
                      digits: digits,
                      symbols: symbols,
                    );
                  }),
                ),
                CheckboxListTile(
                  dense: true,
                  title: const Text('Digits (0–9)'),
                  value: digits,
                  onChanged: (v) => setModalState(() {
                    digits = v ?? true;
                    generated = VaultCrypto.generatePassword(
                      length: length,
                      uppercase: upper,
                      lowercase: lower,
                      digits: digits,
                      symbols: symbols,
                    );
                  }),
                ),
                CheckboxListTile(
                  dense: true,
                  title: const Text('Symbols (!@#\$%...)'),
                  value: symbols,
                  onChanged: (v) => setModalState(() {
                    symbols = v ?? true;
                    generated = VaultCrypto.generatePassword(
                      length: length,
                      uppercase: upper,
                      lowercase: lower,
                      digits: digits,
                      symbols: symbols,
                    );
                  }),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () => setModalState(() {
                generated = VaultCrypto.generatePassword(
                  length: length,
                  uppercase: upper,
                  lowercase: lower,
                  digits: digits,
                  symbols: symbols,
                );
              }),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Regenerate'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, generated),
              child: const Text('Use Password'),
            ),
          ],
        ),
      ),
    );

    if (picked != null) {
      setState(() {
        target.valueCtrl.text = picked;
        target.isSecret = true;
      });
    }
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a title for this entry.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final fields = _fields
          .where((f) =>
              f.labelCtrl.text.trim().isNotEmpty ||
              f.valueCtrl.text.trim().isNotEmpty)
          .map((f) => CredentialField(
                id: f.id,
                label: f.labelCtrl.text.trim().isEmpty
                    ? 'Field'
                    : f.labelCtrl.text.trim(),
                value: f.valueCtrl.text.trim(),
                isSecret: f.isSecret,
                type: f.type,
              ))
          .toList();

      final entry = _isEditing
          ? widget.existingEntry!.copyWith(
              categoryId: _categoryId,
              title: title,
              subtitle: _subtitleCtrl.text.trim(),
              fields: fields,
              notes: _notesCtrl.text.trim(),
              isFavorite: _isFavorite,
            )
          : CredentialEntry.create(
              categoryId: _categoryId,
              title: title,
              subtitle: _subtitleCtrl.text.trim(),
              fields: fields,
              notes: _notesCtrl.text.trim(),
              isFavorite: _isFavorite,
            );

      await widget.controller.upsertEntry(entry);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.controller.vault?.activeCategories ??
        VaultCategory.builtInDefaults();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Credential' : 'Add Credential'),
        actions: [
          IconButton(
            tooltip: 'Favorite',
            icon: Icon(
              _isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
              color: _isFavorite ? Colors.amber : null,
            ),
            onPressed: () => setState(() => _isFavorite = !_isFavorite),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_rounded, size: 18),
              label: const Text('Save'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: categories.any((c) => c.id == _categoryId)
                            ? _categoryId
                            : categories.first.id,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          prefixIcon: Icon(Icons.category_rounded),
                        ),
                        items: categories.map((c) {
                          return DropdownMenuItem(
                            value: c.id,
                            child: Row(
                              children: [
                                Icon(
                                  AppTheme.categoryIcon(c.iconKey),
                                  size: 18,
                                  color: Color(c.colorValue),
                                ),
                                const SizedBox(width: 10),
                                Text(c.name),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val == null) return;
                          setState(() {
                            _categoryId = val;
                            // If creating new & no field values typed yet, swap template
                            final hasValues = _fields.any(
                                (f) => f.valueCtrl.text.trim().isNotEmpty);
                            if (!_isEditing && !hasValues) {
                              _loadTemplateFields(val);
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _titleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Title *',
                          hintText: 'e.g., Chase Bank, Personal Gmail, Wi-Fi Router',
                          prefixIcon: Icon(Icons.title_rounded),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _subtitleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Subtitle / Tag (optional)',
                          hintText: 'e.g., Savings Account, Work Email',
                          prefixIcon: Icon(Icons.label_outline_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Credential Fields',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _addTotpField,
                        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                        label: const Text('Add 2FA'),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _addCustomField,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Field'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: _fields.length,
                onReorderItem: (oldIndex, newIndex) {
                  setState(() {
                    final moved = _fields.removeAt(oldIndex);
                    _fields.insert(newIndex, moved);
                  });
                },
                itemBuilder: (context, i) {
                  final field = _fields[i];
                  return Padding(
                    key: ValueKey(field.id),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                ReorderableDragStartListener(
                                  index: i,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Icon(
                                      Icons.drag_indicator_rounded,
                                      size: 22,
                                      color: theme.colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.7),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: field.labelCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Field Label',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Tooltip(
                                  message: 'Mask as Secret',
                                  child: FilterChip(
                                    label: const Text('Secret'),
                                    selected: field.isSecret,
                                    onSelected: (v) =>
                                        setState(() => field.isSecret = v),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove field',
                                  icon:
                                      const Icon(Icons.close_rounded, size: 20),
                                  onPressed: () => _removeField(i),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (field.type == CredentialFieldType.totp) ...[
                              Builder(
                                builder: (context) {
                                  final cfg =
                                      TotpConfig.tryParse(field.valueCtrl.text);
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme
                                          .colorScheme.surfaceContainerHighest
                                          .withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.phonelink_lock_rounded,
                                          size: 20,
                                          color: AppTheme.emeraldOk,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            cfg != null
                                                ? 'TOTP Ready · ${cfg.algorithm.label} · ${cfg.digits} digits · ${cfg.period}s'
                                                : 'Invalid 2FA key — tap Configure',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () => _editTotpField(field),
                                          icon: const Icon(
                                            Icons.qr_code_scanner_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('Configure'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ] else
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: field.valueCtrl,
                                      maxLines: field.type ==
                                              CredentialFieldType.multiline
                                          ? 3
                                          : 1,
                                      decoration: const InputDecoration(
                                        labelText: 'Value',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  if (field.isSecret ||
                                      field.type ==
                                          CredentialFieldType.password)
                                    IconButton(
                                      tooltip: 'Generate strong password',
                                      icon: const Icon(
                                        Icons.auto_awesome_rounded,
                                      ),
                                      onPressed: () =>
                                          _openPasswordGenerator(field),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 6),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: _notesCtrl,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Secure Notes (optional)',
                      alignLabelWithHint: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
