import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/video_player/completion_latch.dart';

void main() {
  PlayNextEndAction resolve({
    bool show = true,
    bool autoPlay = true,
    bool skipCountdown = false,
    int countdown = 10,
    bool pip = false,
  }) => resolvePlayNextEndAction(
    showPlayNextPrompt: show,
    autoPlayEnabled: autoPlay,
    skipAutoPlayCountdown: skipCountdown,
    countdownSeconds: countdown,
    isPipActive: pip,
  );

  group('Play Next prompt shown (default, unchanged behaviour)', () {
    test('auto-play with a countdown shows the prompt', () {
      expect(resolve(), PlayNextEndAction.showPrompt);
    });

    test('auto-play off shows the prompt and waits', () {
      expect(resolve(autoPlay: false), PlayNextEndAction.showPrompt);
    });

    test('zero countdown, Skip Credits to the end, or PiP go straight on with auto-play', () {
      expect(resolve(countdown: 0), PlayNextEndAction.autoplay);
      expect(resolve(skipCountdown: true), PlayNextEndAction.autoplay);
      expect(resolve(pip: true), PlayNextEndAction.autoplay);
    });

    test('PiP with auto-play off still takes the prompt', () {
      expect(resolve(autoPlay: false, pip: true), PlayNextEndAction.showPrompt);
    });
  });

  group('Play Next prompt hidden (#2537)', () {
    test('auto-play off stops and returns', () {
      expect(resolve(show: false, autoPlay: false), PlayNextEndAction.exit);
      expect(resolve(show: false, autoPlay: false, countdown: 0), PlayNextEndAction.exit);
      expect(resolve(show: false, autoPlay: false, pip: true), PlayNextEndAction.exit);
    });

    test('auto-play on still plays the next item, without a countdown prompt', () {
      expect(resolve(show: false), PlayNextEndAction.autoplay);
      expect(resolve(show: false, countdown: 30), PlayNextEndAction.autoplay);
      expect(resolve(show: false, countdown: 0), PlayNextEndAction.autoplay);
    });
  });
}
