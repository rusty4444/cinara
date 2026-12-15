import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../services/settings_service.dart';
import 'app_icon.dart';
import 'watchlist_badge.dart';

/// How long a title's artwork takes to fly into the Watchlist entry.
const Duration kWatchlistFlyDuration = Duration(milliseconds: 620);

/// How long the Watchlist entry pulses once the artwork lands.
const Duration kWatchlistPulseDuration = Duration(milliseconds: 280);

/// The size the artwork shrinks to as it reaches the destination.
const double _kLandingSize = 22;

/// The largest the flying artwork starts at, so a wide backdrop or a big
/// detail-page poster doesn't sweep half the screen.
const double _kMaxStartExtent = 150;

/// Plays a short "added to Watchlist" flight: the title's artwork travels on a
/// curve from where the add happened into the Watchlist entry in the sidebar
/// (or the phone bottom bar), then the entry pulses.
///
/// The flight is purely decorative. It never awaits anything, never delays
/// the add, and quietly does nothing when:
/// * the user switched it off in Appearance settings,
/// * the platform asks for reduced motion,
/// * no Watchlist entry is visible right now (sidebar hidden, entry turned
///   off, a full-screen page covering the shell), or
/// * the source has no measurable on-screen rect.
abstract final class WatchlistFlyAnimation {
  /// Starts the flight from [source]'s on-screen rect when everything above
  /// allows it. Returns whether a flight was started. Synchronous on purpose:
  /// call it right before the add and carry on.
  static bool launch(BuildContext source, {ImageProvider? image}) {
    if (!source.mounted) return false;
    if (!_enabledFor(source)) return false;

    var from = _globalRectOf(source);
    if (from == null) return false;

    // Fly the artwork the user is looking at: the image already decoded on
    // screen (the card's poster or thumbnail, or the detail page's poster
    // when the add came from a button), so nothing is fetched again.
    ui.Image? decoded;
    if (image == null) {
      final art = _onScreenArtwork(source);
      if (art != null) {
        decoded = art.image.clone();
        from = art.rect;
      }
    }

    final target = WatchlistFlyTarget._visibleTarget();
    final to = target == null ? null : _globalRectOf(target.context);
    final overlay = Overlay.maybeOf(source, rootOverlay: true);
    if (target == null || to == null || overlay == null) {
      decoded?.dispose();
      return false;
    }

    final start = from;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _WatchlistFlight(
        from: start,
        to: to,
        image: image,
        decoded: decoded,
        onDone: () {
          if (entry.mounted) entry.remove();
          // The target may have gone while we were flying; pulse only if it's
          // still there.
          if (target.mounted) target.pulse();
        },
      ),
    );
    overlay.insert(entry);
    return true;
  }

  /// Runs [add] straight away and starts the flight alongside it. The add is
  /// never delayed by, or dependent on, the animation.
  static Future<T> alongside<T>(BuildContext source, Future<T> Function() add, {ImageProvider? image}) {
    final future = add();
    launch(source, image: image);
    return future;
  }

  static bool _enabledFor(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return false;
    final settings = SettingsService.instanceOrNull;
    if (settings == null) return true;
    return settings.read(SettingsService.watchlistAddAnimation);
  }

  /// The best decoded image to fly: the largest one inside [source] (a card),
  /// else the largest portrait image on [source]'s page (the detail poster),
  /// else the largest image on the page.
  static ({ui.Image image, Rect rect})? _onScreenArtwork(BuildContext source) {
    final inside = _largestImage(source.findRenderObject());
    if (inside != null) return inside;
    // The page's root box: the outermost render box below the navigator's
    // overlay, i.e. this route's whole page.
    RenderObject? pageRoot;
    source.visitAncestorElements((element) {
      if (element.widget is Overlay || element.widget is Navigator) return false;
      final ro = element.renderObject;
      if (ro is RenderBox && ro.attached) pageRoot = ro;
      return true;
    });
    return _largestImage(pageRoot, preferPortrait: true);
  }

  static ({ui.Image image, Rect rect})? _largestImage(RenderObject? root, {bool preferPortrait = false}) {
    if (root == null || !root.attached) return null;
    ({ui.Image image, Rect rect})? best;
    var bestScore = 0.0;
    final screen = Rect.fromLTWH(0, 0, 1e5, 1e5);
    void visit(RenderObject node) {
      if (node is RenderImage && node.image != null && node.hasSize && !node.size.isEmpty) {
        final rect = node.localToGlobal(Offset.zero) & node.size;
        if (rect.isFinite && rect.overlaps(screen)) {
          final portrait = rect.height > rect.width * 1.2;
          final score = rect.width * rect.height * (preferPortrait && portrait ? 4 : 1);
          if (score > bestScore) {
            bestScore = score;
            best = (image: node.image!, rect: rect);
          }
        }
      }
      node.visitChildren(visit);
    }

    visit(root);
    return best;
  }

  static Rect? _globalRectOf(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    if (box.size.isEmpty) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    if (!rect.isFinite) return null;
    return rect;
  }
}

/// Marks the Watchlist navigation entry as the place a flight lands, and
/// pulses it when one does. Wrap the sidebar item and the bottom-bar icon.
class WatchlistFlyTarget extends StatefulWidget {
  const WatchlistFlyTarget({super.key, required this.child});

  final Widget child;

  /// Live targets, newest last. More than one can exist at once (e.g. a
  /// collapsed and expanded rail during a layout change); the visible one
  /// wins.
  static final List<_WatchlistFlyTargetState> _targets = [];

  static _WatchlistFlyTargetState? _visibleTarget() {
    for (final state in _targets.reversed) {
      if (state._isVisible()) return state;
    }
    return null;
  }

  /// Whether any Watchlist entry is currently on screen. For tests and for
  /// callers that want to skip preparing an image.
  @visibleForTesting
  static bool get hasVisibleTarget => _visibleTarget() != null;

  @override
  State<WatchlistFlyTarget> createState() => _WatchlistFlyTargetState();
}

class _WatchlistFlyTargetState extends State<WatchlistFlyTarget> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: kWatchlistPulseDuration);

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.28).chain(CurveTween(curve: Curves.easeOut)), weight: 40),
    TweenSequenceItem(tween: Tween(begin: 1.28, end: 1.0).chain(CurveTween(curve: Curves.easeIn)), weight: 60),
  ]).animate(_pulse);

  @override
  void initState() {
    super.initState();
    WatchlistFlyTarget._targets.add(this);
  }

  @override
  void dispose() {
    WatchlistFlyTarget._targets.remove(this);
    _pulse.dispose();
    super.dispose();
  }

  void pulse() {
    if (!mounted) return;
    unawaited(_pulse.forward(from: 0));
  }

  bool _isVisible() {
    if (!mounted) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    final route = ModalRoute.of(context);
    if (route != null) {
      if (!route.isActive || route.offstage) return false;
      // A page pushed over the shell drives this route's secondary
      // animation; popups and menus don't, and leave the shell visible.
      if ((route.secondaryAnimation?.value ?? 0) > 0) return false;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return false;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    return rect.overlaps(screen);
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _scale, child: widget.child);
}

/// The flying artwork. One [RepaintBoundary], animated with transform and
/// opacity only, so each frame is a compositing change rather than a relayout.
class _WatchlistFlight extends StatefulWidget {
  const _WatchlistFlight({
    required this.from,
    required this.to,
    required this.image,
    required this.decoded,
    required this.onDone,
  });

  final Rect from;
  final Rect to;
  final ImageProvider? image;

  /// A clone of an image already on screen; disposed with the flight.
  final ui.Image? decoded;
  final VoidCallback onDone;

  @override
  State<_WatchlistFlight> createState() => _WatchlistFlightState();
}

class _WatchlistFlightState extends State<_WatchlistFlight> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: kWatchlistFlyDuration);
  late final Size _startSize = _fit(widget.from.size);

  @override
  void initState() {
    super.initState();
    _controller.forward().whenCompleteOrCancel(() {
      // Remove after the frame so we don't mutate the overlay mid-build.
      SchedulerBinding.instance.addPostFrameCallback((_) => widget.onDone());
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    widget.decoded?.dispose();
    super.dispose();
  }

  static Size _fit(Size size) {
    final longest = size.longestSide;
    if (longest <= _kMaxStartExtent) return size;
    final ratio = _kMaxStartExtent / longest;
    return Size(size.width * ratio, size.height * ratio);
  }

  /// A point on the quadratic curve from the source to the destination,
  /// bowed upward (and towards the destination's side) so it reads as a toss
  /// rather than a straight slide.
  Offset _pointAt(double t) {
    final p0 = widget.from.center;
    final p2 = widget.to.center;
    final control = Offset((p0.dx + p2.dx) / 2, math.min(p0.dy, p2.dy) - 80);
    final u = 1 - t;
    return p0 * (u * u) + control * (2 * u * t) + p2 * (t * t);
  }

  @override
  Widget build(BuildContext context) {
    final move = CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);
    final shrink = CurvedAnimation(parent: _controller, curve: Curves.easeInCubic);
    final fade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.72, 1, curve: Curves.easeIn),
    );
    final landingScale = _kLandingSize / _startSize.longestSide;

    final artwork = SizedBox.fromSize(
      size: _startSize,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: widget.decoded != null
            ? RawImage(image: widget.decoded, fit: BoxFit.cover)
            : widget.image != null
            ? Image(image: widget.image!, fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true)
            : const ColoredBox(
                color: Color(0xCC000000),
                child: Center(child: AppIcon(kWatchlistBadgeIcon, fill: 1, color: kWatchlistBadgeColor)),
              ),
      ),
    );

    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final centre = _pointAt(move.value);
                final scale = 1 + (landingScale - 1) * shrink.value;
                final matrix = Matrix4.identity()
                  ..translateByDouble(centre.dx, centre.dy, 0, 1)
                  ..scaleByDouble(scale, scale, 1, 1)
                  ..translateByDouble(-_startSize.width / 2, -_startSize.height / 2, 0, 1);
                return Opacity(
                  opacity: 1 - fade.value,
                  child: Transform(transform: matrix, child: child),
                );
              },
              child: RepaintBoundary(child: artwork),
            ),
          ),
        ],
      ),
    );
  }
}
