import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/screens/watchlist_trailer_preview.dart';

import '../test_helpers/watch_together_fakes.dart';

/// Records what the preview asks of its player; [disposeGate] holds the
/// native release open like a slow Tizen teardown.
class _PreviewPlayer extends FakeSyncPlayer {
  _PreviewPlayer(this.log, this.name);

  final List<String> log;
  final String name;
  Completer<void>? disposeGate;
  final opened = <String>[];
  double? volume;
  int? boxFit;

  @override
  Future<void> open(
    Media media, {
    bool play = true,
    bool isLive = false,
    List<SubtitleTrack>? externalSubtitles,
    Duration? timelineDuration,
    Duration timelineOffset = Duration.zero,
  }) async {
    log.add('$name:open');
    opened.add(media.uri);
  }

  @override
  Future<void> setVolume(double volume) async => this.volume = volume;

  @override
  Future<void> setBoxFitMode(int mode) async => boxFit = mode;

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async {
    log.add('$name:dispose');
    final gate = disposeGate;
    if (gate != null) await gate.future;
    await super.dispose();
    log.add('$name:disposed');
  }
}

void main() {
  const dwell = Duration(seconds: 2);
  late List<String> log;
  late List<_PreviewPlayer> players;
  late bool allowed;
  late bool muted;
  late WatchlistTrailerPreviewController preview;

  setUp(() {
    log = [];
    players = [];
    allowed = true;
    muted = true;
    preview = WatchlistTrailerPreviewController(
      canStart: () => allowed,
      isMuted: () => muted,
      dwell: dwell,
      resolveUrl: (url) async => '$url#best',
      playerFactory: () {
        final p = _PreviewPlayer(log, 'p${players.length + 1}');
        log.add('${p.name}:create');
        players.add(p);
        return p;
      },
    );
  });

  tearDown(() => preview.dispose());

  testWidgets('plays muted, cover-fit, after the tile keeps focus for the dwell', (tester) async {
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(const Duration(milliseconds: 1900));
    expect(players, isEmpty);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(players, hasLength(1));
    expect(preview.player, same(players.single));
    expect(players.single.opened, ['https://trailers/a.m3u8#best']);
    expect(players.single.volume, 0);
    expect(players.single.boxFit, 1);
    expect(preview.ready.value, isFalse);

    players.single.emitPlaybackRestart();
    await tester.pump();
    expect(preview.ready.value, isTrue);
  });

  testWidgets('unmuted when the mute setting is off, and follows later changes', (tester) async {
    muted = false;
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(dwell);
    await tester.pump();
    expect(players.single.volume, 100);

    muted = true;
    await preview.applyMuted();
    expect(players.single.volume, 0);
  });

  testWidgets('moving on before the dwell never builds a player', (tester) async {
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(const Duration(seconds: 1));
    preview.focus('b', 'https://trailers/b.m3u8');
    await tester.pump(const Duration(seconds: 1));
    preview.focus(null, null); // a tile in another row
    await tester.pump(const Duration(seconds: 5));
    expect(players, isEmpty);
  });

  testWidgets('refocusing the playing tile keeps its preview', (tester) async {
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(dwell);
    await tester.pump();
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(dwell);
    expect(players, hasLength(1));
    expect(log, isNot(contains('p1:dispose')));
  });

  testWidgets('one player at a time: the next is built only after the previous is released', (tester) async {
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(dwell);
    await tester.pump();
    final first = players.single..disposeGate = Completer<void>();

    preview.focus('b', 'https://trailers/b.m3u8');
    expect(preview.player, isNull);
    await tester.pump(dwell);
    await tester.pump();
    expect(players, hasLength(1), reason: 'p1 is still releasing its native player');

    first.disposeGate!.complete();
    await tester.pump();
    await tester.pump();
    expect(players, hasLength(2));
    expect(log, ['p1:create', 'p1:open', 'p1:dispose', 'p1:disposed', 'p2:create', 'p2:open']);
  });

  testWidgets('does not start while not allowed (full player open, tab hidden)', (tester) async {
    allowed = false;
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(dwell * 2);
    expect(players, isEmpty);

    allowed = true;
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(const Duration(seconds: 1));
    allowed = false; // e.g. the trailer player opened during the dwell
    await tester.pump(dwell);
    expect(players, isEmpty);
  });

  testWidgets('a full player opening while the URL resolves cancels the start', (tester) async {
    final resolving = Completer<String>();
    final slow = WatchlistTrailerPreviewController(
      canStart: () => allowed,
      isMuted: () => true,
      dwell: dwell,
      resolveUrl: (_) => resolving.future,
      playerFactory: () {
        final p = _PreviewPlayer(log, 'slow');
        players.add(p);
        return p;
      },
    );
    addTearDown(slow.dispose);
    slow.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(dwell);
    allowed = false;
    resolving.complete('https://trailers/a-best.m3u8');
    await tester.pump();
    expect(players, isEmpty);
  });

  testWidgets('stop() disposes the player; an error or the end stops it too', (tester) async {
    preview.focus('a', 'https://trailers/a.m3u8');
    await tester.pump(dwell);
    await tester.pump();
    await preview.stop(reason: 'tab hidden');
    expect(preview.player, isNull);
    expect(players.single.disposed, isTrue);

    preview.focus('b', 'https://trailers/b.m3u8');
    await tester.pump(dwell);
    await tester.pump();
    players.last.emitError(const PlayerError('403'));
    await tester.pump();
    await tester.pump();
    expect(preview.player, isNull);
    expect(players.last.disposed, isTrue);
  });

  testWidgets('a tile without a trailer URL does nothing', (tester) async {
    preview.focus('a', null);
    await tester.pump(dwell * 2);
    expect(players, isEmpty);
    expect(preview.targetId, isNull);
  });
}
