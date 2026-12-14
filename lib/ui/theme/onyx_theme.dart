import 'package:flutter/material.dart';

import 'onyx_tokens.dart';

/// Builds the Onyx Chapters Material 3 theme.
///
/// This is a token-driven shell: it changes chrome, typography and control
/// styling without changing the product's layout or behaviour. Screens can
/// adopt the Onyx components incrementally.
ThemeData buildOnyxTheme({
  required Brightness brightness,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  final bool dark = brightness == Brightness.dark;

  final Color page = dark ? OnyxColors.page : OnyxColors.lightPage;
  final Color sheet = dark ? OnyxColors.sheet : OnyxColors.lightSheet;
  final Color key = dark ? OnyxColors.key : OnyxColors.lightKey;
  final Color lift = dark ? OnyxColors.lift : OnyxColors.lightLift;
  final Color ink = dark ? OnyxColors.ink : OnyxColors.lightInk;
  final Color ink2 = dark ? OnyxColors.ink2 : OnyxColors.lightInk2;
  final Color ink3 = dark ? OnyxColors.ink3 : OnyxColors.lightInk3;
  final Color accent = dark ? OnyxColors.ink : OnyxColors.onWhite;
  final Color onAccent = dark ? OnyxColors.onWhite : OnyxColors.ink;

  final OnyxSemanticColors semantic =
      dark ? OnyxSemanticColors.dark : OnyxSemanticColors.light;

  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  ).copyWith(
    primary: accent,
    onPrimary: onAccent,
    primaryContainer: key,
    onPrimaryContainer: ink,
    secondary: key,
    onSecondary: ink,
    secondaryContainer: lift,
    onSecondaryContainer: ink,
    tertiary: ink2,
    onTertiary: page,
    error: semantic.validationRed,
    onError: Colors.black,
    surface: sheet,
    onSurface: ink,
    onSurfaceVariant: ink2,
    surfaceContainerLowest: page,
    surfaceContainerLow: sheet,
    surfaceContainer: sheet,
    surfaceContainerHigh: key,
    surfaceContainerHighest: lift,
    outline: lift,
    outlineVariant: key,
    shadow: Colors.transparent,
    scrim: Colors.black54,
    inverseSurface: ink,
    onInverseSurface: page,
    inversePrimary: onAccent,
  );

  final TextTheme baseText =
      dark ? Typography.material2021().white : Typography.material2021().black;

  final TextTheme textTheme = baseText.copyWith(
    displayLarge:
        onyxSerif(size: 48, weight: FontWeight.w500, color: ink, height: 1.05),
    displayMedium:
        onyxSerif(size: 36, weight: FontWeight.w500, color: ink, height: 1.08),
    displaySmall:
        onyxSerif(size: 30, weight: FontWeight.w500, color: ink, height: 1.12),
    headlineLarge:
        onyxSerif(size: 30, weight: FontWeight.w500, color: ink, height: 1.15),
    headlineMedium:
        onyxSerif(size: 25, weight: FontWeight.w500, color: ink, height: 1.18),
    headlineSmall:
        onyxSerif(size: 21, weight: FontWeight.w500, color: ink, height: 1.2),
    titleLarge:
        onyxSerif(size: 18, weight: FontWeight.w600, color: ink, height: 1.25),
    titleMedium:
        onyxText(size: 16, weight: FontWeight.w700, color: ink, height: 1.3),
    titleSmall:
        onyxText(size: 14.5, weight: FontWeight.w700, color: ink, height: 1.3),
    bodyLarge:
        onyxText(size: 15, weight: FontWeight.w500, color: ink, height: 1.45),
    bodyMedium: onyxText(
        size: 13.5, weight: FontWeight.w500, color: ink2, height: 1.45),
    bodySmall:
        onyxText(size: 12, weight: FontWeight.w500, color: ink3, height: 1.4),
    labelLarge: onyxText(size: 15, weight: FontWeight.w700, color: onAccent),
    labelMedium: onyxText(size: 11.5, weight: FontWeight.w700, color: ink3),
    labelSmall: onyxText(
      size: 10.5,
      weight: FontWeight.w700,
      color: ink3,
      letterSpacing: 0.7,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: page,
    canvasColor: page,
    cardColor: sheet,
    dialogBackgroundColor: sheet,
    dividerColor: Colors.transparent,
    hintColor: ink3,
    disabledColor: ink3.withValues(alpha: 0.5),
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    textTheme: textTheme,
    iconTheme: IconThemeData(color: ink2),
    primaryIconTheme: IconThemeData(color: ink),
    appBarTheme: AppBarTheme(
      backgroundColor: page,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: onyxText(size: 18, weight: FontWeight.w800, color: ink),
      iconTheme: IconThemeData(color: ink2),
      actionsIconTheme: IconThemeData(color: ink2),
    ),
    cardTheme: CardThemeData(
      color: sheet,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.card),
        side: BorderSide(color: semantic.hairline, width: 0.5),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: sheet,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.card),
      ),
      titleTextStyle: onyxSerif(size: 24, weight: FontWeight.w600, color: ink),
      contentTextStyle:
          onyxText(size: 15, weight: FontWeight.w500, color: ink2),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: sheet,
      modalBackgroundColor: sheet,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OnyxRadii.card),
        ),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: Colors.transparent,
      thickness: 0,
      space: 0,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: ink,
      unselectedLabelColor: ink3,
      indicatorColor: ink,
      dividerColor: Colors.transparent,
      labelStyle: onyxText(size: 14, weight: FontWeight.w700, color: ink),
      unselectedLabelStyle:
          onyxText(size: 14, weight: FontWeight.w500, color: ink3),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: ink2,
      textColor: ink,
      selectedColor: ink,
      selectedTileColor: sheet,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll<Color>(ink2),
        overlayColor: WidgetStatePropertyAll<Color>(
          ink.withValues(alpha: 0.08),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: key,
      contentTextStyle: onyxText(size: 13, weight: FontWeight.w500, color: ink),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.row),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: sheet,
      surfaceTintColor: Colors.transparent,
      textStyle: onyxText(size: 14, weight: FontWeight.w600, color: ink),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.tile),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: key,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: OnyxSpace.x16,
        vertical: OnyxSpace.x14,
      ),
      hintStyle: onyxText(size: 15, weight: FontWeight.w500, color: ink3),
      labelStyle: onyxText(size: 13, weight: FontWeight.w600, color: ink2),
      helperStyle: onyxText(size: 11.5, weight: FontWeight.w500, color: ink3),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.row),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.row),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.row),
        borderSide: BorderSide(color: ink2, width: 1),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.row),
        borderSide: BorderSide(color: semantic.validationRed, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OnyxRadii.row),
        borderSide: BorderSide(color: semantic.validationRed, width: 1),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith<Color>(
          (Set<WidgetState> states) =>
              states.contains(WidgetState.disabled) ? key : accent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith<Color>(
          (Set<WidgetState> states) =>
              states.contains(WidgetState.disabled) ? ink3 : onAccent,
        ),
        overlayColor: WidgetStatePropertyAll<Color>(
          onAccent.withValues(alpha: 0.12),
        ),
        elevation: const WidgetStatePropertyAll<double>(0),
        shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(
              horizontal: OnyxSpace.x20, vertical: OnyxSpace.x12),
        ),
        textStyle: WidgetStatePropertyAll<TextStyle>(
          onyxText(size: 15.5, weight: FontWeight.w800),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith<Color>(
          (Set<WidgetState> states) =>
              states.contains(WidgetState.disabled) ? ink3 : ink,
        ),
        backgroundColor: WidgetStateProperty.resolveWith<Color>(
          (Set<WidgetState> states) => states.contains(WidgetState.disabled)
              ? Colors.transparent
              : sheet,
        ),
        overlayColor:
            WidgetStatePropertyAll<Color>(ink.withValues(alpha: 0.08)),
        elevation: const WidgetStatePropertyAll<double>(0),
        side: WidgetStateProperty.resolveWith<BorderSide>(
          (Set<WidgetState> states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? semantic.hairline.withValues(alpha: 0.45)
                : semantic.hairline,
            width: 0.8,
          ),
        ),
        shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(
              horizontal: OnyxSpace.x16, vertical: OnyxSpace.x10),
        ),
        textStyle: WidgetStatePropertyAll<TextStyle>(
          onyxText(size: 14, weight: FontWeight.w700),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll<Color>(ink2),
        overlayColor:
            WidgetStatePropertyAll<Color>(ink.withValues(alpha: 0.08)),
        shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
        textStyle: WidgetStatePropertyAll<TextStyle>(
          onyxText(size: 14, weight: FontWeight.w700),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: key,
      selectedColor: lift,
      disabledColor: sheet,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: onyxText(size: 12, weight: FontWeight.w700, color: ink),
      secondaryLabelStyle:
          onyxText(size: 12, weight: FontWeight.w700, color: ink2),
      padding:
          const EdgeInsets.symmetric(horizontal: OnyxSpace.x10, vertical: 2),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color>(
        (Set<WidgetState> states) =>
            states.contains(WidgetState.selected) ? accent : ink3,
      ),
      trackColor: WidgetStateProperty.resolveWith<Color>(
        (Set<WidgetState> states) =>
            states.contains(WidgetState.selected) ? lift : key,
      ),
      trackOutlineColor:
          const WidgetStatePropertyAll<Color>(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: lift,
      thumbColor: accent,
      overlayColor: accent.withValues(alpha: 0.12),
      trackHeight: OnyxSizes.railHeight,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: accent,
      linearTrackColor: lift,
      circularTrackColor: lift,
      linearMinHeight: OnyxSizes.railHeight,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: sheet,
      surfaceTintColor: Colors.transparent,
      indicatorColor: lift,
      elevation: 0,
      height: 64,
      labelTextStyle: WidgetStatePropertyAll<TextStyle>(
        onyxText(size: 10, weight: FontWeight.w700, color: ink2),
      ),
      iconTheme: WidgetStateProperty.resolveWith<IconThemeData>(
        (Set<WidgetState> states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? ink : ink3,
          size: 20,
        ),
      ),
    ),
    extensions: <ThemeExtension<dynamic>>[semantic],
  );
}
