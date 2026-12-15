import 'package:flutter/widgets.dart';

import 'profile_navigation_scope.dart';

/// Exposes the navigator that sits beside the side navigation rail on desktop
/// and TV ([ContentNavigator]) to the pages pushed on it.
///
/// Content pages pushed from a tab (View all, media details, collections,
/// artists...) land on this navigator through a plain `Navigator.of(context)`,
/// so the rail stays on screen. Full-window surfaces resolve past it with
/// [fullScreenNavigatorOf] and [modalNavigatorOf].
class ContentNavigationScope extends InheritedWidget {
  const ContentNavigationScope({
    super.key,
    required this.navigatorKey,
    required this.routeObserver,
    required super.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final ContentRouteObserver routeObserver;

  static ContentNavigationScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ContentNavigationScope>();
  }

  @override
  bool updateShouldNotify(ContentNavigationScope oldWidget) {
    return navigatorKey != oldWidget.navigatorKey || routeObserver != oldWidget.routeObserver;
  }
}

/// The navigator for routes that must cover the whole window, side rail
/// included: the video player, the music now-playing screen, trailer and
/// pre-roll players. That is the profile-session navigator; outside a profile
/// session (or before its navigator mounts) it is the nearest navigator.
NavigatorState fullScreenNavigatorOf(BuildContext context) {
  final profileNavigator = context.getInheritedWidgetOfExactType<ProfileNavigationScope>()?.navigatorKey.currentState;
  return profileNavigator ?? Navigator.of(context);
}

/// The navigator for profile-owned dialogs opened from [context].
///
/// A dialog opened from a page beside the side rail goes one navigator up, to
/// the profile-session navigator, so its barrier covers the rail as well and
/// the dialog centres on the window. Everywhere else this is the nearest
/// navigator, exactly as before.
NavigatorState modalNavigatorOf(BuildContext context) {
  final nearest = Navigator.of(context);
  final content = context.getInheritedWidgetOfExactType<ContentNavigationScope>()?.navigatorKey.currentState;
  if (content == null || !identical(content, nearest)) return nearest;
  return nearest.context.findAncestorStateOfType<NavigatorState>() ?? nearest;
}

/// The navigator content pages (artist, album, details) go on from
/// [context]: the side-rail content navigator when [context] is inside it,
/// otherwise the profile-session navigator. The latter covers contexts above
/// that navigator, such as the music mini-player, and full-window routes like
/// now playing, which keep stacking their pages on top of themselves.
NavigatorState pageNavigatorOf(BuildContext context) {
  final content = context.getInheritedWidgetOfExactType<ContentNavigationScope>()?.navigatorKey.currentState;
  return content ?? fullScreenNavigatorOf(context);
}

/// The [RouteObserver] that watches the navigator owning [context]'s route.
///
/// A route observer only hears about the navigator it is registered on, so a
/// page beside the side rail must subscribe to the content navigator's
/// observer rather than the profile-session one. Registers a dependency, so
/// call it from `didChangeDependencies`.
RouteObserver<PageRoute<dynamic>> routeObserverOf(BuildContext context) {
  return ContentNavigationScope.maybeOf(context)?.routeObserver ?? ProfileNavigationScope.of(context).routeObserver;
}

/// [RouteObserver] for the side-rail content navigator.
///
/// Besides the usual [RouteAware] notifications it tracks the route stack
/// (so the shell can tell whether a page is pushed over the tabs) and lets the
/// shell forward covers from the navigator above. When the video player is
/// pushed on the profile-session navigator, the content navigator itself sees
/// no change, yet the page on top of it has been covered: [didCoverFromOutside]
/// and [didUncoverFromOutside] deliver that to the page's subscribers as
/// `didPushNext` / `didPopNext`, as they were delivered when content pages
/// lived on the profile-session navigator.
class ContentRouteObserver extends RouteObserver<PageRoute<dynamic>> {
  final List<Route<dynamic>> _routes = [];
  final Map<PageRoute<dynamic>, Set<RouteAware>> _subscribers = {};

  /// Called after every stack change, possibly during a navigator flush (so
  /// possibly mid-build). [popped] is true when a route left by popping.
  void Function({required bool popped})? onStackChanged;

  /// Whether any route (page, menu or sheet) sits above the root page.
  bool get canPop => _routes.length > 1;

  /// Whether a page route sits above the root page. Popup routes such as
  /// menus do not count: they do not hide the tab underneath.
  bool get hasPushedPage => _routes.skip(1).any((route) => route is PageRoute);

  Route<dynamic>? get topRoute => _routes.isEmpty ? null : _routes.last;

  PageRoute<dynamic>? get topPageRoute {
    for (final route in _routes.reversed) {
      if (route is PageRoute) return route;
    }
    return null;
  }

  @override
  void subscribe(RouteAware routeAware, PageRoute<dynamic> route) {
    super.subscribe(routeAware, route);
    _subscribers.putIfAbsent(route, () => <RouteAware>{}).add(routeAware);
  }

  @override
  void unsubscribe(RouteAware routeAware) {
    super.unsubscribe(routeAware);
    for (final subscribers in _subscribers.values) {
      subscribers.remove(routeAware);
    }
    _subscribers.removeWhere((_, subscribers) => subscribers.isEmpty);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _routes.add(route);
    onStackChanged?.call(popped: false);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _routes.remove(route);
    onStackChanged?.call(popped: true);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _routes.remove(route);
    onStackChanged?.call(popped: false);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute == null) {
      if (index >= 0) _routes.removeAt(index);
    } else if (index >= 0) {
      _routes[index] = newRoute;
    } else {
      _routes.add(newRoute);
    }
    onStackChanged?.call(popped: false);
  }

  /// A full-window route was pushed over the navigator this one lives in.
  void didCoverFromOutside() {
    final top = topPageRoute;
    if (top == null) return;
    for (final routeAware in List.of(_subscribers[top] ?? const <RouteAware>{})) {
      routeAware.didPushNext();
    }
  }

  /// The full-window route above has popped, uncovering this navigator.
  void didUncoverFromOutside() {
    final top = topPageRoute;
    if (top == null) return;
    for (final routeAware in List.of(_subscribers[top] ?? const <RouteAware>{})) {
      routeAware.didPopNext();
    }
  }
}
