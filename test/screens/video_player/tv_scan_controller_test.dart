import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/video_player/tv_scan_controller.dart';

const _ts = Duration.zero;

KeyDownEvent down(LogicalKeyboardKey key) =>
    KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: _ts);
KeyRepeatEvent repeat(LogicalKeyboardKey key) =>
    KeyRepeatEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: _ts);
KeyUpEvent up(LogicalKeyboardKey key) =>
    KeyUpEvent(physicalKey: PhysicalKeyboardKey.keyA, logicalKey: key, timeStamp: _ts);

void main() {
  late Duration position;
  late Duration duration;
  late int started;
  late int chaptersOpened;
  late List<(Duration, bool)> commits;

  TvScanController build() => TvScanController(
    position: () => position,
    duration: () => duration,
    skipSeconds: () => 10,
    onScanStarted: () => started++,
    onCommit: (target, {required resume}) => commits.add((target, resume)),
    onOpenChaptersOrInfo: () => chaptersOpened++,
  );

  setUp(() {
    position = const Duration(minutes: 10);
    duration = const Duration(hours: 1);
    started = 0;
    chaptersOpened = 0;
    commits = [];
  });

  test('a single arrow press is left to the normal skip path', () {
    final c = build();
    expect(c.handleKey(down(LogicalKeyboardKey.arrowRight), chromeHidden: true), isFalse);
    expect(c.handleKey(up(LogicalKeyboardKey.arrowRight), chromeHidden: true), isFalse);
    expect(c.scanning, isFalse);
    expect(started, 0);
  });

  test('holding an arrow scans at 2x; further presses step to 3x and 4x', () {
    fakeAsync((async) {
      final c = build();
      c.handleKey(down(LogicalKeyboardKey.arrowRight), chromeHidden: true);
      expect(c.handleKey(repeat(LogicalKeyboardKey.arrowRight), chromeHidden: true), isTrue);
      expect(c.scanning, isTrue);
      expect(c.speed, 2);
      expect(started, 1);
      // Further repeats and the release of the same hold are spent.
      expect(c.handleKey(repeat(LogicalKeyboardKey.arrowRight), chromeHidden: true), isTrue);
      expect(c.handleKey(up(LogicalKeyboardKey.arrowRight), chromeHidden: true), isTrue);
      expect(c.speed, 2);

      // 2x: two skips (20 s) of media per second.
      async.elapse(const Duration(seconds: 1));
      expect(c.target, const Duration(minutes: 10, seconds: 20));

      c.handleKey(down(LogicalKeyboardKey.arrowRight), chromeHidden: true);
      c.handleKey(up(LogicalKeyboardKey.arrowRight), chromeHidden: true);
      expect(c.speed, 3);
      c.handleKey(down(LogicalKeyboardKey.arrowRight), chromeHidden: true);
      c.handleKey(up(LogicalKeyboardKey.arrowRight), chromeHidden: true);
      expect(c.speed, 4);
      c.handleKey(down(LogicalKeyboardKey.arrowRight), chromeHidden: true);
      expect(c.speed, 4, reason: '4x is the top speed');
      c.dispose();
    });
  });

  test('FF starts a scan; OK commits the target and resumes', () {
    fakeAsync((async) {
      final c = build();
      expect(c.handleKey(down(LogicalKeyboardKey.mediaFastForward), chromeHidden: false), isTrue);
      expect(c.scanning, isTrue);
      async.elapse(const Duration(seconds: 2));
      expect(c.handleKey(up(LogicalKeyboardKey.mediaFastForward), chromeHidden: false), isTrue);

      expect(c.handleKey(down(LogicalKeyboardKey.select), chromeHidden: true), isTrue);
      expect(commits, [(const Duration(minutes: 10, seconds: 40), true)]);
      expect(c.scanning, isFalse);
      // The OK release is consumed so it cannot activate anything else.
      expect(c.handleKey(up(LogicalKeyboardKey.select), chromeHidden: true), isTrue);
      c.dispose();
    });
  });

  test('pause commits without resuming; cancel leaves the playhead', () {
    fakeAsync((async) {
      final c = build();
      c.handleKey(down(LogicalKeyboardKey.mediaRewind), chromeHidden: true);
      async.elapse(const Duration(seconds: 1));
      c.handleKey(down(LogicalKeyboardKey.mediaPause), chromeHidden: true);
      expect(commits, [(const Duration(minutes: 9, seconds: 40), false)]);

      c.handleKey(down(LogicalKeyboardKey.mediaRewind), chromeHidden: true);
      c.cancel();
      expect(c.scanning, isFalse);
      expect(commits.length, 1);
      c.dispose();
    });
  });

  test('the opposite direction steps down, then reverses at 2x', () {
    fakeAsync((async) {
      final c = build();
      c.press(TvScanDirection.forward);
      c.press(TvScanDirection.forward);
      expect(c.speed, 3);
      c.press(TvScanDirection.backward);
      expect(c.speed, 2);
      expect(c.direction, TvScanDirection.forward);
      c.press(TvScanDirection.backward);
      expect(c.direction, TvScanDirection.backward);
      expect(c.speed, 2);
      c.dispose();
    });
  });

  test('the target stays inside the item', () {
    fakeAsync((async) {
      position = const Duration(seconds: 5);
      final c = build();
      c.press(TvScanDirection.backward);
      async.elapse(const Duration(seconds: 3));
      expect(c.target, Duration.zero);
      c.cancel();
      position = const Duration(minutes: 59, seconds: 55);
      c.press(TvScanDirection.forward);
      async.elapse(const Duration(seconds: 3));
      expect(c.target, duration);
      c.dispose();
    });
  });

  test('no scan without a known duration', () {
    duration = Duration.zero;
    final c = build();
    expect(c.handleKey(down(LogicalKeyboardKey.arrowLeft), chromeHidden: true), isFalse);
    expect(c.handleKey(repeat(LogicalKeyboardKey.arrowLeft), chromeHidden: true), isFalse);
    expect(c.scanning, isFalse);
  });

  test('Down with the chrome hidden opens chapters/info; not on the seek bar', () {
    final c = build();
    expect(c.handleKey(down(LogicalKeyboardKey.arrowDown), chromeHidden: false), isFalse);
    expect(chaptersOpened, 0);
    expect(c.handleKey(down(LogicalKeyboardKey.arrowDown), chromeHidden: true), isTrue);
    expect(chaptersOpened, 1);
    expect(c.handleKey(up(LogicalKeyboardKey.arrowDown), chromeHidden: true), isTrue);
  });

  test('Down while scanning cancels the scan and opens chapters/info', () {
    fakeAsync((async) {
      final c = build();
      c.press(TvScanDirection.forward);
      expect(c.handleKey(down(LogicalKeyboardKey.arrowDown), chromeHidden: true), isTrue);
      expect(c.scanning, isFalse);
      expect(commits, isEmpty);
      expect(chaptersOpened, 1);
      c.dispose();
    });
  });

  test('unrelated keys pass through while scanning', () {
    fakeAsync((async) {
      final c = build();
      c.press(TvScanDirection.forward);
      expect(c.handleKey(down(LogicalKeyboardKey.arrowUp), chromeHidden: true), isFalse);
      expect(c.scanning, isTrue);
      c.dispose();
    });
  });
}
