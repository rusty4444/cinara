import 'dart:async';

import '../media/media_item.dart';

/// Continue Watching rows the user has removed optimistically (see
/// `WatchActions.removeFromContinueWatching`) while the server request is in
/// flight, keyed by [MediaItem.globalKey].
///
/// The removal event evicts the row at once and triggers a Continue Watching
/// refetch. That refetch can reach the server before the removal does, so
/// list owners filter their fetched rows through [filter] until the removal
/// has settled. A refused removal is released straight away and the caller
/// refetches, which brings the row back.
class PendingContinueWatchingRemovals {
  PendingContinueWatchingRemovals._();

  static final PendingContinueWatchingRemovals instance = PendingContinueWatchingRemovals._();

  /// How long a successful removal keeps filtering. Covers a refetch that was
  /// issued before the server applied the removal but answers after it.
  static const settleGrace = Duration(seconds: 20);

  final Set<String> _pending = {};
  final Map<String, Timer> _releaseTimers = {};

  bool get isEmpty => _pending.isEmpty;

  bool contains(String globalKey) => _pending.contains(globalKey);

  void add(String globalKey) {
    _releaseTimers.remove(globalKey)?.cancel();
    _pending.add(globalKey);
  }

  /// Stops filtering [globalKey], immediately or after [after].
  void release(String globalKey, {Duration after = Duration.zero}) {
    if (after <= Duration.zero) {
      _releaseNow(globalKey);
      return;
    }
    _releaseTimers.remove(globalKey)?.cancel();
    _releaseTimers[globalKey] = Timer(after, () {
      _releaseTimers.remove(globalKey);
      _releaseNow(globalKey);
    });
  }

  void _releaseNow(String globalKey) {
    _releaseTimers.remove(globalKey)?.cancel();
    _pending.remove(globalKey);
  }

  /// [items] without rows whose removal is pending. Returns [items] itself
  /// when nothing is filtered.
  List<MediaItem> filter(List<MediaItem> items) {
    if (_pending.isEmpty) return items;
    if (!items.any((item) => _pending.contains(item.globalKey))) return items;
    return [
      for (final item in items)
        if (!_pending.contains(item.globalKey)) item,
    ];
  }

  /// Test-only reset.
  void debugClear() {
    for (final timer in _releaseTimers.values) {
      timer.cancel();
    }
    _releaseTimers.clear();
    _pending.clear();
  }
}
