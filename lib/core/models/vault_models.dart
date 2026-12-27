import 'package:uuid/uuid.dart';

const _uuid = Uuid();

enum CredentialFieldType {
  text,
  password,
  email,
  number,
  multiline,
  totp,
}

class VaultCategory {
  final String id;
  final String name;
  final String iconKey;
  final int colorValue;
  final bool isBuiltIn;
  final int sortOrder;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  const VaultCategory({
    required this.id,
    required this.name,
    required this.iconKey,
    required this.colorValue,
    this.isBuiltIn = false,
    this.sortOrder = 0,
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isDeleted => deletedAt != null;

  VaultCategory copyWith({
    String? name,
    String? iconKey,
    int? colorValue,
    int? sortOrder,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return VaultCategory(
      id: id,
      name: name ?? this.name,
      iconKey: iconKey ?? this.iconKey,
      colorValue: colorValue ?? this.colorValue,
      isBuiltIn: isBuiltIn,
      sortOrder: sortOrder ?? this.sortOrder,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'iconKey': iconKey,
        'colorValue': colorValue,
        'isBuiltIn': isBuiltIn,
        'sortOrder': sortOrder,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'deletedAt': deletedAt?.toUtc().toIso8601String(),
      };

  factory VaultCategory.fromJson(Map<String, dynamic> json) => VaultCategory(
        id: json['id'] as String,
        name: json['name'] as String,
        iconKey: (json['iconKey'] as String?) ?? 'folder',
        colorValue: (json['colorValue'] as int?) ?? 0xFF0B2C5D,
        isBuiltIn: (json['isBuiltIn'] as bool?) ?? false,
        sortOrder: (json['sortOrder'] as int?) ?? 0,
        updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
        deletedAt: json['deletedAt'] != null
            ? DateTime.parse(json['deletedAt'] as String).toUtc()
            : null,
      );

  static const String bankId = 'cat_bank';
  static const String emailId = 'cat_email';
  static const String othersId = 'cat_others';

  static List<VaultCategory> builtInDefaults() {
    final epoch = DateTime.utc(2026, 1, 1);
    return [
      VaultCategory(
        id: bankId,
        name: 'Bank Info',
        iconKey: 'account_balance',
        colorValue: 0xFF0B2C5D,
        isBuiltIn: true,
        sortOrder: 0,
        updatedAt: epoch,
      ),
      VaultCategory(
        id: emailId,
        name: 'Email Credentials',
        iconKey: 'email',
        colorValue: 0xFF0F766E,
        isBuiltIn: true,
        sortOrder: 1,
        updatedAt: epoch,
      ),
      VaultCategory(
        id: othersId,
        name: 'Others',
        iconKey: 'lock',
        colorValue: 0xFF475569,
        isBuiltIn: true,
        sortOrder: 2,
        updatedAt: epoch,
      ),
    ];
  }
}

class CredentialField {
  final String id;
  final String label;
  final String value;
  final bool isSecret;
  final CredentialFieldType type;

  const CredentialField({
    required this.id,
    required this.label,
    required this.value,
    this.isSecret = false,
    this.type = CredentialFieldType.text,
  });

  factory CredentialField.create({
    required String label,
    String value = '',
    bool isSecret = false,
    CredentialFieldType type = CredentialFieldType.text,
  }) {
    return CredentialField(
      id: _uuid.v4(),
      label: label,
      value: value,
      isSecret: isSecret,
      type: type,
    );
  }

  CredentialField copyWith({
    String? label,
    String? value,
    bool? isSecret,
    CredentialFieldType? type,
  }) {
    return CredentialField(
      id: id,
      label: label ?? this.label,
      value: value ?? this.value,
      isSecret: isSecret ?? this.isSecret,
      type: type ?? this.type,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'value': value,
        'isSecret': isSecret,
        'type': type.name,
      };

  factory CredentialField.fromJson(Map<String, dynamic> json) {
    final typeName = (json['type'] as String?) ?? 'text';
    final parsedType = CredentialFieldType.values.firstWhere(
      (t) => t.name == typeName,
      orElse: () => CredentialFieldType.text,
    );
    return CredentialField(
      id: (json['id'] as String?) ?? _uuid.v4(),
      label: (json['label'] as String?) ?? '',
      value: (json['value'] as String?) ?? '',
      isSecret: (json['isSecret'] as bool?) ?? false,
      type: parsedType,
    );
  }

  static List<CredentialField> templateForCategory(String categoryId) {
    switch (categoryId) {
      case VaultCategory.bankId:
        return [
          CredentialField.create(label: 'Bank Name'),
          CredentialField.create(
            label: 'Account Number',
            isSecret: true,
            type: CredentialFieldType.number,
          ),
          CredentialField.create(
            label: 'Card Number',
            isSecret: true,
            type: CredentialFieldType.number,
          ),
          CredentialField.create(label: 'Expiry (MM/YY)'),
          CredentialField.create(
            label: 'CVV / Card PIN',
            isSecret: true,
            type: CredentialFieldType.password,
          ),
          CredentialField.create(label: 'Net Banking Username'),
          CredentialField.create(
            label: 'Net Banking Password',
            isSecret: true,
            type: CredentialFieldType.password,
          ),
        ];
      case VaultCategory.emailId:
        return [
          CredentialField.create(label: 'Email Provider'),
          CredentialField.create(
            label: 'Email Address',
            type: CredentialFieldType.email,
          ),
          CredentialField.create(
            label: 'Password',
            isSecret: true,
            type: CredentialFieldType.password,
          ),
          CredentialField.create(
            label: 'Recovery Email / Phone',
            type: CredentialFieldType.text,
          ),
          CredentialField.create(
            label: '2FA Backup Codes',
            isSecret: true,
            type: CredentialFieldType.multiline,
          ),
        ];
      default:
        return [
          CredentialField.create(label: 'Username / ID'),
          CredentialField.create(
            label: 'Password / Secret',
            isSecret: true,
            type: CredentialFieldType.password,
          ),
          CredentialField.create(label: 'Website / App'),
        ];
    }
  }
}

class CredentialSnapshot {
  final DateTime savedAt;
  final String categoryId;
  final String title;
  final String subtitle;
  final List<CredentialField> fields;
  final String notes;

  const CredentialSnapshot({
    required this.savedAt,
    required this.categoryId,
    required this.title,
    this.subtitle = '',
    required this.fields,
    this.notes = '',
  });

  factory CredentialSnapshot.fromEntry(CredentialEntry entry) =>
      CredentialSnapshot(
        savedAt: entry.updatedAt.toUtc(),
        categoryId: entry.categoryId,
        title: entry.title,
        subtitle: entry.subtitle,
        fields: List<CredentialField>.from(entry.fields),
        notes: entry.notes,
      );

  Map<String, dynamic> toJson() => {
        'savedAt': savedAt.toUtc().toIso8601String(),
        'categoryId': categoryId,
        'title': title,
        'subtitle': subtitle,
        'fields': fields.map((f) => f.toJson()).toList(),
        'notes': notes,
      };

  factory CredentialSnapshot.fromJson(Map<String, dynamic> json) =>
      CredentialSnapshot(
        savedAt: DateTime.parse(json['savedAt'] as String).toUtc(),
        categoryId: (json['categoryId'] as String?) ?? VaultCategory.othersId,
        title: (json['title'] as String?) ?? '',
        subtitle: (json['subtitle'] as String?) ?? '',
        fields: ((json['fields'] as List?) ?? const [])
            .map((e) => CredentialField.fromJson(e as Map<String, dynamic>))
            .toList(),
        notes: (json['notes'] as String?) ?? '',
      );
}

class CredentialEntry {
  static const int maxHistorySnapshots = 10;

  final String id;
  final String categoryId;
  final String title;
  final String subtitle;
  final List<CredentialField> fields;
  final String notes;
  final bool isFavorite;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int revision;
  final List<CredentialSnapshot> history;

  const CredentialEntry({
    required this.id,
    required this.categoryId,
    required this.title,
    this.subtitle = '',
    required this.fields,
    this.notes = '',
    this.isFavorite = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.revision = 1,
    this.history = const [],
  });

  bool get isDeleted => deletedAt != null;

  factory CredentialEntry.create({
    required String categoryId,
    required String title,
    String subtitle = '',
    required List<CredentialField> fields,
    String notes = '',
    bool isFavorite = false,
  }) {
    final now = DateTime.now().toUtc();
    return CredentialEntry(
      id: _uuid.v4(),
      categoryId: categoryId,
      title: title,
      subtitle: subtitle,
      fields: fields,
      notes: notes,
      isFavorite: isFavorite,
      createdAt: now,
      updatedAt: now,
      revision: 1,
    );
  }

  CredentialEntry copyWith({
    String? id,
    String? categoryId,
    String? title,
    String? subtitle,
    List<CredentialField>? fields,
    String? notes,
    bool? isFavorite,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    int? revision,
    List<CredentialSnapshot>? history,
  }) {
    return CredentialEntry(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      fields: fields ?? this.fields,
      notes: notes ?? this.notes,
      isFavorite: isFavorite ?? this.isFavorite,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      revision: revision ?? this.revision,
      history: history ?? this.history,
    );
  }

  /// Checks whether the user-facing content matches another entry.
  bool hasSameContentAs(CredentialEntry other) {
    if (categoryId != other.categoryId ||
        title != other.title ||
        subtitle != other.subtitle ||
        notes != other.notes ||
        isFavorite != other.isFavorite ||
        isDeleted != other.isDeleted ||
        fields.length != other.fields.length) {
      return false;
    }
    for (var i = 0; i < fields.length; i++) {
      final a = fields[i];
      final b = other.fields[i];
      if (a.label != b.label ||
          a.value != b.value ||
          a.isSecret != b.isSecret ||
          a.type != b.type) {
        return false;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'categoryId': categoryId,
        'title': title,
        'subtitle': subtitle,
        'fields': fields.map((f) => f.toJson()).toList(),
        'notes': notes,
        'isFavorite': isFavorite,
        'sortOrder': sortOrder,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'deletedAt': deletedAt?.toUtc().toIso8601String(),
        'revision': revision,
        'history': history.map((h) => h.toJson()).toList(),
      };

  factory CredentialEntry.fromJson(Map<String, dynamic> json) =>
      CredentialEntry(
        id: json['id'] as String,
        categoryId: json['categoryId'] as String,
        title: json['title'] as String,
        subtitle: (json['subtitle'] as String?) ?? '',
        fields: ((json['fields'] as List?) ?? const [])
            .map((e) => CredentialField.fromJson(e as Map<String, dynamic>))
            .toList(),
        notes: (json['notes'] as String?) ?? '',
        isFavorite: (json['isFavorite'] as bool?) ?? false,
        sortOrder: (json['sortOrder'] as int?) ?? 0,
        createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
        updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
        deletedAt: json['deletedAt'] != null
            ? DateTime.parse(json['deletedAt'] as String).toUtc()
            : null,
        revision: (json['revision'] as int?) ?? 1,
        history: ((json['history'] as List?) ?? const [])
            .map((e) => CredentialSnapshot.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class VaultData {
  final String vaultId;
  final int schemaVersion;
  final List<VaultCategory> categories;
  final List<CredentialEntry> entries;
  final DateTime updatedAt;

  const VaultData({
    required this.vaultId,
    this.schemaVersion = 1,
    required this.categories,
    required this.entries,
    required this.updatedAt,
  });

  factory VaultData.empty({String? vaultId}) {
    return VaultData(
      vaultId: vaultId ?? _uuid.v4(),
      schemaVersion: 1,
      categories: VaultCategory.builtInDefaults(),
      entries: const [],
      updatedAt: DateTime.now().toUtc(),
    );
  }

  List<VaultCategory> get activeCategories =>
      categories.where((c) => !c.isDeleted).toList()
        ..sort((a, b) {
          final cmp = a.sortOrder.compareTo(b.sortOrder);
          if (cmp != 0) return cmp;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });

  List<CredentialEntry> get activeEntries =>
      entries.where((e) => !e.isDeleted).toList();

  List<CredentialEntry> get deletedEntries =>
      entries.where((e) => e.isDeleted).toList()
        ..sort((a, b) => (b.deletedAt ?? b.updatedAt)
            .compareTo(a.deletedAt ?? a.updatedAt));

  VaultData copyWith({
    String? vaultId,
    int? schemaVersion,
    List<VaultCategory>? categories,
    List<CredentialEntry>? entries,
    DateTime? updatedAt,
  }) {
    return VaultData(
      vaultId: vaultId ?? this.vaultId,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      categories: categories ?? this.categories,
      entries: entries ?? this.entries,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'vaultId': vaultId,
        'schemaVersion': schemaVersion,
        'categories': categories.map((c) => c.toJson()).toList(),
        'entries': entries.map((e) => e.toJson()).toList(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory VaultData.fromJson(Map<String, dynamic> json) => VaultData(
        vaultId: (json['vaultId'] as String?) ?? _uuid.v4(),
        schemaVersion: (json['schemaVersion'] as int?) ?? 1,
        categories: ((json['categories'] as List?) ?? const [])
            .map((e) => VaultCategory.fromJson(e as Map<String, dynamic>))
            .toList(),
        entries: ((json['entries'] as List?) ?? const [])
            .map((e) => CredentialEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
        updatedAt: json['updatedAt'] != null
            ? DateTime.parse(json['updatedAt'] as String).toUtc()
            : DateTime.now().toUtc(),
      );
}
