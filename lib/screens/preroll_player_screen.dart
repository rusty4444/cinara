import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n/strings.g.dart';
import '../mpv/models.dart';
import '../mpv/player/player.dart';
import '../mpv/video.dart';
import '../services/playback_coordinator.dart';
import '../services/plex_cinema_extras.dart';
import '../utils/app_logger.dart';

/// Plays a movie's cinema extras — trailers and the Plex server's pre-roll —
/// one after another before the movie itself (#970).
///
/// Deliberately not the server video player: an extra has no progress,
/// tracks or watched state to report, so nothing here talks to the server.
/// A focused Skip button moves to the next extra (OK/Enter), Skip all and
/// Back go straight to the movie. The route pops once every extra has
/// played; the caller then starts the movie.
class PrerollPlayerScreen extends StatefulWidget {
  const PrerollPlayerScreen({super.key, required this.clips, this.playerFactory, this.videoBuilder});

  final List<CinemaExtraClip> clips;

  /// Test seams; default to the platform [Player] and its [Video] surface.
  final Player Function()? playerFactory;
  final Widget Function(Player player)? videoBuilder;

  @override
  State<PrerollPlayerScreen> createState() => _PrerollPlayerScreenState();
}

class _PrerollPlayerScreenState extends State<PrerollPlayerScreen> {
  Player? _player;
  final List<StreamSubscription<Object?>> _subs = [];
  final _skipFocus = FocusNode(debugLabel: 'PrerollSkip');
  int _index = 0;
  int _openGeneration = 0;
  bool _failed = false;
  bool _finishing = false;
  Timer? _errorTimer;

  CinemaExtraClip get _clip => widget.clips[_index];

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    await PlaybackCoordinator.instance.claimVideo();
    if (!mounted) return;
    final player = (widget.playerFactory ?? Player.new)();
    setState(() => _player = player);
    _subs
      ..add(
        player.streams.completed.listen((done) {
          if (done) _next(reason: 'ended');
        }),
      )
      ..add(
        player.streams.error.listen((error) {
          appLogger.w('Prerolls: playback error on extra ${_index + 1}/${widget.clips.length}: $error');
          if (!mounted || _failed) return;
          setState(() => _failed = true);
          _errorTimer?.cancel();
          _errorTimer = Timer(const Duration(seconds: 2), () => _next(reason: 'error'));
        }),
      );
    await _open();
  }

  Future<void> _open() async {
    final player = _player;
    if (player == null || !mounted) return;
    final generation = ++_openGeneration;
    _failed = false;
    appLogger.i(
      'Prerolls: playing extra ${_index + 1}/${widget.clips.length} (${_clip.isTrailer ? 'trailer' : 'preroll'})',
    );
    try {
      await player.open(Media(_clip.url));
    } catch (e) {
      if (generation != _openGeneration || !mounted) return;
      appLogger.w('Prerolls: open failed: $e');
      _next(reason: 'open failed');
    }
  }

  void _next({required String reason}) {
    if (!mounted || _finishing) return;
    _errorTimer?.cancel();
    if (_index + 1 >= widget.clips.length) {
      unawaited(_finish(reason: reason));
      return;
    }
    setState(() => _index++);
    unawaited(_open());
  }

  /// Release the player before popping: on a TV the movie's player needs the
  /// one hardware decoder this one holds.
  Future<void> _finish({required String reason}) async {
    if (_finishing) return;
    _finishing = true;
    appLogger.i('Prerolls: done after ${_index + 1}/${widget.clips.length} ($reason)');
    _errorTimer?.cancel();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    final player = _player;
    _player = null;
    try {
      await player?.dispose();
    } catch (e) {
      appLogger.w('Prerolls: player dispose failed: $e');
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _errorTimer?.cancel();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    unawaited(_player?.dispose());
    _skipFocus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      unawaited(_player?.playOrPause());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final theme = Theme.of(context);
    final textColour = theme.textTheme.titleLarge?.copyWith(color: Colors.white);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_finish(reason: 'back'));
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          onKeyEvent: _onKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (player != null) widget.videoBuilder?.call(player) ?? Video(player: player),
              if (_failed) Center(child: Text(t.videoControls.prerollUnavailable, style: textColour)),
              Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(48, 32, 48, 0),
                  child: Text(
                    t.videoControls.prerollLabel,
                    style: theme.textTheme.titleMedium?.copyWith(color: Colors.white70),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(48, 0, 48, 40),
                  child: FocusTraversalGroup(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.clips.length - _index > 1) ...[
                          OutlinedButton(
                            onPressed: () => unawaited(_finish(reason: 'skip all')),
                            child: Text(t.videoControls.skipAllPrerolls),
                          ),
                          const SizedBox(width: 12),
                        ],
                        FilledButton.icon(
                          focusNode: _skipFocus,
                          autofocus: true,
                          onPressed: () => _next(reason: 'skip'),
                          icon: const Icon(Icons.skip_next_rounded),
                          label: Text(t.videoControls.skipPreroll),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
