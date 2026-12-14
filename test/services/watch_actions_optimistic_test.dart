import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/providers/watch_state_store.dart';
import 'package:plezy/services/watch_actions.dart';
import 'package:plezy/utils/pending_continue_watching_removals.dart';
import 'package:plezy/utils/watch_state_notifier.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';

final _movie = testMediaItem(
  id: '42',
  backend: MediaBackend.plex,
  kind: MediaKind.movie,
  serverId: 'server-1',
  durationMs: 1000,
  viewOffsetMs: 300,
);

/// Each write waits on [gate] and then throws [error] when set.
class _FakeClient implements MediaServerClient {
  _FakeClient(this.gate);

  final Future<void> gate;
  Object? error;

  @override
  final ServerId serverId = ServerId('server-1');
  @override
  final String serverName = 'Server';

  Future<void> _write() async {
    await gate;
    final failure = error;
    if (failure != null) throw failure;
  }

  @override
  Future<void> markWatched(MediaItem item) => _write();

  @override
  Future<void> markUnwatched(MediaItem item) => _write();

  @override
  Future<void> removeFromContinueWatching(MediaItem item) => _write();

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(PendingContinueWatchingRemovals.instance.debugClear);

  Future<({BuildContext context, WatchStateStore store})> pumpHarness(WidgetTester tester, _FakeClient client) async {
    final servers = testMultiServer(clients: [client]);
    final store = WatchStateStore();
    addTearDown(store.dispose);
    late BuildContext captured;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<MultiServerProvider>.value(value: servers.provider),
          ChangeNotifierProvider<WatchStateStore>.value(value: store),
        ],
        child: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return (context: captured, store: store);
  }

  testWidgets('a refused optimistic mark shows immediately, then reverts', (tester) async {
    final response = Completer<void>();
    final client = _FakeClient(response.future)..error = StateError('refused');
    final harness = await pumpHarness(tester, client);

    Object? error;
    final future = WatchActions.setWatched(harness.context, _movie, watched: true, offline: false, optimistic: true)
        .catchError((Object e) {
          error = e;
          return WatchMarkOutcome.skipped;
        });
    await tester.pump();

    expect(harness.store.apply(_movie).isWatched, isTrue, reason: 'the UI updates before the server answers');

    response.complete();
    await tester.runAsync(() => future);
    await tester.pump();

    expect(error, isA<OptimisticActionReverted>());
    final fresh = harness.store.apply(_movie);
    expect(fresh.isWatched, isFalse);
    expect(fresh.viewOffsetMs, 300);
  });

  testWidgets('without the optimistic flag nothing changes before the server answers', (tester) async {
    final response = Completer<void>();
    final client = _FakeClient(response.future)..error = StateError('refused');
    final harness = await pumpHarness(tester, client);

    final future = WatchActions.setWatched(
      harness.context,
      _movie,
      watched: true,
      offline: false,
      optimistic: false,
    ).catchError((Object _) => WatchMarkOutcome.skipped);
    await tester.pump();

    expect(harness.store.apply(_movie).isWatched, isFalse);
    response.complete();
    await tester.runAsync(() => future);
  });

  testWidgets('optimistic Continue Watching removal hides first and restores on refusal', (tester) async {
    final response = Completer<void>();
    final client = _FakeClient(response.future)..error = StateError('refused');
    final harness = await pumpHarness(tester, client);
    final events = <WatchStateEvent>[];
    final subscription = WatchStateNotifier().stream.listen(events.add);
    addTearDown(subscription.cancel);

    Object? error;
    final future = WatchActions.removeFromContinueWatching(
      harness.context,
      _movie,
      optimistic: true,
    ).catchError((Object e) => error = e);
    await tester.pump();

    expect(PendingContinueWatchingRemovals.instance.contains(_movie.globalKey), isTrue);
    expect(events.map((e) => e.changeType), contains(WatchStateChangeType.removedFromContinueWatching));

    response.complete();
    await tester.runAsync(() => future);

    expect(error, isA<OptimisticActionReverted>());
    expect(PendingContinueWatchingRemovals.instance.contains(_movie.globalKey), isFalse);
  });

  testWidgets('a successful optimistic removal keeps filtering for the grace period', (tester) async {
    final harness = await pumpHarness(tester, _FakeClient(Future<void>.value()));

    await tester.runAsync(() => WatchActions.removeFromContinueWatching(harness.context, _movie, optimistic: true));

    expect(PendingContinueWatchingRemovals.instance.contains(_movie.globalKey), isTrue);
  });
}
