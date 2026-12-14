import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../mpv/models.dart';
import '../mpv/player/player.dart';
import '../mpv/video.dart';
import '../services/playback_coordinator.dart';
import '../utils/app_logger.dart';

/// Full-screen playback of a trailer from a plain stream URL (Plex Discover
/// extras). Deliberately separate from the server video player: a trailer
/// has no server item, progress or tracks to report. OK/Enter/Play-Pause
/// toggles pause; Back closes; it closes itself when the trailer ends.
class TrailerPlayerScreen extends StatefulWidget {
  final String url;
  final String title;

  const TrailerPlayerScreen({super.key, required this.url, required this.title});

  static final ValueNotifier<int> _active = ValueNotifier<int>(0);

  /// Open trailer screens plus those whose native player is still being
  /// released. Watchlist trailer previews never start while this is non-zero.
  static ValueListenable<int> get activePlayers => _active;

  @override
  State<TrailerPlayerScreen> createState() => _TrailerPlayerScreenState();
}

/// For an HLS master playlist, the URL of its highest-bandwidth variant, so
/// the player starts at full quality instead of ramping up from the lowest
/// rung (a two-minute trailer often never ramps). Anything else, or any
/// failure, returns [url] unchanged.
Future<String> bestVariantUrl(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close().timeout(const Duration(seconds: 8));
    final start = Uri.parse(url);
    final base = response.redirects.isEmpty ? start : start.resolveUri(response.redirects.last.location);
    final type = response.headers.contentType?.toString() ?? '';
    if (!type.contains('mpegurl') && !base.path.endsWith('.m3u8')) {
      await response.drain<void>();
      appLogger.i('Trailer: not HLS ($type)');
      return url;
    }
    final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
    final variant = pickBestHlsVariant(body);
    if (variant == null) return base.toString();
    appLogger.i('Trailer: HLS variant ${variant.resolution ?? '?'} @ ${variant.bandwidth} bps');
    return base.resolve(variant.uri).toString();
  } catch (e) {
    appLogger.w('Trailer: variant lookup failed: $e');
    return url;
  } finally {
    client.close(force: true);
  }
}

/// The highest-bandwidth `#EXT-X-STREAM-INF` entry of an HLS master
/// playlist, or null for a media playlist.
({String uri, int bandwidth, String? resolution})? pickBestHlsVariant(String playlist) {
  ({String uri, int bandwidth, String? resolution})? best;
  final lines = const LineSplitter().convert(playlist);
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    final bandwidth = int.tryParse(RegExp(r'(?:^|[:,])BANDWIDTH=(\d+)').firstMatch(line)?.group(1) ?? '') ?? 0;
    final resolution = RegExp(r'RESOLUTION=(\d+x\d+)').firstMatch(line)?.group(1);
    var j = i + 1;
    while (j < lines.length && (lines[j].trim().isEmpty || lines[j].trim().startsWith('#'))) {
      j++;
    }
    if (j >= lines.length) break;
    if (best == null || bandwidth > best.bandwidth) {
      best = (uri: lines[j].trim(), bandwidth: bandwidth, resolution: resolution);
    }
  }
  return best;
}

class _TrailerPlayerScreenState extends State<TrailerPlayerScreen> {
  Player? _player;
  final List<StreamSubscription<Object?>> _subs = [];
  final _focusNode = FocusNode(debugLabel: 'TrailerPlayer');
  bool _paused = false;
  bool _showTitle = true;
  String? _error;
  Timer? _titleTimer;

  @override
  void initState() {
    super.initState();
    TrailerPlayerScreen._active.value++;
    unawaited(_start());
    _titleTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showTitle = false);
    });
  }

  Future<void> _start() async {
    await PlaybackCoordinator.instance.claimVideo();
    if (!mounted) return;
    final player = Player();
    setState(() => _player = player);
    _subs
      ..add(
        player.streams.completed.listen((done) {
          if (done && mounted) Navigator.of(context).maybePop();
        }),
      )
      ..add(
        player.streams.error.listen((error) {
          appLogger.w('Trailer: playback error for ${widget.title}: $error');
          if (mounted) setState(() => _error = error.toString());
        }),
      );
    try {
      final url = await bestVariantUrl(widget.url);
      if (!mounted) return;
      appLogger.i('Trailer: opening ${widget.title}');
      await player.open(Media(url));
    } catch (e) {
      appLogger.w('Trailer: open failed for ${widget.title}: $e');
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _titleTimer?.cancel();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    // Counted until the native player is gone, not just the route: Tizen
    // allows one native video player at a time (Watchlist previews wait).
    final release = _player?.dispose() ?? Future<void>.value();
    unawaited(release.whenComplete(() => TrailerPlayerScreen._active.value--));
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      final player = _player;
      if (player == null) return KeyEventResult.handled;
      unawaited(player.playOrPause());
      _titleTimer?.cancel();
      setState(() {
        _paused = !_paused;
        _showTitle = _paused;
      });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (player != null) Video(player: player),
            if (_error != null)
              Center(
                child: Text(
                  'Trailer unavailable',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white),
                ),
              ),
            AnimatedOpacity(
              opacity: _showTitle ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: Align(
                alignment: Alignment.topLeft,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(48, 32, 48, 48),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: Row(
                    children: [
                      if (_paused) const Icon(Icons.pause_rounded, color: Colors.white, size: 36),
                      if (_paused) const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
