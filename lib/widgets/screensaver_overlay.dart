import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../media/library_query.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import 'cinara_logo.dart';
import 'cycling_media_backdrop.dart';
import 'system_clock.dart';

/// How many images one screensaver slideshow holds.
const int screensaverArtLimit = 15;

/// The user's choice of what the screensaver shows.
ScreensaverContent screensaverContentSetting() =>
    SettingsService.instanceOrNull?.read(SettingsService.screensaverContent) ?? ScreensaverContent.recentlyAdded;

/// Artwork for the screensaver slideshow from [client], per [content]: one
/// backdrop per title (posters only as a fallback). Empty for
/// [ScreensaverContent.cinaraLogo], which shows no artwork.
Future<List<String>> loadScreensaverArtPaths(
  MediaServerClient client,
  ScreensaverContent content, {
  math.Random? random,
}) async {
  final List<MediaItem> items;
  switch (content) {
    case ScreensaverContent.cinaraLogo:
      return const [];
    case ScreensaverContent.continueWatching:
      items = await client.fetchContinueWatching(count: 30);
    case ScreensaverContent.recentlyAdded:
      final hubs = await client.fetchGlobalHubs(limit: 10, includePlaybackHubs: false);
      items = [for (final hub in hubs) ...hub.items];
    case ScreensaverContent.unwatched:
      items = await _unwatchedLibraryItems(client, random ?? math.Random());
  }
  return <String>{
    for (final item in items) ?screensaverArtPathsForItem(item).firstOrNull,
  }.take(screensaverArtLimit).toList();
}

/// A shuffled pick of unwatched movies and shows across [client]'s video
/// libraries. Asks for a random page where the server can sort that way.
Future<List<MediaItem>> _unwatchedLibraryItems(MediaServerClient client, math.Random random) async {
  final libraries = [
    for (final library in await client.fetchLibraries())
      if (library.kind == MediaKind.movie || library.kind == MediaKind.show) library,
  ].take(4);
  final picked = <MediaItem>[];
  for (final library in libraries) {
    Future<List<MediaItem>> page(LibrarySort? sort) async => (await client.fetchLibraryPagedContent(
      library.id,
      query: LibraryQuery(limit: 60, sort: sort),
      libraryKind: library.kind,
    )).items;
    List<MediaItem> items;
    try {
      items = await page(const LibrarySort(field: 'random'));
    } catch (_) {
      try {
        items = await page(null);
      } catch (e) {
        appLogger.d('Screensaver: unwatched lookup for ${library.title} failed: $e');
        continue;
      }
    }
    picked.addAll(items.where((item) => !item.isWatched));
  }
  return picked..shuffle(random);
}

/// Position along one axis of something travelling [distance] back and forth
/// across [range] (the DVD-logo bounce): 0..range..0, repeating.
double bounceCoordinate(double distance, double range) {
  if (range <= 0) return 0;
  final wrapped = distance % (2 * range);
  return wrapped <= range ? wrapped : 2 * range - wrapped;
}

/// Distinct artwork paths of [item] for the screensaver: its own backdrops,
/// then the show's, then posters as a last resort.
List<String> screensaverArtPathsForItem(MediaItem? item) {
  if (item == null) return const [];
  final candidates = <String>[
    ...item.resolvedBackdropPaths,
    ...item.resolvedGrandparentBackdropPaths,
    ?item.thumbPath,
    ?item.grandparentThumbPath,
  ];
  final seen = <String>{};
  return [
    for (final path in candidates)
      if (path.isNotEmpty && seen.add(path)) path,
  ];
}

/// Idle timing for [ScreensaverOverlay] (OLED protection, upstream #401).
///
/// The owner reports whether the screen may dim ([updateEligibility]: paused
/// in the player, or sitting on a browse screen) and any user activity
/// ([recordActivity]). After the timeout without activity while eligible,
/// [active] turns true; the overlay then captures the remote so the waking
/// key does nothing else.
class IdleScreensaverController {
  IdleScreensaverController({required this.label, @visibleForTesting DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Log tag: `player` or `browse`.
  final String label;
  final DateTime Function() _now;

  final ValueNotifier<bool> active = ValueNotifier<bool>(false);

  /// A system Back (Tizen/Android popRoute) that arrives this soon after the
  /// screensaver woke belongs to the waking key press and must not navigate.
  static const Duration wakeBackGrace = Duration(milliseconds: 800);

  Timer? _idleTimer;
  Duration? _timeout;
  bool _eligible = false;
  bool _disposed = false;
  DateTime? _wokeAt;

  bool get isActive => active.value;
  bool get isEligible => _eligible && _timeout != null;

  /// Whether the idle timer may run, and for how long. Turning ineligible
  /// (playing again, route covered, app hidden, setting off) cancels the
  /// timer and drops an active screensaver at once.
  void updateEligibility({required bool eligible, required Duration? timeout}) {
    if (_disposed) return;
    final wasEligible = isEligible;
    final previousTimeout = _timeout;
    _eligible = eligible;
    _timeout = timeout;
    if (!isEligible) {
      _cancelTimer();
      if (active.value) {
        active.value = false;
        appLogger.i('Screensaver($label): dismissed (no longer eligible)');
      }
      return;
    }
    if (!wasEligible || previousTimeout != timeout) _armTimer();
  }

  /// User activity: wakes an active screensaver and restarts the idle timer.
  void recordActivity({String reason = 'input'}) {
    if (_disposed) return;
    if (active.value) {
      active.value = false;
      _wokeAt = _now();
      appLogger.i('Screensaver($label): woke on $reason');
    }
    if (isEligible) _armTimer();
  }

  /// A system Back while the screensaver is up (or just woke) only wakes it.
  /// Returns true when the Back was consumed.
  bool consumeSystemBack() {
    if (_disposed) return false;
    if (active.value) {
      recordActivity(reason: 'system back');
      return true;
    }
    final wokeAt = _wokeAt;
    return wokeAt != null && _now().difference(wokeAt) < wakeBackGrace;
  }

  void _armTimer() {
    _cancelTimer();
    final timeout = _timeout;
    if (!isEligible || timeout == null) return;
    _idleTimer = Timer(timeout, () {
      _idleTimer = null;
      if (_disposed || !isEligible || active.value) return;
      active.value = true;
      appLogger.i('Screensaver($label): started after ${timeout.inMinutes} min idle');
    });
  }

  void _cancelTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  @visibleForTesting
  bool get hasPendingTimer => _idleTimer != null;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelTimer();
    active.dispose();
  }
}

/// Dimmed OLED-protection screen: slowly drifting artwork plus a small clock
/// over opaque black, so a paused frame (including Tizen's hardware video
/// plane behind the Flutter surface) is covered.
///
/// While up, it holds primary focus so remote keys reach nothing else: the
/// key that wakes it is swallowed down to its key-up, then focus goes back
/// to where it was. Focus-independent global key handlers (the player's
/// play/pause shortcut) check [isCapturingKeys].
class ScreensaverOverlay extends StatefulWidget {
  const ScreensaverOverlay({
    super.key,
    required this.controller,
    this.artPaths = const [],
    this.client,
    this.title,
    this.bouncingLogo = false,
    this.now = DateTime.now,
    this.fadeDuration = const Duration(milliseconds: 800),
    this.rotationInterval = const Duration(seconds: 30),
    this.driftPeriod = const Duration(seconds: 90),
  });

  final IdleScreensaverController controller;
  final List<String> artPaths;
  final MediaServerClient? client;
  final String? title;

  /// Show the Cinara logo bouncing around a black screen instead of artwork
  /// and the clock.
  final bool bouncingLogo;
  final DateTime Function() now;
  final Duration fadeDuration;
  final Duration rotationInterval;
  final Duration driftPeriod;

  static int _capturing = 0;

  /// True while any screensaver holds the remote. Global key handlers that
  /// act regardless of focus must ignore keys then.
  static bool get isCapturingKeys => _capturing > 0;

  @override
  State<ScreensaverOverlay> createState() => _ScreensaverOverlayState();
}

class _ScreensaverOverlayState extends State<ScreensaverOverlay> with TickerProviderStateMixin {
  late final AnimationController _fade;
  late final AnimationController _drift;
  final FocusNode _focusNode = FocusNode(debugLabel: 'ScreensaverOverlay', skipTraversal: true);
  final Set<PhysicalKeyboardKey> _heldKeys = <PhysicalKeyboardKey>{};
  FocusNode? _restoreFocus;
  bool _capturing = false;

  IdleScreensaverController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(vsync: this, duration: widget.fadeDuration)..addStatusListener(_onFadeStatus);
    _drift = AnimationController(vsync: this, duration: widget.driftPeriod);
    _controller.active.addListener(_onActiveChanged);
    HardwareKeyboard.instance.addHandler(_observeKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_observePointer);
    if (_controller.isActive) _onActiveChanged();
  }

  @override
  void didUpdateWidget(covariant ScreensaverOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.active.removeListener(_onActiveChanged);
      widget.controller.active.addListener(_onActiveChanged);
      _onActiveChanged();
    }
    _fade.duration = widget.fadeDuration;
    _drift.duration = widget.driftPeriod;
  }

  @override
  void dispose() {
    _controller.active.removeListener(_onActiveChanged);
    HardwareKeyboard.instance.removeHandler(_observeKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_observePointer);
    _releaseFocus(restore: false);
    _fade.dispose();
    _drift.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onActiveChanged() {
    if (!mounted) return;
    if (_controller.isActive) {
      _captureFocus();
      if (!_drift.isAnimating) _drift.repeat();
      _fade.forward();
    } else {
      // Keep the remote until the waking key is released; its key-up would
      // otherwise act on the control underneath (Back exits on key-up).
      if (_heldKeys.isEmpty) _releaseFocus(restore: true);
      _fade.reverse();
    }
    setState(() {});
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      _drift.stop();
      if (mounted) setState(() {});
    }
  }

  void _captureFocus() {
    if (_capturing) return;
    _capturing = true;
    ScreensaverOverlay._capturing++;
    final current = FocusManager.instance.primaryFocus;
    _restoreFocus = identical(current, _focusNode) ? null : current;
    // The Focus widget becomes focusable in this frame's build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _capturing) _focusNode.requestFocus();
    });
  }

  void _releaseFocus({required bool restore}) {
    _heldKeys.clear();
    if (!_capturing) return;
    _capturing = false;
    ScreensaverOverlay._capturing--;
    final target = _restoreFocus;
    _restoreFocus = null;
    if (!restore || !_focusNode.hasFocus) return;
    if (target != null && target.context != null && target.canRequestFocus) {
      target.requestFocus();
    } else {
      _focusNode.unfocus();
    }
  }

  /// Focus-independent observer (never consumes): any key while awake counts
  /// as activity; if something stole focus while asleep, wake anyway.
  bool _observeKey(KeyEvent event) {
    if (!mounted) return false;
    if (!_controller.isActive) {
      if (event is! KeyUpEvent) _controller.recordActivity(reason: 'key');
    } else if (!_focusNode.hasPrimaryFocus && event is KeyDownEvent) {
      appLogger.i('Screensaver(${_controller.label}): focus elsewhere, waking on ${event.logicalKey.debugName}');
      _controller.recordActivity(reason: 'key (unfocused)');
    }
    return false;
  }

  /// Mouse/touch activity keeps the screen awake; taps on the overlay itself
  /// wake it through its [GestureDetector].
  void _observePointer(PointerEvent event) {
    if (!mounted || _controller.isActive) return;
    if (event is PointerDownEvent || event is PointerMoveEvent || event is PointerHoverEvent) {
      _controller.recordActivity(reason: 'pointer');
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) {
      _heldKeys.remove(event.physicalKey);
      if (!_controller.isActive && _heldKeys.isEmpty) {
        _releaseFocus(restore: true);
        setState(() {});
      }
      return KeyEventResult.handled;
    }
    _heldKeys.add(event.physicalKey);
    if (_controller.isActive) {
      _controller.recordActivity(reason: 'key ${event.logicalKey.debugName} (not acted on)');
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _controller.isActive || _fade.status != AnimationStatus.dismissed;
    return Focus(
      focusNode: _focusNode,
      canRequestFocus: _capturing,
      skipTraversal: true,
      onKeyEvent: _onKeyEvent,
      child: visible ? _buildScreen(context) : const SizedBox.shrink(),
    );
  }

  Widget _buildScreen(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final hasArtwork = widget.artPaths.isNotEmpty && widget.client != null;
    final title = widget.title;

    Offset drift(double factor) {
      if (reduceMotion) return Offset.zero;
      final phase = _drift.value * 2 * math.pi;
      return Offset(math.sin(phase) * 32 * factor, math.cos(phase) * 20 * factor);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _controller.recordActivity(reason: 'tap'),
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _fade, curve: Curves.easeInOut),
        child: ColoredBox(
          key: const ValueKey('screensaver-screen'),
          color: Colors.black,
          child: widget.bouncingLogo
              ? const BouncingCinaraLogo()
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasArtwork)
                      AnimatedBuilder(
                        animation: _drift,
                        builder: (context, child) => Transform.translate(
                          offset: drift(1),
                          child: Transform.scale(scale: 1.1, child: child),
                        ),
                        child: Opacity(
                          opacity: 0.3,
                          child: CyclingMediaBackdrop(
                            mediaKey: 'screensaver:${widget.artPaths.first}',
                            imagePaths: widget.artPaths,
                            client: widget.client,
                            width: size.width,
                            height: size.height,
                            fallbackColor: Colors.black,
                            rotationInterval: widget.rotationInterval,
                            fadeDuration: const Duration(seconds: 2),
                          ),
                        ),
                      ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(radius: 1.2, colors: [Colors.transparent, Color(0xCC000000)]),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: _drift,
                      builder: (context, child) => Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 64, bottom: 56),
                          child: Transform.translate(offset: -drift(1.5), child: child),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          SystemClock(
                            now: widget.now,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.6),
                              fontSize: 32,
                              fontWeight: FontWeight.w300,
                            ),
                          ),
                          if (title != null && title.isNotEmpty)
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: size.width * 0.45),
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.4), fontSize: 15),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The Cinara logo and name drifting across a black screen and bouncing off
/// its edges, DVD-player style. Slow on purpose; nothing rests in one place,
/// which is what an OLED screensaver is for. Centred and still when the
/// platform asks for reduced motion.
class BouncingCinaraLogo extends StatefulWidget {
  const BouncingCinaraLogo({super.key, this.speed = const Offset(46, 31), this.logoSize = 150});

  /// Logical pixels per second along each axis.
  final Offset speed;
  final double logoSize;

  @override
  State<BouncingCinaraLogo> createState() => _BouncingCinaraLogoState();
}

class _BouncingCinaraLogoState extends State<BouncingCinaraLogo> with SingleTickerProviderStateMixin {
  final ValueNotifier<Duration> _elapsed = ValueNotifier<Duration>(Duration.zero);
  late final Ticker _ticker = createTicker((elapsed) => _elapsed.value = elapsed);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _elapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final logoSize = widget.logoSize;
    final wordmarkHeight = logoSize * 0.3;
    final markSize = Size(
      math.max(logoSize, wordmarkHeight * kCinaraWordmarkAspectRatio),
      logoSize + logoSize * 0.12 + wordmarkHeight,
    );
    // Its own layer: moving it only recomposites, the logo is not repainted.
    final mark = RepaintBoundary(
      child: SizedBox.fromSize(
        size: markSize,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            CinaraLoadingLogo(size: logoSize),
            Image.asset(
              kCinaraWordmarkAsset,
              height: wordmarkHeight,
              width: wordmarkHeight * kCinaraWordmarkAspectRatio,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
            ),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final rangeX = math.max(0.0, constraints.maxWidth - markSize.width);
        final rangeY = math.max(0.0, constraints.maxHeight - markSize.height);
        if (reduceMotion) return Center(child: mark);
        return ValueListenableBuilder<Duration>(
          valueListenable: _elapsed,
          builder: (context, elapsed, child) {
            final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
            // Start part-way across so it does not begin in the corner.
            final x = bounceCoordinate(rangeX * 0.3 + seconds * widget.speed.dx, rangeX);
            final y = bounceCoordinate(rangeY * 0.6 + seconds * widget.speed.dy, rangeY);
            return Stack(
              children: [Positioned(key: const ValueKey('screensaver-bouncing-logo'), left: x, top: y, child: child!)],
            );
          },
          child: mark,
        );
      },
    );
  }
}
