import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/tv_audio_support.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/mpv/player/platform/player_webos.dart';
import 'package:plezy/mpv/subtitle_cues.dart';
import 'package:video_player/video_player.dart' as vp;

class _FakeController extends vp.VideoPlayerController {
  _FakeController(super.url, this.onInitialize) : super.networkUrl();
  final void Function() onInitialize;

  @override
  int get playerId => 7;

  @override
  Future<void> initialize() async {
    value = value.copyWith(isInitialized: true, duration: const Duration(minutes: 1), size: const Size(1920, 1080));
    onInitialize();
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async => value = value.copyWith(position: position);
}

/// As captured from a 55NANO80ASA (webOS 26) playing a two-audio, two-subtitle MKV.
final _sourceInfo = jsonEncode({
  'sourceInfo': {
    'programInfo': [
      {
        'audioTrackInfo': [
          {'channels': 6, 'language': 'en', 'codec': 'ac3', 'trackId': -1},
          {'channels': 2, 'language': 'fr', 'codec': 'aac', 'trackId': -1},
        ],
        'videoTrackInfo': [
          {'codec': 'H264'},
        ],
        'subtitleTrackInfo': [
          {'trackNum': 0, 'language': 'en', 'type': 'text'},
          {'trackNum': 1, 'language': 'fr', 'type': 'text'},
        ],
      },
    ],
  },
});

void main() {
  late StreamController<(int, String)> events;
  late List<String> calls;
  late PlayerWebos player;

  Future<void> open({String? info, List<SubtitleTrack>? files, Future<String> Function(Uri)? fetch}) async {
    events = StreamController.broadcast(sync: true);
    calls = [];
    player = PlayerWebos(
      controllerFactory: (uri, {formatHint}) => _FakeController(uri, () {
        if (info != null) events.add((7, info));
      }),
      platformEvents: events.stream,
      control: (id, action, {text = '', number = 0}) async {
        calls.add('$action $text $number');
        return true;
      },
      fetchText: fetch,
    );
    await player.open(const Media('http://s/v.mkv'), externalSubtitles: files);
  }

  tearDown(() async {
    await player.dispose();
    await events.close();
  });

  test("lists the TV's own tracks and switches audio by index", () async {
    await open(info: _sourceInfo);
    expect(player.state.tracks.audio.map((t) => '${t.id} ${t.language} ${t.codec} ${t.channels}'), [
      '0 en ac3 6',
      '1 fr aac 2',
    ]);
    expect(player.state.tracks.subtitle.map((t) => '${t.id} ${t.language}'), ['0 en', '1 fr']);
    expect(player.state.track.audio?.id, '0');

    await player.selectAudioTrack(player.state.tracks.audio[1]);
    expect(calls, ['selectTrack audio 1']);
    expect(player.state.track.audio?.id, '1');
  });

  test('subtitles inside the file are switched on and off on the TV', () async {
    await open(info: _sourceInfo);
    await player.selectSubtitleTrack(player.state.tracks.subtitle[1]);
    await player.selectSubtitleTrack(SubtitleTrack.off);
    expect(calls, ['selectTrack subtitle 1', 'subtitleEnable  1', 'subtitleEnable  0']);
    expect(player.state.track.subtitle?.id, 'no');
  });

  test('a subtitle file is downloaded, and a newer choice beats a slow download', () async {
    final slow = Completer<String>();
    final file = SubtitleTrack.uri('http://s/a.srt', language: 'eng', codec: 'srt');
    await open(info: _sourceInfo, files: [file], fetch: (_) => slow.future);
    expect(player.state.tracks.subtitle.last.uri, 'http://s/a.srt');

    final selecting = player.selectSubtitleTrack(file);
    await Future<void>.delayed(Duration.zero);
    await player.selectSubtitleTrack(SubtitleTrack.off);
    slow.complete('1\n00:00:01,000 --> 00:00:02,000\nHi\n');
    await selecting;
    expect(player.cues.value, isEmpty);

    await player.selectSubtitleTrack(file);
    expect(player.cues.value.single.text, 'Hi');
  });

  test('no track list from the TV still opens, and a late one is used', () async {
    await open();
    expect(player.state.tracks.audio, isEmpty);
    events.add((7, _sourceInfo));
    expect(player.state.tracks.audio, hasLength(2));
  });

  test('empty lists arrive as empty strings', () async {
    await open(
      info: jsonEncode({
        'sourceInfo': {
          'programInfo': [
            {
              'audioTrackInfo': '',
              'videoTrackInfo': [<String, dynamic>{}],
              'subtitleTrackInfo': '',
            },
          ],
        },
      }),
    );
    expect(player.state.tracks.audio, isEmpty);
  });

  group('cues', () {
    test('SRT, VTT and ASS lose their markup', () {
      final srt = parseSubtitleCues('\uFEFF1\r\n00:01:02,500 --> 00:01:04,000\r\n<i>One</i>\r\nTwo &amp; three\r\n');
      expect(srt.single.text, 'One\nTwo & three');
      expect(srt.single.start, const Duration(minutes: 1, seconds: 2, milliseconds: 500));
      expect(parseSubtitleCues('WEBVTT\n\n00:01.000 --> 00:02.000 line:0\n<c.x>Hi</c>\n').single.text, 'Hi');
      final ass = parseSubtitleCues(
        '[Events]\nDialogue: 0,0:00:01.00,0:00:02.00,D,,0,0,0,,{\\an8}Yes, sir\\NOk\n'
        'Dialogue: 0,0:00:01.00,0:00:02.00,D,,0,0,0,,{\\p1}m 0 0 l 1 1\n',
      );
      expect(ass.single.text, 'Yes, sir\nOk');
    });

    test('overlapping cues stack and the end is exclusive', () {
      const cues = [
        SubtitleCue(Duration(seconds: 1), Duration(seconds: 5), 'a'),
        SubtitleCue(Duration(seconds: 2), Duration(seconds: 3), 'b'),
      ];
      expect(subtitleTextAt(cues, const Duration(seconds: 2)), 'a\nb');
      expect(subtitleTextAt(cues, const Duration(seconds: 3)), 'a');
      expect(subtitleTextAt(cues, const Duration(seconds: 5)), '');
    });
  });

  test('LG plays FLAC but not DTS or TrueHD', () async {
    await open();
    TvAudioSupport.debugLimitedOverride = true;
    TvAudioSupport.flacPlays = true;
    addTearDown(() {
      TvAudioSupport.debugLimitedOverride = null;
      TvAudioSupport.flacPlays = false;
    });
    expect(['flac', 'dca', 'truehd', 'ac3'].map(TvAudioSupport.canDecode), [true, false, false, true]);
  });
}
