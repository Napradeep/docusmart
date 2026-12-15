import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Spacing scale. Use these instead of literal numbers in layouts.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

abstract final class AppRadius {
  static const double sm = 10;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 28;
}

/// Durations and curves for every animation in the app, so motion feels
/// the same everywhere.
abstract final class AppMotion {
  static const Duration short = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 300);
  static const Duration long = Duration(milliseconds: 450);

  /// Delay between items that animate in one after another.
  static const Duration stagger = Duration(milliseconds: 50);

  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
}

/// Brand colours that are not part of [ColorScheme]: the Home hero
/// gradient and the accent colours of quick actions and tools.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.hero,
    required this.onHero,
    required this.blue,
    required this.teal,
    required this.violet,
    required this.red,
    required this.amber,
    required this.green,
  });

  static const AppPalette light = AppPalette(
    hero: [Color(0xFF2443C0), Color(0xFF3459DC), Color(0xFF5468EE)],
    onHero: Colors.white,
    blue: Color(0xFF3056D3),
    teal: Color(0xFF00897B),
    violet: Color(0xFF7E57C2),
    red: Color(0xFFD84343),
    amber: Color(0xFFD98A00),
    green: Color(0xFF2E9E5B),
  );

  static const AppPalette dark = AppPalette(
    hero: [Color(0xFF1B2C78), Color(0xFF233A97), Color(0xFF2E45B0)],
    onHero: Colors.white,
    blue: Color(0xFF8EA7FF),
    teal: Color(0xFF4DD0C1),
    violet: Color(0xFFBCA2EB),
    red: Color(0xFFFF8A80),
    amber: Color(0xFFFFC857),
    green: Color(0xFF7BD8A0),
  );

  final List<Color> hero;
  final Color onHero;
  final Color blue;
  final Color teal;
  final Color violet;
  final Color red;
  final Color amber;
  final Color green;

  /// Background for an icon drawn in [accent].
  Color tint(Color accent, Brightness brightness) =>
      accent.withValues(alpha: brightness == Brightness.dark ? 0.18 : 0.12);

  @override
  AppPalette copyWith({
    List<Color>? hero,
    Color? onHero,
    Color? blue,
    Color? teal,
    Color? violet,
    Color? red,
    Color? amber,
    Color? green,
  }) {
    return AppPalette(
      hero: hero ?? this.hero,
      onHero: onHero ?? this.onHero,
      blue: blue ?? this.blue,
      teal: teal ?? this.teal,
      violet: violet ?? this.violet,
      red: red ?? this.red,
      amber: amber ?? this.amber,
      green: green ?? this.green,
    );
  }

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return AppPalette(
      hero: [
        for (var i = 0; i < hero.length && i < other.hero.length; i++)
          mix(hero[i], other.hero[i]),
      ],
      onHero: mix(onHero, other.onHero),
      blue: mix(blue, other.blue),
      teal: mix(teal, other.teal),
      violet: mix(violet, other.violet),
      red: mix(red, other.red),
      amber: mix(amber, other.amber),
      green: mix(green, other.green),
    );
  }
}

/// The single source of the app's look. Material 3, light and dark.
abstract final class AppTheme {
  static const Color seedColor = Color(0xFF3056D3);

  static ThemeData get light => _build(Brightness.light);

  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    // Fidelity keeps the primary colour close to the brand blue instead of
    // the muted tone the default variant produces.
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
    );
    // ThemeData leaves font sizes out of textTheme and adds them later, so
    // styles copied from it into component themes (app bar, dialogs, list
    // tiles) would fall back to 14 px. Merge the Material 3 sizes in first.
    final text = _textTheme(
      Typography.englishLike2021.merge(base.textTheme),
      scheme,
    );
    final radius = BorderRadius.circular(AppRadius.md);
    const stadium = StadiumBorder();
    const buttonSize = Size(64, 52);
    const buttonPadding = EdgeInsets.symmetric(horizontal: AppSpacing.xl);

    return base.copyWith(
      textTheme: text,
      extensions: [isDark ? AppPalette.dark : AppPalette.light],
      scaffoldBackgroundColor: scheme.surface,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        height: 72,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => text.labelMedium?.copyWith(
            color: states.contains(WidgetState.selected)
                ? scheme.onSurface
                : scheme.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: stadium,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: stadium,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: stadium, textStyle: text.labelLarge),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(0, 48),
          selectedBackgroundColor: scheme.primaryContainer,
          selectedForegroundColor: scheme.onPrimaryContainer,
          textStyle: text.labelLarge,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        titleTextStyle: text.bodyLarge?.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w500,
        ),
        subtitleTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        iconColor: scheme.onSurfaceVariant,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.6),
        space: 1,
        thickness: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.primaryContainer,
        circularTrackColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    );
  }

  static TextTheme _textTheme(TextTheme base, ColorScheme scheme) {
    TextStyle? weight(TextStyle? style, FontWeight w, [double? spacing]) =>
        style?.copyWith(fontWeight: w, letterSpacing: spacing);
    return base.copyWith(
      headlineLarge: weight(base.headlineLarge, FontWeight.w700, -0.5),
      headlineMedium: weight(base.headlineMedium, FontWeight.w700, -0.5),
      headlineSmall: weight(base.headlineSmall, FontWeight.w700, -0.25),
      titleLarge: weight(base.titleLarge, FontWeight.w700, -0.2),
      titleMedium: weight(base.titleMedium, FontWeight.w600),
      titleSmall: weight(base.titleSmall, FontWeight.w600),
      labelLarge: weight(base.labelLarge, FontWeight.w600),
    );
  }
}
