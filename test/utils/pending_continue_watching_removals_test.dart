import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/utils/pending_continue_watching_removals.dart';

import '../test_helpers/media_items.dart';

void main() {
  final pending = PendingContinueWatchingRemovals.instance;
  tearDown(pending.debugClear);

  final a = testMediaItem(id: 'a', backend: MediaBackend.plex, kind: MediaKind.episode, serverId: 'srv');
  final b = testMediaItem(id: 'b', backend: MediaBackend.plex, kind: MediaKind.episode, serverId: 'srv');

  test('filter returns the same list when nothing is pending', () {
    final rows = [a, b];
    expect(identical(pending.filter(rows), rows), isTrue);
  });

  test('pending rows are filtered until released', () {
    pending.add(a.globalKey);
    expect(pending.filter([a, b]), [b]);
    pending.release(a.globalKey);
    expect(pending.filter([a, b]), [a, b]);
  });

  test('a delayed release keeps filtering for the grace period', () {
    fakeAsync((async) {
      pending.add(a.globalKey);
      pending.release(a.globalKey, after: const Duration(seconds: 5));
      expect(pending.contains(a.globalKey), isTrue);
      async.elapse(const Duration(seconds: 4));
      expect(pending.contains(a.globalKey), isTrue);
      async.elapse(const Duration(seconds: 2));
      expect(pending.contains(a.globalKey), isFalse);
    });
  });

  test('adding again cancels an earlier delayed release', () {
    fakeAsync((async) {
      pending.add(a.globalKey);
      pending.release(a.globalKey, after: const Duration(seconds: 5));
      pending.add(a.globalKey);
      async.elapse(const Duration(seconds: 10));
      expect(pending.contains(a.globalKey), isTrue);
    });
  });
}
