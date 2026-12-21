import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../utils/formatters.dart';
import '../../../utils/platform_detector.dart';

/// Minimal seek readout for Plex-style lightweight TV seeking: a progress bar
/// filled to the pending target with a tick at that point, the target time on
/// the left and the remaining time on the right — the official Plex Samsung
/// app's "lightweight seek OSD" (bar and times only, no buttons, no artwork).
///
/// Playback keeps running underneath; the bar shows the pending target while a
/// burst is armed and the live position once it settles. Deliberately cheap:
/// no thumbnails are fetched here (the official app only shows those on the
/// full OSD's focused seek bar), so a held scan never storms the server.
class PlexSeekOverlay extends StatelessWidget {
  const PlexSeekOverlay({
    super.key,
    required this.target,
    required this.duration,
    required this.hasPendingTarget,
  });

  /// Where the seek is going (pending target), or the live position once the
  /// burst has settled.
  final Duration target;
  final Duration duration;

  /// Whether a coalesced seek is still armed; the tick reads as a destination
  /// rather than a playhead while it is.
  final bool hasPendingTarget;

  /// TV overscan inset, the same rule as the skip badge: derive it from the
  /// viewport rather than assuming 1080p logical geometry.
  static double _horizontalInset(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final overscan = PlatformDetector.isTV() ? (width * 0.05).clamp(60.0, 160.0) : 48.0;
    return overscan.clamp(0.0, math.max(0.0, width / 2 - 100));
  }

  static double _bottomInset(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return PlatformDetector.isTV() ? (height * 0.05).clamp(40.0, 120.0) : 32.0;
  }

  static double _labelSize(BuildContext context) => PlatformDetector.isTV() ? 26 : 20;

  @override
  Widget build(BuildContext context) {
    final totalMs = duration.inMilliseconds;
    final progress = totalMs > 0 ? (target.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
    final remaining = duration > target ? duration - target : Duration.zero;
    final labelStyle = TextStyle(
      color: Colors.white,
      fontSize: _labelSize(context),
      fontFeatures: const [FontFeature.tabularFigures()],
      shadows: const [Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 1))],
    );
    final inset = _horizontalInset(context);
    return Align(
      key: const ValueKey('plexSeekOverlay'),
      alignment: Alignment.bottomCenter,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black.withValues(alpha: 0.55), Colors.transparent],
          ),
        ),
        padding: EdgeInsets.fromLTRB(inset, 56, inset, _bottomInset(context)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: progress,
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(2),
                          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
                        ),
                      ),
                    ),
                    Positioned(
                      left: math.max(0.0, width * progress - 7),
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: hasPendingTarget ? Border.all(color: Colors.white70, width: 2) : null,
                          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(formatDurationTimestamp(target), style: labelStyle),
                const Spacer(),
                Text('−${formatDurationTimestamp(remaining)}', style: labelStyle),
              ],
            ),
          ],
        ),
      ),
    );
  }
}