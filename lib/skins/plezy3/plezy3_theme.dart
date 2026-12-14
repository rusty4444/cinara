import 'package:flutter/material.dart';

import '../../theme/mono_theme.dart';
import '../../theme/mono_tokens.dart';

/// Colours and geometry of the Plezy 3 skin, read from the 3.0 TV UI:
/// near-black backgrounds, white primary buttons with dark text, white focus
/// outlines, 12–16 px rounded cards and dark pill chips.
abstract final class Plezy3Colors {
  static const Color background = Color(0xFF0A0A0A);
  static const Color backgroundRaised = Color(0xFF141414);
  static const Color surface = Color(0xFF1E1E1E);
  static const Color pill = Color(0xFF222222);
  static const Color pillFocused = Color(0xFFFFFFFF);
  static const Color railSelected = Color(0xFF1C1C1C);
  static const Color text = Color(0xFFF5F5F5);
  static const Color textMuted = Color(0xFF9A9A9A);
  static const Color textSecondary = Color(0xFFC9C9C9);
  static const Color onWhite = Color(0xFF0A0A0A);
  static const Color focusRing = Color(0xFFFFFFFF);
  static const Color progressTrack = Color(0x40FFFFFF);
  static const Color progressFill = Color(0xFFFFFFFF);
  static const Color iconButton = Color(0xCC2A2A2A);
  static const Color avatar = Color(0xFF7B2FBE);
  static const Color scoreAccent = Color(0xFFFFD21F);
}

abstract final class Plezy3Metrics {
  /// Collapsed rail: one 56 px icon disc plus breathing room.
  static const double railCollapsedWidth = 96;
  static const double railItemSize = 56;
  static const double cardRadius = 16;
  static const double posterRadius = 12;
  static const double focusRingWidth = 3;
  static const double contentInset = 48;
  static const double wideCardWidth = 410;
  static const double wideCardHeight = 210;
  static const double posterWidth = 190;
  static const double posterHeight = 285;
  static const double pillHeight = 64;
}

/// The skin's palette as a [MonoPalette], so every classic widget the skin
/// still shows (settings, sheets, dialogs) paints in the same colours.
const MonoPalette plezy3Palette = MonoPalette(
  bg: Plezy3Colors.background,
  surface: Plezy3Colors.surface,
  outline: Color(0x24FFFFFF),
  text: Plezy3Colors.text,
  textMuted: Color(0xA3F5F5F5),
  accent: Color(0xFFFFFFFF),
);

ThemeData? _cachedTheme;
TargetPlatform? _cachedPlatform;

/// The mono theme built from [plezy3Palette] with the skin's rounder cards,
/// heavier headings and white focus ring. Cached per target platform.
ThemeData plezy3Theme() {
  final base = monoTheme(plezy3Palette);
  if (_cachedTheme != null && _cachedPlatform == base.platform) return _cachedTheme!;
  final tokens = base.extension<MonoTokens>()!;
  final theme = base.copyWith(
    scaffoldBackgroundColor: Plezy3Colors.background,
    cardTheme: base.cardTheme.copyWith(
      color: Plezy3Colors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Plezy3Metrics.cardRadius))),
    ),
    textTheme: base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    extensions: [tokens.copyWith(radiusSm: Plezy3Metrics.posterRadius, radiusMd: Plezy3Metrics.cardRadius)],
  );
  _cachedTheme = theme;
  _cachedPlatform = base.platform;
  return theme;
}
