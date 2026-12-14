import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../services/device_performance.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';

/// Whether TV shelves get a blurred copy of the artwork behind them: the
/// "Blurred backdrop behind rows" setting, skipped on the reduced performance
/// tier where a full-width backdrop filter costs too much per frame.
bool shouldBlurRowsBackdrop({required bool settingEnabled, bool? reducedPerformance}) {
  if (!settingEnabled) return false;
  return !(reducedPerformance ?? DevicePerformance.isReduced);
}

/// Reads the setting (default on when settings are not loaded yet) and the
/// performance tier. Logs the first decision so the owner can confirm it on
/// the TV.
bool rowsBackdropBlurEnabled() {
  final settingEnabled =
      SettingsService.instanceOrNull?.read(SettingsService.tvBlurredRowsBackdrop) ??
      SettingsService.tvBlurredRowsBackdrop.defaultValue;
  final enabled = shouldBlurRowsBackdrop(settingEnabled: settingEnabled);
  if (_loggedDecision != enabled) {
    _loggedDecision = enabled;
    appLogger.i(
      'Home blur: rows backdrop blur ${enabled ? 'on' : 'off'} '
      '(setting ${settingEnabled ? 'on' : 'off'}, reduced tier ${DevicePerformance.isReduced})',
    );
  }
  return enabled;
}

bool? _loggedDecision;

/// Band offsets (from [top]) of the graduated edge above a [RowsBackdropBlur]:
/// [steps] bands of equal height, each blurring a little more than the one
/// above, so the blur ramps in instead of starting at a hard line.
@visibleForTesting
List<({double top, double height, double sigma})> rowsBlurBands({
  required double top,
  required double feather,
  required double sigma,
  int steps = 3,
}) {
  final bands = <({double top, double height, double sigma})>[];
  if (feather > 0 && steps > 0) {
    final bandHeight = feather / steps;
    for (var i = 0; i < steps; i++) {
      bands.add((top: top - feather + (i * bandHeight), height: bandHeight, sigma: sigma * (i + 1) / (steps + 1)));
    }
  }
  bands.add((top: top, height: double.infinity, sigma: sigma));
  return bands;
}

/// Blurs whatever is already painted beneath it (the spotlight artwork) from
/// [top] to the bottom of its box, with a short graduated edge above [top].
/// Place it in a full-size [Stack] directly above the artwork and below any
/// scrims, so the scrims and the rows stay sharp.
class RowsBackdropBlur extends StatelessWidget {
  const RowsBackdropBlur({super.key, required this.top, this.sigma = 18, this.feather = 48});

  /// Distance from the top of the box where the full blur starts.
  final double top;
  final double sigma;

  /// Height of the graduated edge above [top].
  final double feather;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final band in rowsBlurBands(top: top, feather: feather, sigma: sigma))
            Positioned(
              left: 0,
              right: 0,
              top: band.top,
              height: band.height.isFinite ? band.height : null,
              bottom: band.height.isFinite ? null : 0,
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: band.sigma, sigmaY: band.sigma, tileMode: TileMode.clamp),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [RowsBackdropBlur] without the live backdrop filter: blurs a copy of the
/// [artwork] (the same widget the spotlight paints underneath) in the same
/// bands, each in its own layer. A backdrop filter re-reads and re-blurs the
/// screen on every frame anything moves (every focus step and row glide);
/// these layers only repaint when the artwork itself changes, so the engine
/// can keep the blurred result and reuse it while the rows animate.
///
/// Place it directly above the artwork, inside the same box.
class CachedRowsBlur extends StatelessWidget {
  const CachedRowsBlur({super.key, required this.top, required this.artwork, this.sigma = 18, this.feather = 48});

  final double top;
  final double sigma;
  final double feather;
  final Widget artwork;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final band in rowsBlurBands(top: top, feather: feather, sigma: sigma))
            Positioned.fill(
              child: ClipRect(
                clipper: RowsBlurBandClipper(top: band.top, height: band.height),
                child: RepaintBoundary(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: band.sigma, sigmaY: band.sigma, tileMode: TileMode.clamp),
                    // Clipping the input too keeps each band's offscreen
                    // blur near the size of the band, not the whole screen.
                    // It reaches 3 sigma past the band, as the backdrop
                    // filter's read did, so band edges blend the same way.
                    child: ClipRect(
                      clipper: RowsBlurBandClipper(top: band.top, height: band.height, overscan: band.sigma * 3),
                      child: artwork,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The horizontal strip [top]..[top]+[height] of its box (to the bottom when
/// [height] is infinite).
@visibleForTesting
class RowsBlurBandClipper extends CustomClipper<Rect> {
  const RowsBlurBandClipper({required this.top, required this.height, this.overscan = 0});

  final double top;
  final double height;

  /// Extra height kept above and below the strip.
  final double overscan;

  @override
  Rect getClip(Size size) {
    final clampedTop = (top - overscan).clamp(0.0, size.height);
    final bottom = height.isFinite ? (top + height + overscan).clamp(0.0, size.height) : size.height;
    return Rect.fromLTRB(0, clampedTop, size.width, bottom);
  }

  @override
  bool shouldReclip(RowsBlurBandClipper oldClipper) =>
      oldClipper.top != top || oldClipper.height != height || oldClipper.overscan != overscan;
}
