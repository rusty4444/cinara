import 'dart:async';

import 'package:flutter/foundation.dart';

import '../mpv/models.dart';
import '../mpv/player/player.dart';
import '../utils/app_logger.dart';
import 'trailer_player_screen.dart' show bestVariantUrl;

/// Muted (by default) trailer preview for the Watchlist's Movie Trailers row
/// (upstream #2680): after a tile keeps focus for [dwell], its trailer plays
/// in the spotlight behind the description.
///
/// At most one preview [Player] exists at a time and each one is disposed
/// when the preview stops; a new one is only built once the previous
/// disposal has finished, because Tizen allows one native video player.
/// [canStart] is asked again at every asynchronous step, so a full player
/// opening mid-start cancels the preview.
class WatchlistTrailerPreviewController extends ChangeNotifier {
  WatchlistTrailerPreviewController({
    required this.canStart,
    required this.isMuted,
    Player Function()? playerFactory,
    Future<String> Function(String url)? resolveUrl,
    this.dwell = const Duration(seconds: 2),
  }) : _playerFactory = playerFactory ?? Player.new,
       _resolveUrl = resolveUrl ?? bestVariantUrl;

  /// Whether a preview may start now (setting on, Watchlist visible and on
  /// top, app in the foreground, no other video player alive).
  final bool Function() canStart;
  final bool Function() isMuted;
  final Duration dwell;
  final Player Function() _playerFactory;
  final Future<String> Function(String url) _resolveUrl;

  final ValueNotifier<bool> _ready = ValueNotifier<bool>(false);
  final List<StreamSubscription<Object?>> _subs = [];
  Timer? _dwellTimer;
  Player? _player;
  String? _targetId;
  int _generation = 0;
  Future<void>? _disposing;
  bool _disposed = false;

  /// The preview player, or null when no preview is running.
  Player? get player => _player;

  /// True once the preview has drawn its first frame; the backdrop artwork
  /// stays up until then.
  ValueListenable<bool> get ready => _ready;

  /// The item whose trailer is pending or playing.
  String? get targetId => _targetId;

  /// Focus moved to item [id] ([url] is its trailer). Null [id] or [url]
  /// (a tile outside the trailers row, or one without a trailer) stops any
  /// preview. Refocusing the item already pending or playing is a no-op.
  void focus(String? id, String? url) {
    if (_disposed) return;
    if (id != null && id == _targetId && (_dwellTimer != null || _player != null)) return;
    if (_targetId != null || _player != null) unawaited(stop(reason: 'focus moved'));
    if (id == null || url == null || !canStart()) return;
    _targetId = id;
    final generation = _generation;
    _dwellTimer = Timer(dwell, () {
      _dwellTimer = null;
      if (generation == _generation) unawaited(_start(id, url, generation));
    });
  }

  Future<void> _start(String id, String url, int generation) async {
    bool current() => !_disposed && generation == _generation && canStart();
    if (!current()) {
      appLogger.i('TrailerPreview: not starting $id (not allowed now)');
      return;
    }
    // One native player at a time: wait out the previous preview's release.
    final previous = _disposing;
    if (previous != null) await previous;
    if (!current()) return;
    final resolved = await _resolveUrl(url);
    if (!current()) return;

    final muted = isMuted();
    appLogger.i('TrailerPreview: starting $id (muted=$muted)');
    final player = _playerFactory();
    _player = player;
    _ready.value = false;
    notifyListeners();
    _subs
      ..add(
        player.streams.playbackRestart.listen((_) {
          if (_player != player || _ready.value) return;
          appLogger.i('TrailerPreview: first frame for $id');
          _ready.value = true;
        }),
      )
      ..add(
        player.streams.completed.listen((done) {
          if (done && _player == player) unawaited(stop(reason: 'trailer ended'));
        }),
      )
      ..add(
        player.streams.error.listen((error) {
          appLogger.w('TrailerPreview: playback error for $id: $error');
          if (_player == player) unawaited(stop(reason: 'playback error'));
        }),
      );
    try {
      await player.setVolume(muted ? 0 : 100);
      await player.setBoxFitMode(1); // cover, like the backdrop it replaces
      if (_player != player) return;
      await player.open(Media(resolved));
    } catch (e) {
      appLogger.w('TrailerPreview: open failed for $id: $e');
      if (_player == player) await stop(reason: 'open failed');
    }
  }

  /// Applies a changed mute setting to a running preview.
  Future<void> applyMuted() async => _player?.setVolume(isMuted() ? 0 : 100);

  /// Stops any pending or running preview and disposes its player.
  Future<void> stop({required String reason}) async {
    _generation++;
    _dwellTimer?.cancel();
    _dwellTimer = null;
    final hadPreview = _targetId != null || _player != null;
    _targetId = null;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    final player = _player;
    _player = null;
    if (!_disposed) {
      _ready.value = false;
      if (player != null) notifyListeners();
    }
    if (hadPreview) appLogger.i('TrailerPreview: stopped ($reason)');
    if (player == null) {
      final pending = _disposing;
      if (pending != null) await pending;
      return;
    }
    final disposal = player.dispose().catchError((Object e) {
      appLogger.d('TrailerPreview: dispose failed: $e');
    });
    _disposing = disposal;
    try {
      await disposal;
    } finally {
      if (identical(_disposing, disposal)) _disposing = null;
    }
  }

  @override
  void dispose() {
    // Disposed first so stop() does not notify listeners being torn down.
    _disposed = true;
    unawaited(stop(reason: 'disposed'));
    _ready.dispose();
    super.dispose();
  }
}
