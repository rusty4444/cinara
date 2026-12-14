import 'package:flutter/widgets.dart';

import '../media/media_item.dart';
import '../media/media_kind.dart';

/// Marks a subtree whose items belong to a playable container — a collection —
/// so starting one of them plays through that container's queue (#3291).
///
/// Without it an episode started from a collection was handed to the player
/// on its own, the player built the show's queue around it, and autoplay
/// continued with the next episode of the season instead of the next item
/// in the collection.
class PlaybackContainerScope extends InheritedWidget {
  const PlaybackContainerScope({super.key, required this.container, required super.child});

  /// The collection the items below belong to.
  final MediaItem container;

  /// The nearest enclosing container, or null outside any.
  static MediaItem? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlaybackContainerScope>()?.container;

  @override
  bool updateShouldNotify(PlaybackContainerScope oldWidget) => !identical(oldWidget.container, container);
}

/// Whether starting [item] should go through [container]'s play queue rather
/// than the item's own (series) queue.
///
/// Episodes only: an episode is what the player would otherwise queue by its
/// show. Downloads have no server-side queue to follow.
bool playsThroughContainerQueue({required MediaItem? container, required MediaItem item, required bool isOffline}) {
  if (container == null || isOffline) return false;
  if (container.kind != MediaKind.collection) return false;
  if (item.kind != MediaKind.episode) return false;
  return container.serverId != null && container.serverId == item.serverId;
}
