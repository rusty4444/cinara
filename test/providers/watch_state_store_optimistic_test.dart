import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/providers/watch_state_store.dart';
import 'package:plezy/utils/global_key_utils.dart';
import 'package:plezy/utils/watch_state_notifier.dart';

import '../test_helpers/media_items.dart';

final _episode = testMediaItem(
  id: 'episode-1',
  backend: MediaBackend.plex,
  kind: MediaKind.episode,
  parentId: 'season-1',
  grandparentId: 'show-1',
  serverId: 'srv',
  durationMs: 1000,
  viewOffsetMs: 400,
);

final _season = testMediaItem(
  id: 'season-1',
  backend: MediaBackend.plex,
  kind: MediaKind.season,
  parentId: 'show-1',
  serverId: 'srv',
  leafCount: 10,
  viewedLeafCount: 2,
);

void main() {
  test('optimistic mark shows at once and notifies', () {
    final store = WatchStateStore();
    addTearDown(store.dispose);
    var notified = 0;
    store.addListener(() => notified++);

    final id = store.applyOptimisticWatched(_episode, watched: true);

    expect(id, isNotNull);
    expect(notified, 1);
    final fresh = store.apply(_episode);
    expect(fresh.isWatched, isTrue);
    expect(fresh.viewOffsetMs, 0);
  });

  test('marking a season watched updates its unwatched count', () {
    final store = WatchStateStore();
    addTearDown(store.dispose);

    store.applyOptimisticWatched(_season, watched: true);

    expect(store.apply(_season).unwatchedCount, 0);
  });

  test('revert restores the previous state', () {
    final store = WatchStateStore();
    addTearDown(store.dispose);

    final id = store.applyOptimisticWatched(_episode, watched: true)!;
    expect(store.revertOptimistic(id), isTrue);

    final fresh = store.apply(_episode);
    expect(fresh.isWatched, isFalse);
    expect(fresh.viewOffsetMs, 400);
    expect(store.revertOptimistic(id), isFalse, reason: 'a second revert is a no-op');
  });

  test('revert puts back an earlier session patch', () async {
    final store = WatchStateStore();
    addTearDown(store.dispose);
    WatchStateNotifier().notifyWatched(item: _episode, isNowWatched: true, serverAcknowledged: true);
    await Future<void>.delayed(Duration.zero);

    final id = store.applyOptimisticWatched(_episode, watched: false)!;
    expect(store.apply(_episode).isWatched, isFalse);
    store.revertOptimistic(id);

    expect(store.apply(_episode).isWatched, isTrue);
  });

  test('a newer event wins over a later revert', () async {
    final store = WatchStateStore();
    addTearDown(store.dispose);

    final id = store.applyOptimisticWatched(_episode, watched: true)!;
    WatchStateNotifier().notifyWatched(item: _episode, isNowWatched: true, serverAcknowledged: true);
    await Future<void>.delayed(Duration.zero);

    expect(store.revertOptimistic(id), isFalse);
    expect(store.apply(_episode).isWatched, isTrue);
  });

  test('settle drops an optimistic entry no event replaced', () {
    final store = WatchStateStore();
    addTearDown(store.dispose);

    final id = store.applyOptimisticWatched(_episode, watched: true)!;
    store.settleOptimistic(id);

    expect(store.patchForGlobalKey(_episode.globalKey), isNull);
  });

  test('optimistic marks follow the active client scope', () {
    final store = WatchStateStore();
    addTearDown(store.dispose);
    store.setActiveClientScopesByServer({'srv': 'srv/user-a'});

    store.applyOptimisticWatched(_episode, watched: true, cacheServerId: 'srv/user-a');

    expect(store.patchForGlobalKey(buildGlobalKey(ServerId('srv/user-a'), 'episode-1'))?.isWatched, isTrue);
    expect(store.apply(_episode).isWatched, isTrue);
  });

  test('items without a server id are skipped', () {
    final store = WatchStateStore();
    addTearDown(store.dispose);
    final orphan = testMediaItem(id: 'x', backend: MediaBackend.plex, kind: MediaKind.movie);

    expect(store.applyOptimisticWatched(orphan, watched: true), isNull);
  });
}
