import '../../i18n/strings.g.dart';
import '../../models/transcode_quality_preset.dart';
import '../../mpv/models.dart';

/// What a terminal on-demand playback error most likely means, read from the
/// backend's error text (the Tizen native player's `get_error_message`
/// strings, mpv/ffmpeg log lines) plus where in the stream it happened.
enum PlaybackFailureKind {
  /// The device has no decoder for the video stream.
  unsupportedVideoCodec,

  /// The device has no decoder for the audio stream.
  unsupportedAudioCodec,

  /// The device could not demux the file's container.
  unsupportedContainer,

  /// A decode/format refusal that names neither stream nor container.
  unsupportedFormat,

  /// The server stopped answering (or the network dropped) mid-stream.
  connectionLost,

  /// Anything else: keep the existing generic failure copy.
  other,
}

const _videoCodecHints = ['video codec', 'video decoder', 'unsupported video', 'not supported video'];
const _audioCodecHints = ['audio codec', 'audio decoder', 'unsupported audio', 'not supported audio'];
const _containerHints = [
  'not supported file',
  'unsupported file',
  'not supported format',
  'unsupported format',
  'format not supported',
  'invalid data found',
  'failed to recognize file format',
  'demux',
  'container',
];
const _decodeHints = ['codec', 'decoder', 'decode', 'not supported', 'unsupported'];
const _connectionHints = [
  'connection',
  'network',
  'timed out',
  'timeout',
  'unreachable',
  'refused',
  'reset by peer',
  'could not resolve',
  'failed to resolve',
  'no route to host',
  'host is down',
  'socket',
  'broken pipe',
  'stream ends prematurely',
  'i/o error',
  'io error',
];

bool _containsAny(String haystack, List<String> needles) => needles.any(haystack.contains);

/// Classify a terminal on-demand playback error.
///
/// Decode/format wording wins over connection wording: a refusal that also
/// mentions the network is still a refusal, and retrying it would loop. With
/// no wording either way, an error after the first frame on a stream whose
/// transport already logged a fault ([transportFaultSeen]) counts as a lost
/// connection, since nothing else ends a stream that was playing.
PlaybackFailureKind classifyPlayerFailureKind({
  required String? message,
  String? lastLogError,
  String? cause,
  required bool midStream,
  bool transportFaultSeen = false,
}) {
  // Device/core faults and server verdicts are handled elsewhere.
  if (cause == PlayerError.audioOutputFailed || cause == PlayerError.playerInitFailed) {
    return PlaybackFailureKind.other;
  }
  final text = '${message ?? ''}\n${lastLogError ?? ''}'.toLowerCase();
  if (_containsAny(text, _videoCodecHints)) return PlaybackFailureKind.unsupportedVideoCodec;
  if (_containsAny(text, _audioCodecHints)) return PlaybackFailureKind.unsupportedAudioCodec;
  if (_containsAny(text, _containerHints)) return PlaybackFailureKind.unsupportedContainer;
  if (cause == PlayerError.streamInitFailed || _containsAny(text, _decodeHints)) {
    return PlaybackFailureKind.unsupportedFormat;
  }
  if (_containsAny(text, _connectionHints)) {
    // An open that never played and fails on the network is the server or
    // address being wrong, which the existing failure view (with Retry)
    // already covers; only a stream that was playing reconnects.
    return midStream ? PlaybackFailureKind.connectionLost : PlaybackFailureKind.other;
  }
  if (midStream && transportFaultSeen) return PlaybackFailureKind.connectionLost;
  return PlaybackFailureKind.other;
}

/// Whether the failure view should offer Try transcoding.
///
/// Only for on-demand server playback that is not already a transcode (a
/// transcode that fails is the server's output failing, which another
/// transcode will not fix), on a server that can transcode, once per item,
/// and never for a dropped connection or a device fault.
bool offersTryTranscoding({
  required bool enabled,
  required bool isLive,
  required bool isOffline,
  required bool serverSupportsTranscoding,
  required bool alreadyTranscoding,
  required bool alreadyTried,
  required PlaybackFailureKind kind,
  String? cause,
}) {
  if (!enabled || isLive || isOffline || !serverSupportsTranscoding) return false;
  if (alreadyTranscoding || alreadyTried) return false;
  if (kind == PlaybackFailureKind.connectionLost) return false;
  if (cause == PlayerError.audioOutputFailed || cause == PlayerError.playerInitFailed) return false;
  return true;
}

/// The request Try transcoding reopens with.
///
/// Plex honours `forceTranscode` (direct play withheld, no cap at Original).
/// Jellyfin/Emby decide server-side from the bitrate cap, so an Original
/// request steps down to the highest transcode preset, which asks the
/// server for a capped stream; a capped request already transcodes.
({TranscodeQualityPreset preset, bool forceTranscode}) tryTranscodeRequest({
  required TranscodeQualityPreset current,
  required bool isPlex,
}) {
  if (isPlex) return (preset: current, forceTranscode: true);
  if (current.isOriginal) return (preset: TranscodeQualityPreset.p1080_20mbps, forceTranscode: false);
  return (preset: current, forceTranscode: false);
}

const _codecLabels = {
  'hevc': 'HEVC',
  'h265': 'HEVC',
  'h264': 'H.264',
  'avc': 'H.264',
  'avc1': 'H.264',
  'mpeg2video': 'MPEG-2',
  'mpeg2': 'MPEG-2',
  'mpeg4': 'MPEG-4',
  'vc1': 'VC-1',
  'av1': 'AV1',
  'vp8': 'VP8',
  'vp9': 'VP9',
  'truehd': 'TrueHD',
  'dca': 'DTS',
  'dts': 'DTS',
  'eac3': 'E-AC-3',
  'ac3': 'AC-3',
  'aac': 'AAC',
  'flac': 'FLAC',
  'opus': 'Opus',
  'mp3': 'MP3',
  'pcm': 'PCM',
  'mpegts': 'MPEG-TS',
  'ts': 'MPEG-TS',
  'matroska': 'MKV',
};

/// Display label for a server codec or container id (`hevc` → `HEVC`).
String? formatCodecLabel(String? id) {
  final trimmed = id?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  return _codecLabels[lower] ?? (lower.startsWith('pcm_') ? 'PCM' : trimmed.toUpperCase());
}

/// The viewer-facing headline for a decode/open failure, naming the codec
/// or container when the metadata knows it. Null for [PlaybackFailureKind.other]
/// and [PlaybackFailureKind.connectionLost], which keep their own copy.
String? playbackFailureHeadline(PlaybackFailureKind kind, {String? videoCodec, String? audioCodec, String? container}) {
  final video = formatCodecLabel(videoCodec);
  final audio = formatCodecLabel(audioCodec);
  final box = formatCodecLabel(container);
  String? format() {
    final streams = [?video, ?audio].join(' / ');
    if (streams.isEmpty) return box;
    return box == null ? streams : '$streams · $box';
  }

  switch (kind) {
    case PlaybackFailureKind.unsupportedVideoCodec:
      return video == null ? t.playerRecovery.unsupportedFile : t.playerRecovery.unsupportedVideoCodec(codec: video);
    case PlaybackFailureKind.unsupportedAudioCodec:
      return audio == null ? t.playerRecovery.unsupportedFile : t.playerRecovery.unsupportedAudioCodec(codec: audio);
    case PlaybackFailureKind.unsupportedContainer:
      return box == null ? t.playerRecovery.unsupportedFile : t.playerRecovery.unsupportedContainer(container: box);
    case PlaybackFailureKind.unsupportedFormat:
      final f = format();
      return f == null ? t.playerRecovery.unsupportedFile : t.playerRecovery.unsupportedFileWithFormat(format: f);
    case PlaybackFailureKind.connectionLost:
    case PlaybackFailureKind.other:
      return null;
  }
}
