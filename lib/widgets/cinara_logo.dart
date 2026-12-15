import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The Cinara brand mark (transparent PNG), for in-app use.
const String kCinaraLogoAsset = 'assets/cinara_logo.png';

/// The Cinara app icon (black rounded tile), for places that show the app icon.
const String kCinaraIconAsset = 'assets/cinara_icon.png';

/// The styled CINARA wordmark (transparent PNG, 1032x209), used wherever the
/// app shows its name as a title.
const String kCinaraWordmarkAsset = 'assets/cinara_wordmark.png';

/// Width / height of [kCinaraWordmarkAsset].
const double kCinaraWordmarkAspectRatio = 1032 / 209;

/// The app name drawn as the Cinara wordmark instead of plain text. Screen
/// readers hear "Cinara". The neon lime washes out on light backgrounds, so
/// light themes get it on a small dark panel.
class CinaraWordmark extends StatelessWidget {
  const CinaraWordmark({super.key, this.height = 48, this.semanticLabel = 'Cinara'});

  /// Height of the wordmark itself (the light-theme panel adds padding).
  final double height;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final width = height * kCinaraWordmarkAspectRatio;
    Widget mark = Image.asset(
      kCinaraWordmarkAsset,
      width: width,
      height: height,
      cacheWidth: (width * dpr).round(),
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
    if (Theme.of(context).brightness == Brightness.light) {
      mark = DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xFF0B0B0F), borderRadius: BorderRadius.circular(height * 0.3)),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: height * 0.4, vertical: height * 0.25),
          child: mark,
        ),
      );
    }
    return Semantics(label: semanticLabel, header: true, image: true, child: mark);
  }
}

/// Static Cinara logo, decoded at the size it is shown.
class CinaraLogo extends StatelessWidget {
  const CinaraLogo({super.key, this.size = 120});

  final double size;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return Image.asset(
      kCinaraLogoAsset,
      width: size,
      height: size,
      cacheWidth: (size * dpr).round(),
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
  }
}

/// Animated Cinara logo for loading screens: a slow breathing glow, a
/// scanline sweeping down the emblem, and a brief green/magenta glitch split
/// every couple of seconds. Shows the still logo when the platform asks for
/// reduced motion.
class CinaraLoadingLogo extends StatefulWidget {
  const CinaraLoadingLogo({super.key, this.size = 160, this.semanticLabel});

  final double size;

  /// Read out by screen readers; defaults to no label (decorative).
  final String? semanticLabel;

  /// One full animation cycle.
  static const Duration cycle = Duration(milliseconds: 2400);

  @override
  State<CinaraLoadingLogo> createState() => _CinaraLoadingLogoState();
}

class _CinaraLoadingLogoState extends State<CinaraLoadingLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: CinaraLoadingLogo.cycle);

  static const Color _green = Color(0xFFC6FF3A);
  static const Color _magenta = Color(0xFFFF2BD6);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final image = Image.asset(
      kCinaraLogoAsset,
      width: size,
      height: size,
      cacheWidth: (size * dpr).round(),
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      gaplessPlayback: true,
    );

    Widget tinted(Color color) => ColorFiltered(colorFilter: ColorFilter.mode(color, BlendMode.srcIn), child: image);

    final animated = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // Breathing: 0.94..1.0 opacity, 0.985..1.015 scale.
        final breath = 0.5 - 0.5 * math.cos(t * 2 * math.pi);
        final scale = 0.985 + 0.03 * breath;
        final opacity = 0.94 + 0.06 * breath;
        // Glitch burst in the window 0.72..0.80 of the cycle.
        final glitch = t > 0.72 && t < 0.80 ? math.sin((t - 0.72) / 0.08 * math.pi) : 0.0;
        final split = size * 0.035 * glitch;
        // Scanline sweep travels top to bottom over the first 60 % of the cycle.
        final sweep = (t / 0.6).clamp(0.0, 1.0);
        final sweepVisible = t < 0.6;

        return Transform.scale(
          scale: scale,
          child: Opacity(
            opacity: opacity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (glitch > 0) ...[
                  Transform.translate(
                    offset: Offset(-split, 0),
                    child: Opacity(opacity: 0.55 * glitch, child: tinted(_green)),
                  ),
                  Transform.translate(
                    offset: Offset(split, 0),
                    child: Opacity(opacity: 0.55 * glitch, child: tinted(_magenta)),
                  ),
                ],
                image,
                if (sweepVisible)
                  ShaderMask(
                    blendMode: BlendMode.srcATop,
                    shaderCallback: (bounds) => LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: const [Color(0x00FFFFFF), Color(0x66FFFFFF), Color(0x00FFFFFF)],
                      stops: [(sweep - 0.08).clamp(0.0, 1.0), sweep, (sweep + 0.08).clamp(0.0, 1.0)],
                    ).createShader(bounds),
                    child: image,
                  ),
              ],
            ),
          ),
        );
      },
    );

    return Semantics(
      label: widget.semanticLabel,
      image: widget.semanticLabel != null,
      child: RepaintBoundary(
        child: SizedBox(width: size, height: size, child: animated),
      ),
    );
  }
}
