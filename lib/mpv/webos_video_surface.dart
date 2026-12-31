import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart' as vp;

import 'player/platform/player_webos.dart';
import 'subtitle_cues.dart';
import 'tizen_video_surface.dart' show TizenCaptionOverlay;

/// Hosts the webOS player's [vp.VideoPlayer] for a [PlayerWebos]. The widget
/// is transparent: webOS draws the picture on a hardware plane beneath the
/// Flutter surface, positioned from this widget's laid-out box.
class WebosVideoSurface extends StatelessWidget {
  const WebosVideoSurface({super.key, required this.player});

  final PlayerWebos player;

  @override
  Widget build(BuildContext context) {
    if (player.audioOnly) return const SizedBox.expand();
    return ValueListenableBuilder<vp.VideoPlayerController?>(
      valueListenable: player.controller,
      builder: (context, controller, _) {
        if (controller == null) return const SizedBox.expand();
        return Stack(
          fit: StackFit.expand,
          children: [
            ListenableBuilder(
              listenable: Listenable.merge([player.boxFitMode, player.videoZoom, controller]),
              builder: (context, _) => LayoutBuilder(
                builder: (context, constraints) {
                  final box = constraints.biggest;
                  final size = controller.value.size;
                  final mode = player.boxFitMode.value;
                  final zoom = player.videoZoom.value;
                  final video = WebosUnscaledPlane(child: vp.VideoPlayer(controller));
                  if (size.width <= 0 || size.height <= 0 || mode == 2 || !box.isFinite) {
                    return SizedBox.expand(child: video);
                  }
                  // Real layout rather than a Transform: the plane follows the
                  // widget's box, not a paint-time scale.
                  final videoAspect = size.width / size.height;
                  final boxAspect = box.width / box.height;
                  final widthLimited = mode == 1 ? videoAspect < boxAspect : videoAspect > boxAspect;
                  final w = (widthLimited ? box.width : box.height * videoAspect) * zoom;
                  final h = (widthLimited ? box.width / videoAspect : box.height) * zoom;
                  return ClipRect(
                    child: OverflowBox(
                      maxWidth: w,
                      maxHeight: h,
                      child: SizedBox(width: w, height: h, child: video),
                    ),
                  );
                },
              ),
            ),
            _Captions(player: player, controller: controller),
          ],
        );
      },
    );
  }
}

/// Lays [child] out in engine pixels, undoing the root `FormFactorScale`.
///
/// LG's video plugin places the hardware plane from its render box's own size
/// and ignores ancestor transforms, so inside a 2x UI it would show the picture
/// at half width and height.
class WebosUnscaledPlane extends StatelessWidget {
  const WebosUnscaledPlane({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.devicePixelRatioOf(context) / View.of(context).devicePixelRatio;
    if (scale == 1) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth * scale;
        final height = constraints.maxHeight * scale;
        return Transform.scale(
          scale: 1 / scale,
          alignment: Alignment.topLeft,
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: width,
            maxWidth: width,
            minHeight: height,
            maxHeight: height,
            child: child,
          ),
        );
      },
    );
  }
}

/// Draws the selected separate subtitle file over the picture.
class _Captions extends StatelessWidget {
  const _Captions({required this.player, required this.controller});

  final PlayerWebos player;
  final vp.VideoPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player.cues, player.subtitleStyle, controller]),
      builder: (context, _) {
        final cues = player.cues.value;
        if (cues.isEmpty) return const SizedBox.shrink();
        final text = subtitleTextAt(cues, controller.value.position + player.timelineOffset - player.subtitleDelay);
        if (text.isEmpty) return const SizedBox.shrink();
        return TizenCaptionOverlay(text: text, style: player.subtitleStyle.value);
      },
    );
  }
}
