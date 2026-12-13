import 'package:flutter/material.dart';
import 'package:video_player_avplay/video_player.dart' as avp;

import 'player/platform/player_tizen.dart';

/// Hosts AVPlay's hole-punch [avp.VideoPlayer] for a [PlayerTizen] and draws
/// the text captions AVPlay decodes from the selected subtitle track.
class TizenVideoSurface extends StatelessWidget {
  const TizenVideoSurface({super.key, required this.player});

  final PlayerTizen player;

  @override
  Widget build(BuildContext context) {
    if (player.audioOnly) return const SizedBox.expand();
    return ValueListenableBuilder<avp.VideoPlayerController?>(
      valueListenable: player.controller,
      builder: (context, controller, _) {
        if (controller == null) return const SizedBox.expand();
        return Stack(
          fit: StackFit.expand,
          children: [
            _ScaledVideo(player: player, controller: controller),
            _Captions(player: player, controller: controller),
          ],
        );
      },
    );
  }
}

class _ScaledVideo extends StatelessWidget {
  const _ScaledVideo({required this.player, required this.controller});

  final PlayerTizen player;
  final avp.VideoPlayerController controller;

  @override
  Widget build(BuildContext context) {
    // The hole widget reports its own laid-out box (localToGlobal + size) to
    // the hardware plane, so the fit is computed here as real layout rather
    // than through a FittedBox/Transform, whose scale the plane never sees.
    return ListenableBuilder(
      listenable: Listenable.merge([player.boxFitMode, player.videoZoom, controller]),
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final box = constraints.biggest;
            final size = controller.value.size;
            final mode = player.boxFitMode.value;
            final zoom = player.videoZoom.value;
            final video = avp.VideoPlayer(controller);
            if (size.width <= 0 || size.height <= 0 || mode == 2 || !box.isFinite) {
              return SizedBox.expand(child: video);
            }
            final videoAspect = size.width / size.height;
            final boxAspect = box.width / box.height;
            final widthLimited = mode == 1 ? videoAspect < boxAspect : videoAspect > boxAspect;
            var w = widthLimited ? box.width : box.height * videoAspect;
            var h = widthLimited ? box.width / videoAspect : box.height;
            w *= zoom;
            h *= zoom;
            return OverflowBox(
              minWidth: w,
              maxWidth: w,
              minHeight: h,
              maxHeight: h,
              child: SizedBox(width: w, height: h, child: video),
            );
          },
        );
      },
    );
  }
}

class _Captions extends StatelessWidget {
  const _Captions({required this.player, required this.controller});

  final PlayerTizen player;
  final avp.VideoPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player.captionsVisible, controller]),
      builder: (context, _) {
        if (!player.captionsVisible.value) return const SizedBox.shrink();
        final captions = controller.value.captions.textCaptions;
        if (captions == null || captions.isEmpty) return const SizedBox.shrink();
        final text = captions.map((c) => c.text).where((t) => t.trim().isNotEmpty).join('\n');
        if (text.isEmpty) return const SizedBox.shrink();
        final height = MediaQuery.sizeOf(context).height;
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(bottom: height * 0.06, left: 48, right: 48),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: height * 0.045,
                height: 1.2,
                shadows: const [
                  Shadow(blurRadius: 4, color: Colors.black),
                  Shadow(offset: Offset(2, 2), blurRadius: 2, color: Colors.black),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
