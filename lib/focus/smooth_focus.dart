import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

import '../services/settings_service.dart';
import '../utils/app_logger.dart';

/// The "Smooth Focus Movement" TV setting ([SettingsService.tvSmoothFocus]):
/// one place for every behaviour it switches, so turning it off restores the
/// previous look and timings exactly.
class SmoothFocus {
  SmoothFocus._();

  /// How long focus must rest on a tile before the spotlight swaps its art
  /// and text. A held Samsung remote repeats slower than this gap on some
  /// models, which with the old 150 ms swapped the spotlight on every step.
  static const Duration spotlightSettleDelay = Duration(milliseconds: 220);
  static const Duration legacySpotlightSettleDelay = Duration(milliseconds: 150);

  /// Library grid glide after a D-pad step: the rails' easing, same length
  /// as before.
  static const Curve gridScrollCurve = Curves.easeOutCubic;
  static const Curve legacyGridScrollCurve = Curves.easeInOut;

  @visibleForTesting
  static bool? debugEnabledOverride;

  static bool? _loggedEnabled;

  /// Setting value; the pref default (on) when settings are not loaded yet.
  static bool get enabled {
    final enabled =
        debugEnabledOverride ??
        SettingsService.instanceOrNull?.read(SettingsService.tvSmoothFocus) ??
        SettingsService.tvSmoothFocus.defaultValue;
    if (_loggedEnabled != enabled) {
      _loggedEnabled = enabled;
      appLogger.i('SmoothFocus: ${enabled ? 'on' : 'off'} (cached rows blur, spotlight settle, grid easing)');
    }
    return enabled;
  }

  static Duration get settleDelay => enabled ? spotlightSettleDelay : legacySpotlightSettleDelay;

  static Curve get gridCurve => enabled ? gridScrollCurve : legacyGridScrollCurve;
}
