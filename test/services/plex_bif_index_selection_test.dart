import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_part_timeline.dart';
import 'package:plezy/services/plex_client.dart';
import 'package:plezy/services/plex_mappers.dart';

/// The scrub preview must request only BIF indexes the server actually
/// generated (the part's `indexes` attribute), the way the official Plex
/// Samsung app reads it — a hardcoded `sd` request silently 404s on parts
/// whose server only generated `hd`, leaving the timeline without thumbnails.
void main() {
  group('selectBifIndex', () {
    test('no indexes means no preview request', () {
      expect(PlexClient.selectBifIndex(null), isNull);
      expect(PlexClient.selectBifIndex(''), isNull);
      expect(PlexClient.selectBifIndex(' , '), isNull);
    });

    test('prefers sd when listed, whatever the order', () {
      expect(PlexClient.selectBifIndex('sd'), 'sd');
      expect(PlexClient.selectBifIndex('sd,hd'), 'sd');
      expect(PlexClient.selectBifIndex('hd,sd'), 'sd');
      expect(PlexClient.selectBifIndex(' hd , sd '), 'sd');
    });

    test('falls back to hd when sd was not generated', () {
      expect(PlexClient.selectBifIndex('hd'), 'hd');
    });

    test('uses whatever index is listed when neither sd nor hd', () {
      expect(PlexClient.selectBifIndex('custom'), 'custom');
    });
  });

  group('indexes flow through the playback mapping', () {
    Map<String, dynamic> metadata(String? indexes, {int partId = 134458}) => {
      'Media': [
        {
          'id': 7,
          'Part': [
            {
              'id': partId,
              'key': '/library/parts/$partId/file.mkv',
              'duration': 2700000,
              'file': '/media/movie.mkv',
              if (indexes != null) 'indexes': indexes,
            },
          ],
        },
      ],
    };

    test('the open part carries its indexes into MediaSourceInfo', () {
      final source = plexMediaSourceInfoFromCacheJson(metadata('hd'));
      expect(source, isNotNull);
      expect(source!.partId, 134458);
      expect(source.partIndexes, 'hd');
    });

    test('a part without indexes maps to null, not a guess', () {
      final source = plexMediaSourceInfoFromCacheJson(metadata(null));
      expect(source!.partIndexes, isNull);
    });

    test('stacked spans keep each part\'s indexes', () {
      final json = {
        'Media': [
          {
            'id': 7,
            'Part': [
              {'id': 1, 'key': '/library/parts/1/file.mkv', 'duration': 1500000, 'indexes': 'sd,hd'},
              {'id': 2, 'key': '/library/parts/2/file.mkv', 'duration': 1200000, 'indexes': 'hd'},
            ],
          },
        ],
      };
      final source = plexMediaSourceInfoFromCacheJson(json);
      final timeline = source!.partTimeline;
      expect(timeline, isNotNull);
      expect(timeline!.parts.map((p) => p.indexes), ['sd,hd', 'hd']);
    });
  });
}