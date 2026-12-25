import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const Color navyPrimary = Color(0xFF0B2C5D);
  static const Color navyLight = Color(0xFF1D4E89);
  static const Color tealAccent = Color(0xFF0F766E);
  static const Color emeraldOk = Color(0xFF10B981);
  static const Color amberWarn = Color(0xFFD97706);
  static const Color crimsonDanger = Color(0xFFDC2626);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: navyPrimary,
      brightness: Brightness.light,
      primary: navyPrimary,
      secondary: tealAccent,
      surface: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF3F6FB),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Color(0xFF0F172A),
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: navyPrimary, width: 1.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: navyPrimary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3B82F6),
      brightness: Brightness.dark,
      primary: const Color(0xFF60A5FA),
      secondary: const Color(0xFF2DD4BF),
      surface: const Color(0xFF111B2E),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF09101D),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0E1729),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF111B2E),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF1E2D4A)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF0D1526),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF243454)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF243454)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF60A5FA), width: 1.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF2563EB),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  static IconData categoryIcon(String key) {
    switch (key) {
      case 'account_balance':
        return Icons.account_balance_rounded;
      case 'email':
        return Icons.mail_rounded;
      case 'credit_card':
        return Icons.credit_card_rounded;
      case 'vpn_key':
        return Icons.vpn_key_rounded;
      case 'wifi':
        return Icons.wifi_lock_rounded;
      case 'work':
        return Icons.work_rounded;
      case 'business':
        return Icons.business_rounded;
      case 'apartment':
        return Icons.apartment_rounded;
      case 'badge':
        return Icons.badge_rounded;
      case 'groups':
        return Icons.groups_rounded;
      case 'forum':
        return Icons.forum_rounded;
      case 'share':
        return Icons.share_rounded;
      case 'code':
        return Icons.code_rounded;
      case 'terminal':
        return Icons.terminal_rounded;
      case 'school':
        return Icons.school_rounded;
      case 'rocket':
        return Icons.rocket_launch_rounded;
      case 'devices':
        return Icons.devices_rounded;
      case 'laptop':
        return Icons.laptop_mac_rounded;
      case 'smartphone':
        return Icons.smartphone_rounded;
      case 'router':
        return Icons.router_rounded;
      case 'cloud':
        return Icons.cloud_rounded;
      case 'shopping':
        return Icons.shopping_bag_rounded;
      case 'public':
        return Icons.public_rounded;
      case 'shield':
        return Icons.shield_rounded;
      case 'folder':
        return Icons.folder_rounded;
      case 'star':
        return Icons.star_rounded;
      default:
        return Icons.lock_rounded;
    }
  }

  static String categoryIconLabel(String key) {
    switch (key) {
      case 'account_balance':
        return 'Bank';
      case 'email':
        return 'Email';
      case 'credit_card':
        return 'Card';
      case 'vpn_key':
        return 'Key';
      case 'wifi':
        return 'Wi-Fi';
      case 'work':
        return 'Work';
      case 'business':
        return 'Office';
      case 'apartment':
        return 'Company / Office';
      case 'badge':
        return 'ID / Badge';
      case 'groups':
        return 'Social Media';
      case 'forum':
        return 'Chat / Social';
      case 'share':
        return 'Social Network';
      case 'code':
        return 'Tech / Code';
      case 'terminal':
        return 'Dev / Terminal';
      case 'school':
        return 'Learning / Career';
      case 'rocket':
        return 'Career / Projects';
      case 'devices':
        return 'My Devices';
      case 'laptop':
        return 'Laptop / PC';
      case 'smartphone':
        return 'Mobile Phone';
      case 'router':
        return 'Router / Network';
      case 'cloud':
        return 'Cloud';
      case 'shopping':
        return 'Shopping';
      case 'public':
        return 'Web / Accounts';
      case 'shield':
        return 'Security';
      case 'folder':
        return 'Folder';
      case 'star':
        return 'Star';
      default:
        return 'Lock';
    }
  }

  static const List<String> availableIconKeys = [
    // Social Media
    'groups',
    'forum',
    'share',
    'public',
    // Career & Tech
    'code',
    'terminal',
    'school',
    'rocket',
    // My Devices
    'devices',
    'laptop',
    'smartphone',
    'router',
    'wifi',
    // Work & Office
    'work',
    'business',
    'apartment',
    'badge',
    // Finance, Security & General
    'account_balance',
    'credit_card',
    'email',
    'vpn_key',
    'cloud',
    'shopping',
    'shield',
    'lock',
    'folder',
    'star',
  ];

  static const List<int> availableColorValues = [
    0xFF0B2C5D, // Deep Navy
    0xFF2563EB, // Royal Blue
    0xFF0284C7, // Sky Blue
    0xFF0891B2, // Cyan
    0xFF0F766E, // Teal
    0xFF059669, // Emerald
    0xFF15803D, // Forest Green
    0xFF65A30D, // Lime
    0xFFD97706, // Amber
    0xFFEA580C, // Orange
    0xFFDC2626, // Red
    0xFFE11D48, // Rose
    0xFFDB2777, // Pink
    0xFF7C3AED, // Purple
    0xFF4F46E5, // Indigo
    0xFF475569, // Slate
  ];
}
