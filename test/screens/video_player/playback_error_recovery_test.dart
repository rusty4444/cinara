import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/mpv/models.dart';
import 'package:plezy/screens/video_player/playback_error_recovery.dart';

void main() {
  group('classifyPlayerFailureKind', () {
    PlaybackFailureKind classify(
      String message, {
      bool midStream = false,
      String? log,
      String? cause,
      bool fault = false,
    }) => classifyPlayerFailureKind(
      message: message,
      lastLogError: log,
      cause: cause,
      midStream: midStream,
      transportFaultSeen: fault,
    );

    test('reads the Tizen native player codec messages', () {
      expect(
        classify('PlatformException(Media Player error, Not supported video codec but audio can be played)'),
        PlaybackFailureKind.unsupportedVideoCodec,
      );
      expect(
        classify('PlatformException(Media Player error, Not supported audio codec but video can be played)'),
        PlaybackFailureKind.unsupportedAudioCodec,
      );
      expect(classify('Failed to open media: Not supported file'), PlaybackFailureKind.unsupportedContainer);
    });

    test('reads mpv/ffmpeg decode failures', () {
      expect(
        classify('error', log: 'Invalid data found when processing input'),
        PlaybackFailureKind.unsupportedContainer,
      );
      expect(classify('Could not open codec'), PlaybackFailureKind.unsupportedFormat);
      expect(classify('vo failed', cause: PlayerError.streamInitFailed), PlaybackFailureKind.unsupportedFormat);
    });

    test('a connection failure mid-stream is a lost connection', () {
      expect(classify('Connection failed', midStream: true), PlaybackFailureKind.connectionLost);
      expect(classify('tcp: Connection reset by peer', midStream: true), PlaybackFailureKind.connectionLost);
    });

    test('a connection failure before the first frame keeps the generic path', () {
      expect(classify('Connection failed'), PlaybackFailureKind.other);
    });

    test('a silent mid-stream failure after a transport fault is a lost connection', () {
      expect(classify('end of file', midStream: true, fault: true), PlaybackFailureKind.connectionLost);
      expect(classify('end of file', midStream: true), PlaybackFailureKind.other);
    });

    test('a decode refusal outranks network wording', () {
      expect(
        classify('unsupported video codec on network stream', midStream: true),
        PlaybackFailureKind.unsupportedVideoCodec,
      );
    });

    test('device and core faults are never reclassified', () {
      expect(classify('codec', cause: PlayerError.audioOutputFailed), PlaybackFailureKind.other);
      expect(classify('connection', cause: PlayerError.playerInitFailed, midStream: true), PlaybackFailureKind.other);
    });
  });

  group('offersTryTranscoding', () {
    bool offers({
      bool enabled = true,
      bool isLive = false,
      bool isOffline = false,
      bool serverSupportsTranscoding = true,
      bool alreadyTranscoding = false,
      bool alreadyTried = false,
      PlaybackFailureKind kind = PlaybackFailureKind.unsupportedVideoCodec,
      String? cause,
    }) => offersTryTranscoding(
      enabled: enabled,
      isLive: isLive,
      isOffline: isOffline,
      serverSupportsTranscoding: serverSupportsTranscoding,
      alreadyTranscoding: alreadyTranscoding,
      alreadyTried: alreadyTried,
      kind: kind,
      cause: cause,
    );

    test('offers for a direct-play decode failure', () {
      expect(offers(), isTrue);
      expect(offers(kind: PlaybackFailureKind.other), isTrue);
    });

    test('respects the setting', () => expect(offers(enabled: false), isFalse));

    test('never for live, offline, non-transcoding servers or a transcode', () {
      expect(offers(isLive: true), isFalse);
      expect(offers(isOffline: true), isFalse);
      expect(offers(serverSupportsTranscoding: false), isFalse);
      expect(offers(alreadyTranscoding: true), isFalse);
    });

    test('only once per item', () => expect(offers(alreadyTried: true), isFalse));

    test('never for a lost connection or a device fault', () {
      expect(offers(kind: PlaybackFailureKind.connectionLost), isFalse);
      expect(offers(cause: PlayerError.audioOutputFailed), isFalse);
      expect(offers(cause: PlayerError.playerInitFailed), isFalse);
    });
  });

  group('tryTranscodeRequest', () {
    test('Plex forces a transcode at the same preset', () {
      final r = tryTranscodeRequest(current: TranscodeQualityPreset.original, isPlex: true);
      expect(r.preset, TranscodeQualityPreset.original);
      expect(r.forceTranscode, isTrue);
    });

    test('Jellyfin steps Original down to a capped preset', () {
      final r = tryTranscodeRequest(current: TranscodeQualityPreset.original, isPlex: false);
      expect(r.preset.isOriginal, isFalse);
      expect(r.forceTranscode, isFalse);
      final capped = tryTranscodeRequest(current: TranscodeQualityPreset.p720_4mbps, isPlex: false);
      expect(capped.preset, TranscodeQualityPreset.p720_4mbps);
    });
  });

  group('playbackFailureHeadline', () {
    test('names the codec or container when known', () {
      expect(
        playbackFailureHeadline(PlaybackFailureKind.unsupportedVideoCodec, videoCodec: 'hevc'),
        "This device can't decode the video in this file (HEVC).",
      );
      expect(
        playbackFailureHeadline(PlaybackFailureKind.unsupportedAudioCodec, audioCodec: 'truehd'),
        "This device can't decode the audio in this file (TrueHD).",
      );
      expect(
        playbackFailureHeadline(PlaybackFailureKind.unsupportedContainer, container: 'avi'),
        "This device can't open this file's AVI container.",
      );
      expect(
        playbackFailureHeadline(
          PlaybackFailureKind.unsupportedFormat,
          videoCodec: 'vc1',
          audioCodec: 'dca',
          container: 'mkv',
        ),
        "This file can't be played on this device (VC-1 / DTS · MKV).",
      );
    });

    test('falls back to generic copy when the metadata is silent', () {
      expect(
        playbackFailureHeadline(PlaybackFailureKind.unsupportedVideoCodec),
        "This file can't be played on this device.",
      );
    });

    test('keeps the existing copy for other failures', () {
      expect(playbackFailureHeadline(PlaybackFailureKind.other, videoCodec: 'hevc'), isNull);
      expect(playbackFailureHeadline(PlaybackFailureKind.connectionLost), isNull);
    });
  });
}
