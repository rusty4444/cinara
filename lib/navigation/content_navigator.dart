import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../focus/covered_route_focus_boundary.dart';
import '../focus/dpad_navigator.dart';
import '../focus/key_event_utils.dart';
import '../widgets/overlay_sheet.dart';
import 'content_navigation_scope.dart';

export 'content_navigation_scope.dart';

/// [MediaQueryData] for pages laid out beside the side navigation rail.
///
/// Pages pushed on the content navigator only get the content area, so they
/// must measure it rather than the window: the size is the area's own, and the
/// left-hand insets are dropped because the rail already occupies that edge
/// (the rail sits on the left in either reading direction).
@visibleForTesting
MediaQueryData contentAreaMediaQuery(MediaQueryData window, Size contentSize) {
  return window.copyWith(
    size: contentSize,
    padding: window.padding.copyWith(left: 0),
    viewPadding: window.viewPadding.copyWith(left: 0),
    viewInsets: window.viewInsets.copyWith(left: 0),
    systemGestureInsets: window.systemGestureInsets.copyWith(left: 0),
  );
}

/// The navigator for content pages beside the desktop/TV side navigation rail.
///
/// Its first (root) page is [child], MainScreen's tab stack. Anything a tab
/// pushes with `Navigator.of(context)` (View all, media details, collections,
/// playlists, artists, settings pages...) lands here, inside the content area,
/// so the rail stays visible and usable. Routes that must cover the whole
/// window go one navigator up instead ([fullScreenNavigatorOf],
/// [modalNavigatorOf]).
///
/// Besides hosting the routes it:
///  * gives pushed pages the content-area [MediaQuery] while the tab stack
///    keeps the window's, as it always had;
///  * pops a pushed route on Back when the page itself did not handle it, so
///    Back unwinds pages before MainScreen's own handling (rail, Home, exit);
///  * moves focus to the rail when D-pad left has nowhere to go inside a
///    pushed page ([onFocusSidebar]);
///  * keeps the covered tab stack from taking focus while a page is on top,
///    and restores it on the way back ([CoveredRouteFocusBoundary]).
class ContentNavigator extends StatefulWidget {
  const ContentNavigator({
    super.key,
    required this.child,
    this.onFocusSidebar,
    this.onStackChanged,
    this.sheetActivity,
  });

  /// The root page: the tab stack.
  final Widget child;

  /// Called when D-pad left finds no target inside a pushed page.
  final VoidCallback? onFocusSidebar;

  /// Called after routes are pushed or popped above the root page, once the
  /// navigator has settled the change (never during build). [popped] is true
  /// when at least one route left by popping.
  final void Function({required bool popped})? onStackChanged;

  /// Collects sheets opened by pushed pages; see [OverlaySheetActivity].
  final OverlaySheetActivity? sheetActivity;

  @override
  State<ContentNavigator> createState() => ContentNavigatorState();
}

class ContentNavigatorState extends State<ContentNavigator> {
  static const _rootPageKey = ValueKey<String>('content-navigator-root');

  final _navigatorKey = GlobalKey<NavigatorState>();
  final _observer = ContentRouteObserver();
  final _backKeySuppressor = BackKeySuppressorObserver();
  OverlaySheetActivity? _ownSheetActivity;

  bool _skipRootFocusRestore = false;
  int _skipRootFocusRestoreGeneration = 0;
  bool _suppressBackAfterPop = false;
  bool _stackNotificationScheduled = false;
  bool _pendingStackPopped = false;

  OverlaySheetActivity get _sheetActivity => widget.sheetActivity ?? (_ownSheetActivity ??= OverlaySheetActivity());

  /// The content navigator, once mounted.
  NavigatorState? get navigator => _navigatorKey.currentState;

  /// The observer registered on [navigator].
  ContentRouteObserver get routeObserver => _observer;

  /// Whether any route (page, menu, sheet) sits above the tab stack.
  bool get canPop => _observer.canPop;

  /// Whether a page sits above the tab stack, hiding it.
  bool get hasPushedPage => _observer.hasPushedPage;

  @override
  void initState() {
    super.initState();
    _observer.onStackChanged = _handleStackChanged;
  }

  @override
  void dispose() {
    _observer.onStackChanged = null;
    _ownSheetActivity?.dispose();
    super.dispose();
  }

  void _handleStackChanged({required bool popped}) {
    if (popped) {
      // A platform back can pop before its key events arrive (Android TV);
      // the orphaned KeyUp must not pop the page underneath as well.
      _suppressBackAfterPop = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _suppressBackAfterPop = false);
        // Make sure that second frame comes, or the next Back is swallowed.
        WidgetsBinding.instance.scheduleFrame();
      });
    }
    _pendingStackPopped |= popped;
    if (_stackNotificationScheduled) return;
    _stackNotificationScheduled = true;
    // Navigator flushes can run mid-build; listeners call setState.
    scheduleMicrotask(() {
      _stackNotificationScheduled = false;
      final wasPopped = _pendingStackPopped;
      _pendingStackPopped = false;
      if (mounted) widget.onStackChanged?.call(popped: wasPopped);
    });
  }

  /// Pops every route above the tab stack, ignoring their pop guards, as
  /// choosing a sidebar destination leaves the pages for good.
  ///
  /// Pass [restoreRootFocus] false when another tab is about to be shown: the
  /// focus the tab stack had when the first page was pushed belongs to the tab
  /// being left, so it is not restored.
  void popToRoot({bool restoreRootFocus = true}) {
    final nav = navigator;
    if (nav == null || !_observer.canPop) return;
    if (!restoreRootFocus) {
      _skipRootFocusRestore = true;
      final generation = ++_skipRootFocusRestoreGeneration;
      // The uncover restore runs after the first frame; drop the flag after
      // the next one in case nothing consumed it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (generation == _skipRootFocusRestoreGeneration) _skipRootFocusRestore = false;
        });
        WidgetsBinding.instance.scheduleFrame();
      });
    }
    nav.popUntil((route) => route.isFirst);
  }

  /// Pops the top route the way a system back would, so a page's [PopScope]
  /// still decides (a sheet closes first, a guard asks first).
  void popForBack() {
    final nav = navigator;
    if (nav == null || !_observer.canPop) return;
    // The page's own back callbacks dedup against this marker; this press is
    // theirs to act on, and only a later duplicate must be swallowed.
    BackKeyCoordinator.clear();
    unawaited(nav.maybePop().whenComplete(BackKeyCoordinator.markHandled));
  }

  /// The navigator above was covered (true) or uncovered (false) by a
  /// full-window route; tells the top page's [RouteAware] subscribers.
  void setCoveredFromOutside(bool covered) {
    if (covered) {
      _observer.didCoverFromOutside();
    } else {
      _observer.didUncoverFromOutside();
    }
  }

  /// Puts focus inside the top pushed page: where it last was, else on its
  /// first focusable widget. Returns false when no page is pushed.
  bool focusTopRoute() {
    final route = _observer.topPageRoute;
    if (route == null || route.isFirst) return false;
    final subtree = route.subtreeContext;
    if (subtree == null || !subtree.mounted) return false;
    final scope = FocusScope.of(subtree);
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null && primary is! FocusScopeNode && primary.ancestors.contains(scope)) return true;

    FocusNode? target = scope.focusedChild;
    while (target is FocusScopeNode && target.focusedChild != null) {
      target = target.focusedChild;
    }
    if (target == null || target is FocusScopeNode || !target.canRequestFocus) {
      target = scope.traversalDescendants.where((node) => node is! FocusScopeNode).firstOrNull ?? scope;
    }
    target.requestFocus();
    return true;
  }

  bool _consumeRootFocusRestore() {
    if (!_skipRootFocusRestore) return true;
    _skipRootFocusRestore = false;
    return false;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!_observer.canPop) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key.isBackKey) {
      if (_suppressBackAfterPop) {
        if (event is KeyUpEvent) _suppressBackAfterPop = false;
        return KeyEventResult.handled;
      }
      // Reaching here means the page left Back unhandled: pop it before
      // MainScreen's own chain (rail, Home, exit) can see the key.
      return handleBackKeyAction(event, popForBack);
    }
    if (key.isLeftKey && event.isActionable) return _handleLeftEdge();
    return KeyEventResult.ignored;
  }

  /// D-pad left inside a pushed page: move within the page when it can, and
  /// on to the rail from its left edge, as the tabs do.
  KeyEventResult _handleLeftEdge() {
    final onFocusSidebar = widget.onFocusSidebar;
    if (onFocusSidebar == null) return KeyEventResult.ignored;
    if (_observer.topRoute is! PageRoute) return KeyEventResult.ignored;
    if (_sheetActivity.hasOpenSheet || isTextEditingFocused()) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    final focusedContext = focused?.context;
    if (focused == null || focusedContext == null) return KeyEventResult.ignored;
    // A page that remaps directional focus for itself keeps it.
    final action = Actions.maybeFind<DirectionalFocusIntent>(focusedContext);
    if (action != null && action.runtimeType != DirectionalFocusAction) return KeyEventResult.ignored;
    // The same move Flutter's default directional action would make.
    if (focused.focusInDirection(TraversalDirection.left)) return KeyEventResult.handled;
    onFocusSidebar();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _handleKeyEvent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final window = MediaQuery.of(context);
          final contentSize = constraints.hasBoundedWidth && constraints.hasBoundedHeight
              ? constraints.biggest
              : window.size;
          return _WindowMediaQuery(
            data: window,
            child: MediaQuery(
              data: contentAreaMediaQuery(window, contentSize),
              child: ContentNavigationScope(
                navigatorKey: _navigatorKey,
                routeObserver: _observer,
                child: OverlaySheetActivityScope(
                  activity: _sheetActivity,
                  child: Navigator(
                    key: _navigatorKey,
                    // The tabs paint full-bleed backdrops under the rail.
                    clipBehavior: Clip.none,
                    observers: [_observer, _backKeySuppressor],
                    pages: [
                      MaterialPage<void>(
                        key: _rootPageKey,
                        child: _ContentRoot(restoreFocusOnUncover: _consumeRootFocusRestore, child: widget.child),
                      ),
                    ],
                    onDidRemovePage: (_) {},
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Carries the window's [MediaQueryData] past the content-area override so
/// the tab stack can keep laying out against the window.
class _WindowMediaQuery extends InheritedWidget {
  const _WindowMediaQuery({required this.data, required super.child});

  final MediaQueryData data;

  static MediaQueryData? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_WindowMediaQuery>()?.data;
  }

  @override
  bool updateShouldNotify(_WindowMediaQuery oldWidget) => data != oldWidget.data;
}

class _ContentRoot extends StatelessWidget {
  const _ContentRoot({required this.restoreFocusOnUncover, required this.child});

  final bool Function() restoreFocusOnUncover;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Pages pushed over the tabs cover this route without unmounting it; the
    // boundary keeps tab focus self-heals from pulling focus under them.
    final boundary = CoveredRouteFocusBoundary(restoreFocusOnUncover: restoreFocusOnUncover, child: child);
    final window = _WindowMediaQuery.maybeOf(context);
    if (window == null) return boundary;
    return MediaQuery(data: window, child: boundary);
  }
}

/// Dims and disables the side rail ([child]) while a page beside it shows a
/// hosted sheet, matching the sheet's own barrier over the content area, so
/// the sheet covers the window as it does on the tabs. A tap on the dimmed
/// rail dismisses the sheet like a tap on its barrier.
class SideRailSheetScrim extends StatelessWidget {
  const SideRailSheetScrim({super.key, required this.activity, required this.child});

  final OverlaySheetActivity activity;
  final Widget child;

  /// The overlay sheet barrier's colour at full opacity.
  static const scrimColor = Color(0x80000000);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: activity,
      child: child,
      builder: (context, child) {
        final blocked = activity.hasOpenSheet;
        return Stack(
          children: [
            ExcludeFocus(excluding: blocked, child: child!),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !blocked,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: activity.dismissTopSheet,
                  child: AnimatedOpacity(
                    opacity: blocked ? 1 : 0,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    child: const ColoredBox(color: scrimColor),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
