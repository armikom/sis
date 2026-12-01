import 'package:material_ui/material_ui.dart';

/// Semantic colours beyond the Material scheme. Read with `context.sis`.
@immutable
class SisColors extends ThemeExtension<SisColors> {
  const SisColors({
    required this.paper,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.line,
    required this.primary,
    required this.primarySoft,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.purple,
    required this.purpleSoft,
  });

  final Color paper, surface, ink, muted, line;
  final Color primary, primarySoft, success, successSoft, warning, warningSoft, danger, dangerSoft, purple, purpleSoft;

  static const light = SisColors(
    paper: Color(0xFFF4F5F1),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF101A2B),
    muted: Color(0xFF5B6577),
    line: Color(0xFFDDE0DA),
    primary: Color(0xFF2146C7),
    primarySoft: Color(0xFFE4EAFB),
    success: Color(0xFF1F7A4D),
    successSoft: Color(0xFFE1F3E9),
    warning: Color(0xFF9A6410),
    warningSoft: Color(0xFFFBF1DC),
    danger: Color(0xFFB42318),
    dangerSoft: Color(0xFFFCE8E6),
    purple: Color(0xFF6D4FA0),
    purpleSoft: Color(0xFFEFE9F8),
  );

  static const dark = SisColors(
    paper: Color(0xFF0D1320),
    surface: Color(0xFF161F31),
    ink: Color(0xFFE8ECF4),
    muted: Color(0xFF98A2B8),
    line: Color(0xFF2A354D),
    primary: Color(0xFF9DB2FF),
    primarySoft: Color(0xFF1E2B52),
    success: Color(0xFF6FD3A1),
    successSoft: Color(0xFF14382A),
    warning: Color(0xFFF0C169),
    warningSoft: Color(0xFF3D2F12),
    danger: Color(0xFFFF9A8F),
    dangerSoft: Color(0xFF4A1C18),
    purple: Color(0xFFC3A9F0),
    purpleSoft: Color(0xFF2E2445),
  );

  @override
  SisColors copyWith() => this;

  @override
  SisColors lerp(ThemeExtension<SisColors>? other, double t) => t < 0.5 || other is! SisColors ? this : other;
}

extension SisTheme on BuildContext {
  SisColors get sis => Theme.of(this).extension<SisColors>()!;
  TextTheme get text => Theme.of(this).textTheme;

  /// Phone-sized layout (bottom navigation, stacked forms).
  bool get isCompact => MediaQuery.sizeOf(this).width < 720;
}

/// Monospace style for codes, student numbers and scores.
TextStyle mono(BuildContext context, {double? size, FontWeight weight = FontWeight.w500, Color? color}) =>
    TextStyle(fontFamily: 'PlexMono', fontSize: size, fontWeight: weight, color: color ?? context.sis.ink, fontFeatures: const [FontFeature.tabularFigures()]);

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? SisColors.dark : SisColors.light;
  final onPrimary = brightness == Brightness.dark ? const Color(0xFF0D1320) : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF2146C7), brightness: brightness).copyWith(
    primary: c.primary,
    onPrimary: onPrimary,
    primaryContainer: c.primarySoft,
    onPrimaryContainer: c.ink,
    secondary: c.ink,
    secondaryContainer: c.primarySoft,
    onSecondaryContainer: c.ink,
    surface: c.surface,
    onSurface: c.ink,
    onSurfaceVariant: c.muted,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.paper,
    surfaceContainer: c.paper,
    surfaceContainerHigh: c.surface,
    surfaceContainerHighest: c.primarySoft,
    outline: c.line,
    outlineVariant: c.line,
    error: c.danger,
    errorContainer: c.dangerSoft,
    onErrorContainer: c.danger,
  );

  TextStyle t(double size, FontWeight w, {double height = 1.35, double spacing = 0, Color? color}) =>
      TextStyle(fontFamily: 'Plex', fontSize: size, fontWeight: w, height: height, letterSpacing: spacing, color: color ?? c.ink);

  final textTheme = TextTheme(
    displaySmall: t(34, FontWeight.w700, height: 1.1, spacing: -0.6),
    headlineMedium: t(26, FontWeight.w700, height: 1.15, spacing: -0.4),
    headlineSmall: t(22, FontWeight.w700, height: 1.2, spacing: -0.3),
    titleLarge: t(19, FontWeight.w600, height: 1.25, spacing: -0.2),
    titleMedium: t(16, FontWeight.w600, height: 1.3),
    titleSmall: t(14, FontWeight.w600, height: 1.3),
    bodyLarge: t(16, FontWeight.w400, height: 1.45),
    bodyMedium: t(14.5, FontWeight.w400, height: 1.45),
    bodySmall: t(12.5, FontWeight.w400, height: 1.4, color: c.muted),
    labelLarge: t(14.5, FontWeight.w600, height: 1.2),
    labelMedium: t(12.5, FontWeight.w600, height: 1.2),
    labelSmall: t(11, FontWeight.w600, height: 1.2, spacing: 0.6, color: c.muted),
  );

  final radius = BorderRadius.circular(10);
  final fieldBorder = OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: c.line));

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'Plex',
    textTheme: textTheme,
    scaffoldBackgroundColor: c.paper,
    extensions: [c],
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: c.paper,
      foregroundColor: c.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
      clipBehavior: Clip.antiAlias,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 46),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: textTheme.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 46),
        foregroundColor: c.ink,
        side: BorderSide(color: c.line),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: textTheme.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 42), shape: RoundedRectangleBorder(borderRadius: radius), textStyle: textTheme.labelLarge),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(borderSide: BorderSide(color: c.primary, width: 1.6)),
      errorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: c.danger)),
      focusedErrorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: c.danger, width: 1.6)),
      labelStyle: textTheme.bodyMedium!.copyWith(color: c.muted),
      hintStyle: textTheme.bodyMedium!.copyWith(color: c.muted),
      helperStyle: textTheme.bodySmall,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface,
      selectedColor: c.primarySoft,
      side: BorderSide(color: c.line),
      labelStyle: textTheme.labelMedium,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      showCheckmark: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: c.primarySoft,
      height: 66,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => textTheme.labelMedium!.copyWith(color: s.contains(WidgetState.selected) ? c.ink : c.muted)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.surface,
      indicatorColor: c.primarySoft,
      selectedLabelTextStyle: textTheme.labelMedium,
      unselectedLabelTextStyle: textTheme.labelMedium!.copyWith(color: c.muted),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: textTheme.titleLarge,
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: c.surface, surfaceTintColor: Colors.transparent, showDragHandle: true),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.ink,
      contentTextStyle: textTheme.bodyMedium!.copyWith(color: c.paper),
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    listTileTheme: ListTileThemeData(iconColor: c.muted, titleTextStyle: textTheme.titleSmall, subtitleTextStyle: textTheme.bodySmall),
    tabBarTheme: TabBarThemeData(
      labelColor: c.ink,
      unselectedLabelColor: c.muted,
      indicatorColor: c.primary,
      dividerColor: c.line,
      labelStyle: textTheme.labelLarge,
      unselectedLabelStyle: textTheme.labelLarge,
      tabAlignment: TabAlignment.start,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.primary, linearTrackColor: c.line),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(6)),
      textStyle: textTheme.bodySmall!.copyWith(color: c.paper),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
  );
}
