import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../screens/video_player/tv_scan_controller.dart';
import '../../../utils/formatters.dart';
import '../../app_icon.dart';

/// On-screen readout for a TV fast scan: direction and speed (2×, 3×, 4×),
/// the target time against the duration, and how to commit or cancel.
/// Renders nothing while [controller] is not scanning.
class TvScanIndicator extends StatelessWidget {
  const TvScanIndicator({super.key, required this.controller, required this.duration});

  final TvScanController controller;
  final Duration Function() duration;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final direction = controller.direction;
        final target = controller.target;
        if (direction == null || target == null) return const SizedBox.shrink();
        final forward = direction == TvScanDirection.forward;
        final total = duration();
        final speed = controller.speed.toString();
        final progress = total > Duration.zero ? (target.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0) : 0.0;
        return Align(
          alignment: const Alignment(0, 0.75),
          child: Container(
            key: const ValueKey('tvScanIndicator'),
            constraints: const BoxConstraints(maxWidth: 560),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    AppIcon(
                      forward ? Symbols.fast_forward_rounded : Symbols.fast_rewind_rounded,
                      color: Colors.white,
                      size: 32,
                      fill: 1,
                    ),
                    Text(
                      forward
                          ? t.playerRecovery.scanForward(speed: speed)
                          : t.playerRecovery.scanBackward(speed: speed),
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      total > Duration.zero
                          ? '${formatDurationTimestamp(target)} / ${formatDurationTimestamp(total)}'
                          : formatDurationTimestamp(target),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    backgroundColor: Colors.white24,
                    valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  t.playerRecovery.scanHint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 15),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
