import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/widgets/playback_container_scope.dart';

void main() {
  const collection = MediaItem.plex(id: 'col-1', kind: MediaKind.collection, title: 'Christmas', serverId: 'srv');
  const episode = MediaItem.plex(
    id: 'ep-1',
    kind: MediaKind.episode,
    title: 'A Very Special Episode',
    serverId: 'srv',
    grandparentId: 'show-1',
  );

  group('playsThroughContainerQueue (#3291)', () {
    test('an episode started inside a collection follows the collection', () {
      expect(playsThroughContainerQueue(container: collection, item: episode, isOffline: false), isTrue);
    });

    test('outside a collection the episode keeps its show queue', () {
      expect(playsThroughContainerQueue(container: null, item: episode, isOffline: false), isFalse);
    });

    test('downloads have no server queue to follow', () {
      expect(playsThroughContainerQueue(container: collection, item: episode, isOffline: true), isFalse);
    });

    test('movies and other kinds are unaffected', () {
      const movie = MediaItem.plex(id: 'mv-1', kind: MediaKind.movie, title: 'Movie', serverId: 'srv');
      expect(playsThroughContainerQueue(container: collection, item: movie, isOffline: false), isFalse);
    });

    test('a non-collection container or another server is ignored', () {
      const show = MediaItem.plex(id: 'show-1', kind: MediaKind.show, title: 'Show', serverId: 'srv');
      const foreign = MediaItem.plex(id: 'ep-2', kind: MediaKind.episode, title: 'Elsewhere', serverId: 'other');
      expect(playsThroughContainerQueue(container: show, item: episode, isOffline: false), isFalse);
      expect(playsThroughContainerQueue(container: collection, item: foreign, isOffline: false), isFalse);
    });
  });

  testWidgets('cards below the scope see its collection; cards outside do not', (tester) async {
    MediaItem? inside;
    MediaItem? outside;
    await tester.pumpWidget(
      Column(
        textDirection: TextDirection.ltr,
        children: [
          PlaybackContainerScope(
            container: collection,
            child: Builder(
              builder: (context) {
                inside = PlaybackContainerScope.maybeOf(context);
                return const SizedBox();
              },
            ),
          ),
          Builder(
            builder: (context) {
              outside = PlaybackContainerScope.maybeOf(context);
              return const SizedBox();
            },
          ),
        ],
      ),
    );

    expect(inside, same(collection));
    expect(outside, isNull);
  });
}
