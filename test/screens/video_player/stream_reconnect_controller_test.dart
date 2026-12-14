import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/video_player/stream_reconnect_controller.dart';

void main() {
  const schedule = [Duration(seconds: 2), Duration(seconds: 4), Duration(seconds: 8)];

  late List<(Duration, int)> attempts;
  late List<int> waiting;
  late int gaveUp;
  late List<StreamReconnectAttemptResult> results;

  StreamReconnectController build() => StreamReconnectController(
    attempt: (position, attempt) async {
      attempts.add((position, attempt));
      return results.isEmpty ? StreamReconnectAttemptResult.failed : results.removeAt(0);
    },
    onWaiting: waiting.add,
    onGaveUp: () => gaveUp++,
    schedule: schedule,
  );

  setUp(() {
    attempts = [];
    waiting = [];
    gaveUp = 0;
    results = [];
  });

  test('retries on the backoff schedule from the drop position, then gives up', () {
    fakeAsync((async) {
      final c = build();
      c.onStreamFailed(const Duration(minutes: 12));
      expect(c.active, isTrue);
      expect(waiting, [1]);

      async.elapse(const Duration(milliseconds: 1999));
      expect(attempts, isEmpty);
      async.elapse(const Duration(milliseconds: 1));
      expect(attempts, [(const Duration(minutes: 12), 1)]);
      expect(waiting, [1, 2]);

      async.elapse(const Duration(seconds: 4));
      expect(attempts.length, 2);
      async.elapse(const Duration(seconds: 8));
      expect(attempts.length, 3);
      expect(gaveUp, 1);
      expect(c.active, isFalse);
    });
  });

  test('a reopened stream that renders ends the sequence', () {
    fakeAsync((async) {
      results = [StreamReconnectAttemptResult.reopened];
      final c = build();
      c.onStreamFailed(const Duration(seconds: 90));
      async.elapse(const Duration(seconds: 2));
      expect(attempts.length, 1);
      expect(c.active, isTrue, reason: 'waits for the first frame');
      c.onPlaybackResumed();
      expect(c.active, isFalse);
      async.elapse(const Duration(minutes: 5));
      expect(attempts.length, 1);
      expect(gaveUp, 0);
    });
  });

  test('a reopened stream that fails again backs off further and keeps the resume point', () {
    fakeAsync((async) {
      results = [StreamReconnectAttemptResult.reopened];
      final c = build();
      c.onStreamFailed(const Duration(seconds: 90));
      async.elapse(const Duration(seconds: 2));
      // The reopened stream died before rendering; the player reports 0.
      c.onStreamFailed(Duration.zero);
      expect(c.resumePosition, const Duration(seconds: 90));
      expect(waiting, [1, 2]);
      async.elapse(const Duration(seconds: 4));
      expect(attempts.last, (const Duration(seconds: 90), 2));
    });
  });

  test('retryNow skips the wait', () {
    fakeAsync((async) {
      final c = build();
      c.onStreamFailed(const Duration(seconds: 5));
      c.retryNow();
      async.flushMicrotasks();
      expect(attempts.length, 1);
    });
  });

  test('cancel and abandoned attempts stop silently', () {
    fakeAsync((async) {
      final c = build();
      c.onStreamFailed(const Duration(seconds: 5));
      c.cancel();
      async.elapse(const Duration(minutes: 1));
      expect(attempts, isEmpty);
      expect(gaveUp, 0);

      results = [StreamReconnectAttemptResult.abandoned];
      c.onStreamFailed(const Duration(seconds: 5));
      async.elapse(const Duration(seconds: 2));
      expect(attempts.length, 1);
      expect(c.active, isFalse);
      async.elapse(const Duration(minutes: 1));
      expect(attempts.length, 1);
      expect(gaveUp, 0);
    });
  });

  test('an error raised while an attempt is in flight fails that attempt', () {
    fakeAsync((async) {
      late StreamReconnectController c;
      c = StreamReconnectController(
        attempt: (position, attempt) async {
          attempts.add((position, attempt));
          // The reopened stream errors before the reload returns, which
          // tears the reload down: it reports abandoned.
          c.onStreamFailed(Duration.zero);
          return StreamReconnectAttemptResult.abandoned;
        },
        onWaiting: waiting.add,
        onGaveUp: () => gaveUp++,
        schedule: schedule,
      );
      c.onStreamFailed(const Duration(seconds: 30));
      async.elapse(const Duration(seconds: 2));
      expect(attempts.length, 1);
      expect(c.active, isTrue, reason: 'not abandoned: the attempt failed');
      expect(waiting, [1, 2]);
      async.elapse(const Duration(seconds: 4));
      expect(attempts.last, (const Duration(seconds: 30), 2));
      c.cancel();
    });
  });
}
