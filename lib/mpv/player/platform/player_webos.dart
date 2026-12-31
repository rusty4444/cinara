import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient, HttpException;

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart' as vp;
import 'package:video_player_webos/video_player_webos.dart' show VideoPlayerWebOs;

import '../../../media/playback_rate.dart';
import '../../../models/audio_channel_limit.dart';
import '../../../utils/app_logger.dart';
import '../../../services/settings_service.dart';
import '../../models.dart';
import '../../subtitle_cues.dart';
import '../../tizen_subtitle_style.dart';
import '../audio_rendering_mode.dart';
import '../player.dart';
import '../player_state.dart';
import '../player_stream_controllers.dart';
import '../player_streams.dart';

/// Calls a track or subtitle function of LG's media library.
typedef WebosPlatformControl = Future<bool> Function(int playerId, String action, {String text, int number});

typedef WebosVideoControllerFactory = vp.VideoPlayerController Function(Uri uri, {vp.VideoFormat? formatHint});

/// LG webOS TV backend on LG's `video_player_webos` (the webOS media
/// pipeline drawing on a hardware video plane under a transparent Flutter
/// surface; the app's appinfo.json must set `transparent: true`).
///
/// Modelled on PlayerTizen: libmpv is not available on webOS, so the
/// mpv-shaped [Player] contract is mapped onto the standard `video_player`
/// controller. Differences from Tizen:
///
/// * `video_player_webos` does not send HTTP headers, so the server auth
///   headers are moved into the query string (Plex `X-Plex-Token`, Jellyfin
///   and Emby `api_key`). The query is never logged.
/// * Tracks come from the pipeline's `sourceInfo` event, which the vendored
///   plugin forwards. It lists only what the TV can decode: a DTS or TrueHD
///   track is missing from it (see `TvAudioSupport`).
/// * Subtitles inside the file are drawn by the TV. Separate subtitle files
///   are downloaded and drawn by Cinara in the user's subtitle style.
/// * `setVolume` is unsupported on webOS (system volume only), so it is a
///   no-op here rather than a thrown error.
class PlayerWebos with PlayerStreamControllersMixin implements Player {
  PlayerWebos({
    this.audioOnly = false,
    @visibleForTesting WebosVideoControllerFactory? controllerFactory,
    @visibleForTesting Stream<(int, String)>? platformEvents,
    @visibleForTesting WebosPlatformControl? control,
    @visibleForTesting Future<String> Function(Uri uri)? fetchText,
  }) : _controllerFactory = controllerFactory ?? _defaultControllerFactory,
       _control = control ?? VideoPlayerWebOs.control,
       _fetchText = fetchText ?? _download {
    _streams = createStreams();
    _platformSubscription = (platformEvents ?? VideoPlayerWebOs.platformEvents).listen(_onPlatformEvent);
  }

  final WebosPlatformControl _control;
  final Future<String> Function(Uri uri) _fetchText;
  late final StreamSubscription<(int, String)> _platformSubscription;

  /// The latest `sourceInfo` per native player, since it can arrive before
  /// `initialize()` returns.
  final Map<int, Map<String, dynamic>> _sourceInfo = {};
  Completer<void>? _sourceInfoArrived;
  List<SubtitleTrack> _sidecars = const [];
  int _subtitleRequest = 0;

  /// Cues of the selected separate subtitle file; empty when none is shown.
  final ValueNotifier<List<SubtitleCue>> cues = ValueNotifier(const []);

  late final ValueNotifier<TizenSubtitleStyle> subtitleStyle = ValueNotifier(
    TizenSubtitleStyle.fromSettings(SettingsService.instanceOrNull),
  );
  Duration subtitleDelay = Duration.zero;
  bool _nativeSubtitleSizeSet = false;

  static vp.VideoPlayerController _defaultControllerFactory(Uri uri, {vp.VideoFormat? formatHint}) =>
      vp.VideoPlayerController.networkUrl(uri, formatHint: formatHint);

  final WebosVideoControllerFactory _controllerFactory;

  /// Music playback: no video surface, no captions.
  final bool audioOnly;

  late final PlayerStreams _streams;
  PlayerState _state = const PlayerState();
  bool _disposed = false;

  /// The controller for the source currently open, or null between sources.
  /// [Video] listens to this to rebuild the hole widget.
  final ValueNotifier<vp.VideoPlayerController?> controller = ValueNotifier(null);

  /// 0 = fit, 1 = cover, 2 = stretch (same encoding as [setBoxFitMode]).
  final ValueNotifier<int> boxFitMode = ValueNotifier(0);

  /// Extra zoom on top of [boxFitMode].
  final ValueNotifier<double> videoZoom = ValueNotifier(1.0);

  int _sourceId = 0;
  int _openGeneration = 0;
  int? _activeOpenGeneration;
  Duration _timelineOffset = Duration.zero;
  Duration _position = Duration.zero;
  bool _firstFrameSent = false;
  bool _completedSent = false;
  bool _failedSent = false;
  bool _seekingFromEnd = false;

  /// A seek or play/pause the screen asked for before the controller
  /// finished initialising. Calling into an uninitialised native player
  /// throws (seek) or is dropped (play/pause), so these are replayed once
  /// [open] has initialised the source.
  Duration? _pendingSeek;
  bool? _pendingPlay;
  double _volume = 100.0;
  double _rate = 1.0;
  Duration _lastNativePosition = Duration.zero;
  bool _lastNativeBuffering = false;

  @override
  PlayerState get state => _state;

  @override
  PlayerStreams get streams => _streams;

  @override
  Duration get currentPosition => _position;

  @override
  Duration? get outgoingSourcePosition => null;

  @override
  Duration get timelineOffset => _timelineOffset;

  @override
  bool get audioPassthroughActive => false;

  @override
  String get playerType => 'webos';

  @override
  bool get supportsSecondarySubtitles => false;

  @override
  bool get detectsFpsAfterRender => false;

  @override
  bool get needsDecoderRefreshAfterDisplaySwitch => false;

  @override
  bool get providesNativeStats => true;

  @override
  bool get disposed => _disposed;

  // ---------------------------------------------------------------------------
  // Source lifecycle
  // ---------------------------------------------------------------------------

  @override
  Future<void> open(
    Media media, {
    bool play = true,
    bool isLive = false,
    List<SubtitleTrack>? externalSubtitles,
    Duration? timelineDuration,
    Duration timelineOffset = Duration.zero,
  }) async {
    if (_disposed) return;
    final generation = ++_openGeneration;
    final sourceId = ++_sourceId;
    _activeOpenGeneration = generation;
    _pendingSeek = null;
    _pendingPlay = null;
    await _releaseController();
    // A second open() that started while this one awaited the release owns
    // the player now; carrying on would orphan its controller.
    if (generation != _openGeneration || _disposed) return;

    _timelineOffset = timelineOffset;
    _firstFrameSent = false;
    _completedSent = false;
    _failedSent = false;
    _position = media.start ?? timelineOffset;
    _update(
      _state.copyWith(
        playing: false,
        completed: false,
        buffering: true,
        position: _position,
        duration: timelineDuration ?? Duration.zero,
        seekable: !isLive,
        tracks: const Tracks(),
        track: const TrackSelection(),
        hasRenderedFrame: false,
      ),
    );
    _lastNativePosition = Duration.zero;
    _lastNativeBuffering = false;
    _add(bufferingController, true);
    _add(fileStartedController, null);
    _add(sourceStartedController, PlayerSourceStarted(sourceId));
    if (media.start != null) _add(playheadJumpController, media.start);

    _subtitleRequest++;
    cues.value = const [];
    _sidecars = [
      for (final s in externalSubtitles ?? const <SubtitleTrack>[])
        if (_isTextFile(s)) s,
    ];

    final uri = media.uri;
    appLogger.i(
      'WebosPlayer: open ${_describe(uri)} start=${media.start} offset=$timelineOffset play=$play '
      'headers=${media.headers?.keys.toList()}',
    );
    final c = _controllerFactory(withAuthQuery(uri, media.headers), formatHint: _formatHintFor(uri));
    controller.value = c;
    c.addListener(() => _onControllerValue(c, generation, sourceId));

    try {
      await c.initialize();
    } catch (e, st) {
      if (generation != _openGeneration || _disposed) return;
      appLogger.e('WebosPlayer: failed to open media', error: _redact('$e'), stackTrace: st);
      _failSource(sourceId, 'Failed to open media: $e');
      // Free the native player now; it holds the hardware decoder.
      await _releaseController();
      if (_activeOpenGeneration == generation) _activeOpenGeneration = null;
      return;
    }
    if (generation != _openGeneration || _disposed) {
      if (identical(controller.value, c)) {
        controller.value = null;
        unawaited(c.dispose());
      }
      return;
    }

    final nativeDuration = c.value.duration;
    appLogger.i('WebosPlayer: initialised duration=$nativeDuration size=${c.value.size}');
    _update(_state.copyWith(duration: timelineDuration ?? nativeDuration + timelineOffset, buffering: false));
    _add(bufferingController, false);
    _add(durationController, _state.duration);
    _add(seekableController, _state.seekable);

    await _refreshTracks(c);
    if (generation != _openGeneration || _disposed) {
      if (identical(controller.value, c)) {
        controller.value = null;
        unawaited(c.dispose());
      }
      return;
    }
    _add(primaryMediaReadyController, null);
    _add(fileLoadedController, null);

    final pendingSeek = _pendingSeek;
    _pendingSeek = null;
    final start = pendingSeek ?? media.start;
    if (start != null && start > timelineOffset) {
      try {
        await c.seekTo(start - timelineOffset);
      } catch (e) {
        _log(PlayerLogLevel.warn, 'Initial seek failed: $e');
      }
    }
    if (_rate != 1.0) await c.setPlaybackSpeed(_rate);

    final shouldPlay = _pendingPlay ?? play;
    _pendingPlay = null;
    if (generation != _openGeneration || _disposed) return;
    _activeOpenGeneration = null;
    if (shouldPlay) {
      await c.play();
    } else {
      // A paused open still has its first frame prepared; report readiness so
      // the startup gate does not wait for a play that the screen holds back.
      _markFirstFrame(sourceId);
    }
  }

  vp.VideoFormat? _formatHintFor(String uri) {
    final path = Uri.tryParse(uri)?.path.toLowerCase() ?? '';
    if (path.endsWith('.m3u8')) return vp.VideoFormat.hls;
    if (path.endsWith('.mpd')) return vp.VideoFormat.dash;
    return null;
  }

  /// `video_player_webos` ignores HTTP headers, so carry the server token in
  /// the query instead. Plex accepts `X-Plex-Token`; Jellyfin and Emby accept
  /// `api_key`. Other headers (client identification) are dropped.
  @visibleForTesting
  static Uri withAuthQuery(String uri, Map<String, String>? headers) {
    final parsed = Uri.parse(uri);
    if (headers == null || headers.isEmpty) return parsed;
    final query = Map<String, String>.of(parsed.queryParameters);
    String? header(String name) {
      for (final e in headers.entries) {
        if (e.key.toLowerCase() == name.toLowerCase()) return e.value;
      }
      return null;
    }

    final plex = header('X-Plex-Token');
    if (plex != null && !query.containsKey('X-Plex-Token')) query['X-Plex-Token'] = plex;
    final embyToken = header('X-Emby-Token') ?? header('X-MediaBrowser-Token');
    final auth = header('Authorization') ?? header('X-Emby-Authorization');
    final fromAuth = auth == null ? null : RegExp(r'Token="([^"]+)"').firstMatch(auth)?.group(1);
    final token = embyToken ?? fromAuth;
    if (token != null && !query.containsKey('api_key') && !query.containsKey('ApiKey')) query['api_key'] = token;
    return query.isEmpty ? parsed : parsed.replace(queryParameters: query);
  }

  void _onControllerValue(vp.VideoPlayerController c, int generation, int sourceId) {
    if (_disposed || generation != _openGeneration || controller.value != c) return;
    final v = c.value;

    if (v.hasError) {
      _failSource(sourceId, v.errorDescription ?? 'Playback error');
      return;
    }
    if (!v.isInitialized) return;

    // Diff against the state before this event: _markFirstFrame below also
    // updates _state, and diffing against that hid the buffering=false edge,
    // leaving the screen's spinner up until the next seek.
    final prev = _state;
    final position = v.position + _timelineOffset;
    // The native player raises bufferingStart at <=5% but only clears it on an
    // exact 100% report, which a direct-play HTTP stream may never send, so the
    // flag can stay set while the picture plays. Treat an advancing playhead
    // as proof that playback is not stalled.
    final advancing = v.isPlaying && v.position > _lastNativePosition;
    _lastNativePosition = v.position;
    final buffering = v.isBuffering && !advancing;
    if (v.isBuffering != _lastNativeBuffering) {
      _lastNativeBuffering = v.isBuffering;
      appLogger.i('WebosPlayer: native buffering=${v.isBuffering} position=${v.position}');
    }
    var next = _state.copyWith(
      playing: v.isPlaying,
      buffering: buffering,
      position: position,
      buffer: (v.buffered.isEmpty ? v.position : v.buffered.last.end) + _timelineOffset,
    );

    if (v.isPlaying && !_firstFrameSent && !buffering) {
      _markFirstFrame(sourceId);
      next = next.copyWith(hasRenderedFrame: true);
    }

    if (v.isCompleted && !_completedSent && !_seekingFromEnd) {
      _completedSent = true;
      next = next.copyWith(completed: true, playing: false);
    } else if (!v.isCompleted && _completedSent && v.isPlaying) {
      _completedSent = false;
      next = next.copyWith(completed: false);
    }

    final changedPlaying = next.playing != prev.playing;
    final changedBuffering = next.buffering != prev.buffering;
    final changedCompleted = next.completed != prev.completed;
    final changedPosition = next.position != prev.position;
    _position = position;
    _update(next);

    if (changedPlaying) _add(playingController, next.playing);
    if (changedBuffering) _add(bufferingController, next.buffering);
    if (changedCompleted) _add(completedController, next.completed);
    if (changedPosition) _add(positionController, next.position);
    _add(bufferController, next.buffer);
  }

  void _markFirstFrame(int sourceId) {
    if (_firstFrameSent) return;
    appLogger.i('WebosPlayer: first frame for source $sourceId at $_position');
    _firstFrameSent = true;
    _update(_state.copyWith(hasRenderedFrame: true, buffering: false));
    _add(playbackRestartController, null);
    _add(sourceReadyController, PlayerSourceReady(sourceId: sourceId, position: _position));
  }

  void _failSource(int sourceId, String rawMessage) {
    // The controller value listener fires repeatedly while the error stands;
    // report each source's failure once.
    if (_failedSent) return;
    _failedSent = true;
    final message = _redact(rawMessage);
    appLogger.e('WebosPlayer: source $sourceId failed: $message');
    _log(PlayerLogLevel.error, message);
    _add(errorController, PlayerError(message));
    _add(fileLoadFailedController, null);
    _add(sourceFailedController, PlayerSourceFailed(sourceId));
    _update(_state.copyWith(playing: false, buffering: false));
    _add(playingController, false);
  }

  /// LG draws nothing from a bitmap subtitle file, and Cinara only parses text.
  static bool _isTextFile(SubtitleTrack track) {
    if (track.uri == null) return false;
    final codec = track.codec?.toLowerCase() ?? '';
    return !const ['pgs', 'hdmv', 'dvd', 'vob', 'dvb', 'sup'].any(codec.contains);
  }

  // The plugin's events and controls are keyed by this id.
  // ignore: invalid_use_of_visible_for_testing_member
  static int _playerId(vp.VideoPlayerController c) => c.playerId;

  void _onPlatformEvent((int, String) event) {
    if (_disposed) return;
    final (id, json) = event;
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    final info = decoded['sourceInfo'];
    if (info is! Map<String, dynamic>) return;
    // LG sends an empty placeholder before the real list.
    final program = _program(info);
    if (program == null || (_list(program['videoTrackInfo']).isEmpty && _list(program['audioTrackInfo']).isEmpty)) {
      return;
    }
    final c = controller.value;
    if (c == null) return;
    _sourceInfo[id] = program;
    if (_playerId(c) != id) return;
    final waiting = _sourceInfoArrived;
    if (waiting != null && !waiting.isCompleted) {
      waiting.complete();
    } else if (c.value.isInitialized && _state.tracks.audio.isEmpty && _state.tracks.subtitle.isEmpty) {
      _publishTracks(program);
    }
  }

  static Map<String, dynamic>? _program(Map<String, dynamic> info) {
    final programs = _list(info['programInfo']);
    return programs.isEmpty ? null : programs.first;
  }

  /// LG sends `""` instead of an empty list.
  static List<Map<String, dynamic>> _list(Object? value) =>
      value is List ? value.whereType<Map<String, dynamic>>().toList() : const [];

  Future<void> _refreshTracks(vp.VideoPlayerController c) async {
    final id = _playerId(c);
    if (!_sourceInfo.containsKey(id)) {
      final arrived = _sourceInfoArrived = Completer<void>();
      await arrived.future.timeout(const Duration(seconds: 1), onTimeout: () {});
      if (identical(_sourceInfoArrived, arrived)) _sourceInfoArrived = null;
    }
    if (_disposed || !identical(controller.value, c)) return;
    _publishTracks(_sourceInfo[id]);
    _sourceInfo.removeWhere((key, _) => key != id);
  }

  void _publishTracks(Map<String, dynamic>? program) {
    final audio = _list(program?['audioTrackInfo']);
    final text = _list(program?['subtitleTrackInfo']);
    final tracks = Tracks(
      audio: [
        for (final (i, t) in audio.indexed)
          AudioTrack(
            id: '$i',
            language: _language(t['language']),
            codec: _string(t['codec']),
            channels: _positive(t['channels']),
          ),
      ],
      subtitle: [
        for (final (i, t) in text.indexed)
          SubtitleTrack(id: '${t['trackNum'] ?? i}', language: _language(t['language'])),
        ..._sidecars,
      ],
    );
    appLogger.i(
      'WebosPlayer: tracks audio=${tracks.audio.map((t) => '${t.id}:${t.language}:${t.codec}').toList()} '
      'text=${tracks.subtitle.map((t) => t.isExternal ? 'file:${t.language}' : '${t.id}:${t.language}').toList()}',
    );
    // LG starts on the first audio track and draws no subtitles until told.
    final selection = TrackSelection(audio: tracks.audio.firstOrNull, subtitle: SubtitleTrack.off);
    _update(_state.copyWith(tracks: tracks, track: selection));
    _add(tracksController, tracks);
    _add(trackController, selection);
  }

  static String? _string(Object? value) => value is String && value.trim().isNotEmpty ? value.trim() : null;

  static String? _language(Object? value) {
    final language = _string(value);
    return language == 'und' ? null : language;
  }

  static int? _positive(Object? value) => value is num && value > 0 ? value.toInt() : null;

  static Future<String> _download(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final response = await (await client.getUrl(uri)).close();
      if (response.statusCode != 200) throw HttpException('status ${response.statusCode}');
      final bytes = await response.expand((b) => b).toList();
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }

  /// The TV draws subtitles inside the file itself and offers five sizes. Its
  /// own default is left alone until the user changes Cinara's size setting.
  Future<void> _applyNativeSubtitleSize() async {
    final percent = TizenSubtitleStyle.fontSizeToPercent(subtitleStyle.value.fontSize);
    if (percent == 100 && !_nativeSubtitleSizeSet) return;
    _nativeSubtitleSizeSet = true;
    final size = percent < 75 ? 0 : (percent < 95 ? 1 : (percent <= 120 ? 2 : (percent <= 160 ? 3 : 4)));
    await _callPlatform('subtitleFontSize', number: size);
  }

  Future<bool> _callPlatform(String action, {String text = '', int number = 0}) async {
    final c = controller.value;
    if (c == null || !c.value.isInitialized) return false;
    try {
      return await _control(_playerId(c), action, text: text, number: number);
    } catch (e) {
      _log(PlayerLogLevel.warn, '$action failed: $e');
      return false;
    }
  }

  /// Scheme, host and path only: never the query, which carries tokens.
  static String _describe(String uri) {
    final u = Uri.tryParse(uri);
    if (u == null) return '<unparseable uri>';
    return '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}${u.path}';
  }

  /// Native error strings can echo the media URL, whose query carries the
  /// server token; strip queries before the text reaches logs or the UI.
  static String _redact(String text) => text.replaceAll(RegExp(r'''\?[^\s'"]*'''), '?<redacted>');

  Future<void> _releaseController() async {
    final old = controller.value;
    controller.value = null;
    if (old != null) {
      try {
        await old.dispose();
      } catch (e) {
        _log(PlayerLogLevel.warn, 'Dispose failed: $e');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Transport
  // ---------------------------------------------------------------------------

  @override
  Future<void> play() async {
    final c = controller.value;
    if (c == null) {
      if (_activeOpenGeneration == _openGeneration && !_disposed) {
        _pendingPlay = true;
      }
      return;
    }
    if (!c.value.isInitialized) {
      _pendingPlay = true;
      return;
    }
    if (_state.completed) {
      await c.seekTo(Duration.zero);
    }
    await c.play();
  }

  @override
  Future<void> pause() async {
    final c = controller.value;
    if (c == null) {
      if (_activeOpenGeneration == _openGeneration && !_disposed) {
        _pendingPlay = false;
      }
      return;
    }
    if (!c.value.isInitialized) {
      _pendingPlay = false;
      return;
    }
    await c.pause();
  }

  @override
  Future<void> playOrPause() async => _state.playing ? pause() : play();

  @override
  Future<void> stop() async {
    _openGeneration++;
    _activeOpenGeneration = null;
    await _releaseController();
    _update(_state.copyWith(playing: false, buffering: false, position: Duration.zero));
    _add(playingController, false);
  }

  @override
  Future<void> seek(Duration position) async {
    final c = controller.value;
    if (c == null && (_activeOpenGeneration != _openGeneration || _disposed)) return;
    var target = position - _timelineOffset;
    if (target < Duration.zero) target = Duration.zero;
    _add(playheadJumpController, position);
    _position = position;
    final wasCompleted = _state.completed;
    _update(_state.copyWith(position: position, completed: false));
    _add(positionController, position);
    if (wasCompleted) {
      // Seeking back from the end un-ends the item; without this the
      // completed stream stays true and the screen keeps its end state.
      _completedSent = false;
      _add(completedController, false);
    }
    if (c == null || !c.value.isInitialized) {
      _pendingSeek = position;
      return;
    }
    // The native value keeps isCompleted=true until the seek lands; a value
    // event in between must not re-latch the end just cleared above.
    if (wasCompleted) _seekingFromEnd = true;
    try {
      await c.seekTo(target);
    } catch (e) {
      _log(PlayerLogLevel.warn, 'Seek failed: $e');
      return;
    } finally {
      if (wasCompleted) _seekingFromEnd = false;
    }
    // mpv emits playback-restart after every seek; listeners use it to clear
    // stall/recovery state.
    _add(playbackRestartController, null);
  }

  @override
  Future<void> setNext(Media? media) async {}

  @override
  Future<void> selectAudioTrack(AudioTrack track) async {
    final index = int.tryParse(track.id);
    if (index == null || _state.track.audio?.id == track.id) return;
    if (!await _callPlatform('selectTrack', text: 'audio', number: index)) return;
    final selection = _state.track.copyWith(audio: track);
    _update(_state.copyWith(track: selection));
    _add(trackController, selection);
  }

  @override
  Future<void> selectSubtitleTrack(SubtitleTrack track) async {
    final request = ++_subtitleRequest;
    final index = track.isExternal ? null : int.tryParse(track.id);
    cues.value = const [];
    if (index != null) {
      // Measured on webOS 26: the type is "text" ("subtitle" is accepted and
      // ignored), and a choice made while subtitles are hidden after having
      // been shown is lost, so show them first.
      if (!await _callPlatform('subtitleEnable', number: 1)) return;
      await _callPlatform('selectTrack', text: 'text', number: index);
      await _applyNativeSubtitleSize();
    } else {
      await _callPlatform('subtitleEnable');
    }
    if (request != _subtitleRequest || _disposed) return;
    final sel = _state.track.copyWith(subtitle: track);
    _update(_state.copyWith(track: sel));
    _add(trackController, sel);

    final uri = track.isExternal ? Uri.tryParse(track.uri ?? '') : null;
    if (uri == null) return;
    try {
      final parsed = parseSubtitleCues(await _fetchText(uri));
      if (request != _subtitleRequest || _disposed) return;
      appLogger.i('WebosPlayer: loaded ${parsed.length} subtitle cues');
      cues.value = parsed;
    } catch (e) {
      appLogger.w('WebosPlayer: could not load the subtitle file', error: _redact('$e'));
    }
  }

  @override
  Future<void> selectSecondarySubtitleTrack(SubtitleTrack track) async {}

  @override
  Future<void> setVolume(double volume) async {
    // webOS has system volume only; the plugin throws `unsupported`.
    _volume = volume.clamp(0.0, 100.0);
    _update(_state.copyWith(volume: _volume));
    _add(volumeController, _volume);
  }

  @override
  Future<void> setRate(double rate) async {
    _rate = rate.clamp(minimumPlaybackRate, maximumPlaybackRate);
    await controller.value?.setPlaybackSpeed(_rate);
    _update(_state.copyWith(rate: _rate));
    _add(rateController, _rate);
  }

  @override
  Future<void> setAudioDevice(AudioDevice device) async {}

  // ---------------------------------------------------------------------------
  // mpv compatibility surface
  // ---------------------------------------------------------------------------

  @override
  Future<void> setProperty(String name, String value) async {
    if (name != 'sub-delay') return;
    subtitleDelay = Duration(milliseconds: ((double.tryParse(value) ?? 0) * 1000).round());
    await _callPlatform('subtitleSync', number: subtitleDelay.inMilliseconds);
  }

  @override
  Future<String?> getProperty(String name) async {
    final v = controller.value?.value;
    switch (name) {
      case 'time-pos':
        return (_position.inMilliseconds / 1000.0).toString();
      case 'pause':
        return _state.playing ? 'no' : 'yes';
      case 'duration':
        return (_state.duration.inMilliseconds / 1000.0).toString();
      case 'width':
      case 'dwidth':
      case 'video-params/w':
        return v == null || v.size.width == 0 ? null : v.size.width.round().toString();
      case 'height':
      case 'dheight':
      case 'video-params/h':
        return v == null || v.size.height == 0 ? null : v.size.height.round().toString();
      case 'mute':
        return _volume == 0 ? 'yes' : 'no';
      case 'hwdec-current':
        return 'webos';
      default:
        return null;
    }
  }

  @override
  Future<void> setLogLevel(String level) async {}

  @override
  Future<void> command(List<String> args) async {}

  @override
  Future<void> awaitDisplayModeSwitch({int extraDelayMs = 0}) async {}

  @override
  VideoDecoderHold? holdVideoDecoderAtPreload() => null;

  @override
  Future<void> configureSubtitleFonts() async {}

  @override
  Future<void> setAudioPassthrough(bool enabled) async {}

  @override
  Future<AudioRenderingMode?> getAudioRenderingMode() async => null;

  @override
  Future<void> setAudioNormalization(bool enabled) async {}

  @override
  Future<void> setAudioChannelLimit(
    AudioChannelLimit limit, {
    required int centerBoostDb,
    required bool normalize,
  }) async {}

  @override
  Future<bool> setVisible(bool visible, {bool restoreOnWindowVisible = false}) async => true;

  @override
  Future<void> updateFrame() async {}

  @override
  Future<bool> isHdrOutputSupported() async => true;

  @override
  Future<bool> setVideoFrameRate(
    double fps,
    int durationMs, {
    int extraDelayMs = 0,
    int videoWidth = 0,
    int videoHeight = 0,
    bool matchResolution = false,
  }) async => false;

  @override
  Future<void> clearVideoFrameRate() async {}

  @override
  Future<void> setSubtitleStyle({
    required double fontSize,
    required String textColor,
    required double borderSize,
    required String borderColor,
    required String bgColor,
    required int bgOpacity,
    int subtitlePosition = 100,
    bool bold = false,
    bool italic = false,
    bool anchorToScreen = false,
  }) async {
    subtitleStyle.value = TizenSubtitleStyle(
      fontSize: fontSize,
      textColor: textColor,
      borderSize: borderSize,
      borderColor: borderColor,
      bgColor: bgColor,
      bgOpacity: bgOpacity,
      subtitlePosition: subtitlePosition,
      bold: bold,
      italic: italic,
    );
    final selected = _state.track.subtitle;
    if (selected != null && !selected.isExternal && int.tryParse(selected.id) != null) await _applyNativeSubtitleSize();
  }

  @override
  Future<void> setBoxFitMode(int mode) async => boxFitMode.value = mode;

  @override
  Future<void> setVideoZoom(double scale) async => videoZoom.value = scale;

  @override
  Future<Map<String, dynamic>> getStats() async {
    final c = controller.value;
    if (c == null) return const {};
    final v = c.value;
    final stats = <String, dynamic>{
      'playerType': playerType,
      if (v.size.width > 0) 'videoWidth': v.size.width.round(),
      if (v.size.height > 0) 'videoHeight': v.size.height.round(),
    };
    return stats;
  }

  @override
  Future<String> runtimePlayerType() async => playerType;

  @override
  Future<bool> requestAudioFocus() async => true;

  @override
  Future<void> abandonAudioFocus() async {}

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async {
    if (_disposed) return;
    _disposed = true;
    _openGeneration++;
    _activeOpenGeneration = null;
    await _releaseController();
    controller.dispose();
    boxFitMode.dispose();
    videoZoom.dispose();
    await _platformSubscription.cancel();
    cues.dispose();
    subtitleStyle.dispose();
    await closeStreamControllers();
  }

  // ---------------------------------------------------------------------------

  void _update(PlayerState next) => _state = next;

  void _add<T>(StreamController<T> sc, T value) {
    if (!sc.isClosed) sc.add(value);
  }

  void _log(PlayerLogLevel level, String text) {
    _add(logController, PlayerLog(level: level, prefix: 'webos', text: text));
  }
}
