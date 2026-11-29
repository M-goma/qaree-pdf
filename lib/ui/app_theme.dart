import 'package:material_ui/material_ui.dart';

/// ثيم من ثيمات التطبيق
class AppThemeOption {
  const AppThemeOption(this.name, this.seed, this.accent);
  final String name;
  final Color seed;
  final Color accent; // لون التدرّج الثاني (للبطاقات المميزة)
}

const appThemes = [
  AppThemeOption('أحمر كلاسيكي', Color(0xFFC62828), Color(0xFFFF7043)),
  AppThemeOption('أزرق المحيط', Color(0xFF1565C0), Color(0xFF26C6DA)),
  AppThemeOption('أخضر طبيعي', Color(0xFF2E7D32), Color(0xFF9CCC65)),
  AppThemeOption('بنفسجي ملكي', Color(0xFF6A1B9A), Color(0xFFEC407A)),
  AppThemeOption('ذهبي فاخر', Color(0xFFB8860B), Color(0xFFFFCA28)),
  AppThemeOption('رمادي أنيق', Color(0xFF455A64), Color(0xFF90A4AE)),
];

/// خط التطبيق: عربي واضح ومتناسق في كل الشاشات
const appFont = 'NotoSansArabic';

ThemeData buildTheme(AppThemeOption t, Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: t.seed, brightness: b);
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: appFont,
  );
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        fontFamily: appFont,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      margin: const EdgeInsets.symmetric(vertical: 5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: appFont,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    // انتقال سلس بين الشاشات: تكبير وتلاشٍ
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: ZoomPageTransitionsBuilder()},
    ),
  );
}
