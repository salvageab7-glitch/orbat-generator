import 'dart:io' show Platform;
import 'package:flutter/material.dart';

/// Porcelain Deck design tokens (adapted for ORBAT Generator).
///
/// Source style: `DESIGN.md` (root) / stringers.io "Porcelain Deck".
/// Two interchangeable bases: warm porcelain light and warm charcoal dark.
/// Serif asks, sans answers. Black/white pill actions, hairline white cards,
/// one terracotta accent per screen.
abstract final class OnyxColors {
  // ---- Dark base (Porcelain Deck dark) ----
  static const page = Color(0xFF161513); // canvas
  static const sheet = Color(0xFF211F1C); // surface / card
  static const key = Color(0xFF2E2C29); // well / selected
  static const lift = Color(0xFF3A3733); // hairline / raised key
  static const ink = Color(0xFFF4F2ED); // ink on dark
  static const ink2 = Color(0xFF9D9992); // secondary
  static const ink3 = Color(0xFF6C6964); // tertiary
  static const onWhite = Color(0xFF111111);
  static const scrimBadge = Color(0xB8000000); // 72%
  static const scrimControl = Color(0x4D000000); // 30%

  // ---- Light base (Porcelain Deck light) ----
  static const lightPage = Color(0xFFF7F5F0); // canvas
  static const lightSheet = Color(0xFFFFFFFF); // card
  static const lightKey = Color(0xFFEFEDE8); // well
  static const lightLift = Color(0xFFDAD7D0); // hairline
  static const lightInk = Color(0xFF111111);
  static const lightInk2 = Color(0xFF6E6C67);
  static const lightInk3 = Color(0xFFA3A09A);

  // ---- Shared accents ----
  static const accent = Color(0xFFD9714E); // terracotta "now" marker
  static const hairline = Color(0xFFDAD7D0);
  static const hairlineSoft = Color(0xFFE6E3DD);
  static const bubbleLight = Color(0xFFECEAE5);
  static const bubbleDark = Color(0xFF2B2926);

  // Pastel chips (content colour only).
  static const chipButter = Color(0xFFF6E1A8);
  static const chipButterInk = Color(0xFF7A5A12);
  static const chipSage = Color(0xFFDCE5D4);
  static const chipSageInk = Color(0xFF3F5A38);
  static const chipMist = Color(0xFFE1E2EC);
  static const chipMistInk = Color(0xFF454A6B);
  static const chipButterDark = Color(0xFF4A3E1E);
  static const chipButterInkDark = Color(0xFFF1D58A);
  static const chipSageDark = Color(0xFF2F3A2B);
  static const chipSageInkDark = Color(0xFFBFD3B5);
  static const chipMistDark = Color(0xFF2E3040);
  static const chipMistInkDark = Color(0xFFC5C8E0);

  // Semantic content colours (validation). Kept warm rather than neon.
  static const validationRed = Color(0xFFD9714E); // terracotta, not fire red
  static const validationAmber = Color(0xFFF1D58A);
  static const validationGreen = Color(0xFFBFD3B5);

  // Content hues kept for the (unused) poster helper; Porcelain avoids them.
  static const vermilionTop = Color(0xFFE8452C);
  static const vermilionBottom = Color(0xFFB8220F);
  static const navyTop = Color(0xFF243272);
  static const navyBottom = Color(0xFF121A44);
  static const tealTop = Color(0xFF2F7479);
  static const tealBottom = Color(0xFF194449);
  static const sunTop = Color(0xFFF6CF55);
  static const sunBottom = Color(0xFFEBA736);
  static const violetTop = Color(0xFF7C5CF2);
  static const violetBottom = Color(0xFF4428A8);
  static const boneTop = Color(0xFFEFE8DC);
  static const boneBottom = Color(0xFFD8CDBB);
  static const pinkTop = Color(0xFFF497AE);
  static const pinkBottom = Color(0xFFE2648A);
}

abstract final class OnyxSpace {
  static const x2 = 2.0;
  static const x4 = 4.0;
  static const x6 = 6.0;
  static const x8 = 8.0;
  static const x10 = 10.0;
  static const x12 = 12.0;
  static const x14 = 14.0;
  static const x16 = 16.0;
  static const x20 = 20.0;
  static const x24 = 24.0;
  static const surfaceInset = 12.0;
  static const textMargin = 20.0;
  static const cardGap = 14.0;
  static const sectionGap = 30.0;
}

abstract final class OnyxRadii {
  static const chip = 5.0;
  static const badge = 5.0;
  static const thumb = 10.0;
  static const key = 13.0;
  static const row = 19.0;
  static const pill = 9999.0;
  static const tile = 22.0;
  static const bubble = 22.0;
  static const stage = 24.0;
  static const card = 26.0;
  static const full = 9999.0;
}

abstract final class OnyxSizes {
  static const touch = 44.0;
  static const pillHeight = 52.0;
  static const tabHeight = 64.0;
  static const discPrimary = 88.0;
  static const discSecondary = 58.0;
  static const discSmall = 38.0;
  static const squareKey = 46.0;
  static const capsule = 46.0;
  static const railHeight = 4.0;
  static const railGap = 4.0;
}

/// One sans family per platform for answers/chrome, and a serif for questions.
abstract final class OnyxFonts {
  static String get family =>
      Platform.isAndroid ? 'Noto Sans CJK SC' : 'Microsoft YaHei';

  static List<String> get fallback => Platform.isAndroid
      ? const <String>['Noto Sans CJK SC', 'Noto Sans SC']
      : const <String>['Microsoft YaHei'];

  /// Serif "asks the question": New York on iOS is unavailable here, so use
  /// Georgia (Windows) / Noto Serif (Android) with a graceful fallback.
  static String get serifFamily =>
      Platform.isAndroid ? 'Noto Serif CJK SC' : 'Georgia';

  static List<String> get serifFallback => Platform.isAndroid
      ? const <String>['Noto Serif CJK SC', 'Noto Serif SC', 'serif']
      : const <String>['Georgia', 'Times New Roman', 'SimSun'];
}

/// Flat 16:9 poster palette; retained for compatibility, not used by Porcelain.
@immutable
class OnyxPoster {
  final String name;
  final Color top;
  final Color bottom;
  final Color motif;
  final Color quiet;

  const OnyxPoster({
    required this.name,
    required this.top,
    required this.bottom,
    required this.motif,
    required this.quiet,
  });

  LinearGradient get gradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[top, bottom],
      );

  static const vermilion = OnyxPoster(
    name: 'Vermilion',
    top: OnyxColors.vermilionTop,
    bottom: OnyxColors.vermilionBottom,
    motif: Color(0xFFFFE9D6),
    quiet: Color(0xFF7C150A),
  );
  static const navy = OnyxPoster(
    name: 'Navy',
    top: OnyxColors.navyTop,
    bottom: OnyxColors.navyBottom,
    motif: Color(0xFFF7B23B),
    quiet: Color(0xFF3B4C96),
  );
  static const teal = OnyxPoster(
    name: 'Teal',
    top: OnyxColors.tealTop,
    bottom: OnyxColors.tealBottom,
    motif: Color(0xFFD7F2E8),
    quiet: Color(0xFF7FC4BE),
  );
  static const sun = OnyxPoster(
    name: 'Sun',
    top: OnyxColors.sunTop,
    bottom: OnyxColors.sunBottom,
    motif: Color(0xFF1D2440),
    quiet: Color(0xFFF7E7A8),
  );
  static const violet = OnyxPoster(
    name: 'Violet',
    top: OnyxColors.violetTop,
    bottom: OnyxColors.violetBottom,
    motif: Color(0xFFF3EDFF),
    quiet: Color(0xFFB5A4FF),
  );
  static const bone = OnyxPoster(
    name: 'Bone',
    top: OnyxColors.boneTop,
    bottom: OnyxColors.boneBottom,
    motif: Color(0xFF23201C),
    quiet: Color(0xFFD8452F),
  );
  static const pink = OnyxPoster(
    name: 'Pink',
    top: OnyxColors.pinkTop,
    bottom: OnyxColors.pinkBottom,
    motif: Color(0xFF4A1230),
    quiet: Color(0xFFFFD3DF),
  );

  static const all = <OnyxPoster>[
    vermilion,
    navy,
    teal,
    sun,
    violet,
    bone,
    pink,
  ];
}

TextStyle onyxText({
  required double size,
  FontWeight weight = FontWeight.w700,
  Color color = OnyxColors.ink,
  double? height,
  double? letterSpacing,
}) {
  // Microsoft YaHei / Noto Sans CJK have regular + bold reliably; intermediate
  // weights are synthesized and can produce uneven strokes between glyphs.
  final FontWeight resolved =
      weight.index >= FontWeight.w600.index ? FontWeight.w700 : FontWeight.w400;
  return TextStyle(
    fontSize: size,
    fontWeight: resolved,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
    fontFamily: OnyxFonts.family,
    fontFamilyFallback: OnyxFonts.fallback,
    textBaseline: TextBaseline.alphabetic,
    inherit: false,
  );
}

/// Serif variant for questions/headlines (Porcelain "serif asks").
TextStyle onyxSerif({
  required double size,
  FontWeight weight = FontWeight.w600,
  Color color = OnyxColors.ink,
  double? height,
  double? letterSpacing,
}) {
  return TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
    fontFamily: OnyxFonts.serifFamily,
    fontFamilyFallback: OnyxFonts.serifFallback,
    textBaseline: TextBaseline.alphabetic,
    inherit: false,
  );
}

/// Product-specific semantic colours that chrome intentionally does not use.
@immutable
class OnyxSemanticColors extends ThemeExtension<OnyxSemanticColors> {
  final Color validationRed;
  final Color validationAmber;
  final Color validationGreen;
  final Color sheet;
  final Color key;
  final Color lift;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color bubble;
  final Color accent;
  final Color hairline;

  const OnyxSemanticColors({
    required this.validationRed,
    required this.validationAmber,
    required this.validationGreen,
    required this.sheet,
    required this.key,
    required this.lift,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.bubble,
    required this.accent,
    required this.hairline,
  });

  static const dark = OnyxSemanticColors(
    validationRed: OnyxColors.validationRed,
    validationAmber: OnyxColors.validationAmber,
    validationGreen: OnyxColors.validationGreen,
    sheet: OnyxColors.sheet,
    key: OnyxColors.key,
    lift: OnyxColors.lift,
    ink: OnyxColors.ink,
    ink2: OnyxColors.ink2,
    ink3: OnyxColors.ink3,
    bubble: OnyxColors.bubbleDark,
    accent: OnyxColors.accent,
    hairline: OnyxColors.lift,
  );

  static const light = OnyxSemanticColors(
    validationRed: Color(0xFFC4553A),
    validationAmber: Color(0xFF8A6A12),
    validationGreen: Color(0xFF3F5A38),
    sheet: OnyxColors.lightSheet,
    key: OnyxColors.lightKey,
    lift: OnyxColors.lightLift,
    ink: OnyxColors.lightInk,
    ink2: OnyxColors.lightInk2,
    ink3: OnyxColors.lightInk3,
    bubble: OnyxColors.bubbleLight,
    accent: OnyxColors.accent,
    hairline: OnyxColors.hairline,
  );

  @override
  OnyxSemanticColors copyWith({
    Color? validationRed,
    Color? validationAmber,
    Color? validationGreen,
    Color? sheet,
    Color? key,
    Color? lift,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? bubble,
    Color? accent,
    Color? hairline,
  }) {
    return OnyxSemanticColors(
      validationRed: validationRed ?? this.validationRed,
      validationAmber: validationAmber ?? this.validationAmber,
      validationGreen: validationGreen ?? this.validationGreen,
      sheet: sheet ?? this.sheet,
      key: key ?? this.key,
      lift: lift ?? this.lift,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      bubble: bubble ?? this.bubble,
      accent: accent ?? this.accent,
      hairline: hairline ?? this.hairline,
    );
  }

  @override
  OnyxSemanticColors lerp(ThemeExtension<OnyxSemanticColors>? other, double t) {
    if (other is! OnyxSemanticColors) return this;
    return OnyxSemanticColors(
      validationRed: Color.lerp(validationRed, other.validationRed, t)!,
      validationAmber: Color.lerp(validationAmber, other.validationAmber, t)!,
      validationGreen: Color.lerp(validationGreen, other.validationGreen, t)!,
      sheet: Color.lerp(sheet, other.sheet, t)!,
      key: Color.lerp(key, other.key, t)!,
      lift: Color.lerp(lift, other.lift, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      ink2: Color.lerp(ink2, other.ink2, t)!,
      ink3: Color.lerp(ink3, other.ink3, t)!,
      bubble: Color.lerp(bubble, other.bubble, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
    );
  }
}

extension OnyxContext on BuildContext {
  OnyxSemanticColors get onyx =>
      Theme.of(this).extension<OnyxSemanticColors>() ?? OnyxSemanticColors.dark;
}
