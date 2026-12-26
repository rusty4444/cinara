import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/networks/network_brand.dart';
import 'package:plezy/networks/network_sections.dart';
import 'package:plezy/networks/network_shows.dart';
import 'package:plezy/utils/media_server_http_client.dart' show AbortController;
import 'package:plezy/services/plex_api_cache.dart';

import '../test_helpers/backend_client_fixtures.dart';

http.Response payload(Object data) =>
    http.Response(jsonEncode(data), 200, headers: {'content-type': 'application/json'});

void main() {
  MergedNetwork brand(List<String> studios) => MergedNetwork(
    'Example',
    NetworkBrand(names: const ['Example'], group: NetworkGroup.streaming, movieStudios: studios),
    const [],
  );

  test('Plex matches studio spellings once, combines safe values and isolates commas', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    PlexApiCache.initialize(db);
    final urls = <Uri>[];
    final client = testPlexClient(
      serverId: ServerId('s'),
      handler: (request) async {
        urls.add(request.url);
        return payload({
          'MediaContainer': {
            'Directory': [
              for (final name in ['A & B', 'Example, Inc.', 'Film']) {'title': name},
            ],
            'Metadata': [],
            'size': 0,
          },
        });
      },
    );
    addTearDown(client.close);
    final library = NetworkMovieLibrary(client, '42');
    Future<NetworkRow> row(List<String> names) =>
        loadNetworkRow(brand(names), (_) => client, AbortController(), movies: [library]);
    await row([]);
    expect(urls, isEmpty);
    await row(['a   & b', 'Film', 'absent']);
    expect(urls.first.path, '/library/sections/42/studio');
    expect(urls.last.queryParameters['studio'], 'A & B,Film');
    await row(['A & B', 'Example, Inc.', 'absent']);
    expect(urls, hasLength(4));
    expect(urls.skip(2).map((u) => u.queryParameters['studio']), unorderedEquals(['A & B', 'Example, Inc.']));
    expect(urls.any((u) => u.query.contains('%26')), isTrue);
    expect(urls.any((u) => u.query.contains('Example%2C')), isTrue);
    for (final url in urls.skip(1)) {
      expect(url.path, '/library/sections/42/all');
      expect(url.queryParameters['type'], '1');
      expect(url.queryParameters['sort'], 'audienceRating:desc');
      expect(url.queryParameters['X-Plex-Container-Size'], '20');
    }
  });

  test('Plex lists directories and filters the show section by key', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    PlexApiCache.initialize(db);
    final urls = <Uri>[];
    final client = testPlexClient(
      serverId: ServerId('s'),
      handler: (request) async {
        urls.add(request.url);
        return payload({
          'MediaContainer': {
            'Directory': [
              {'key': '81', 'title': 'Sky Atlantic '},
              {'title': 'bad'},
            ],
            'Metadata': [],
            'size': 0,
          },
        });
      },
    );
    addTearDown(client.close);
    final network = (await client.fetchLibraryNetworks('7')).single;
    expect(urls.single.path, '/library/sections/7/network');
    expect((network.serverId, network.libraryId, network.title), ('s', '7', 'Sky Atlantic'));
    await client.fetchLibraryPagedContent('7', query: network.shows(0, 200));
    expect(urls.last.path, '/library/sections/7/all');
    expect(urls.last.queryParameters, containsPair('type', '2'));
    expect(urls.last.queryParameters, containsPair('network', '81'));
    await loadNetworkRow(groupNetworks([network]).single.networks.single, (_) => client, AbortController());
    expect(urls.length, 3);
    expect(urls.last.queryParameters, containsPair('sort', 'audienceRating:desc'));
    expect(urls.last.queryParameters, containsPair('X-Plex-Container-Size', '20'));
  });

  for (final emby in [false, true]) {
    test('${emby ? "Emby" : "Jellyfin"} resolves movie studio IDs once per library', () async {
      final urls = <Uri>[];
      Future<http.Response> handler(http.Request request) async {
        urls.add(request.url);
        return payload({
          'Items': [
            if (request.url.path.endsWith('/Studios')) ...[
              {'Id': 'a', 'Name': 'A & B'},
              {'Id': 'b', 'Name': 'Example, Inc.'},
              {'Id': 'c', 'Name': 'Other'},
            ],
          ],
        });
      }

      final client = emby ? testEmbyClient(handler: handler) : testJellyfinClient(handler: handler);
      addTearDown(client.close);
      final library = NetworkMovieLibrary(client, 'films');
      await Future.wait([
        for (var i = 0; i < 2; i++)
          loadNetworkRow(brand(['a & b', 'Example,  INC.']), (_) => client, AbortController(), movies: [library]),
      ]);
      expect(urls, hasLength(3));
      expect(urls.first.path, endsWith('/Studios'));
      for (final url in urls) {
        expect(url.queryParameters['ParentId'], 'films');
        expect(url.queryParameters['IncludeItemTypes'], 'Movie');
      }
      for (final url in urls.skip(1)) {
        expect(url.queryParameters['StudioIds'], 'a,b');
        expect(url.queryParameters['SortBy'], 'CommunityRating');
        expect(url.queryParameters['SortOrder'], 'Descending');
        expect(url.queryParameters['Limit'], '20');
      }
    });

    test('${emby ? "Emby" : "Jellyfin"} scopes studios and series', () async {
      final urls = <Uri>[];
      Future<http.Response> handler(http.Request request) async {
        urls.add(request.url);
        return payload({
          'Items': urls.length == 1
              ? [
                  {'Id': 'abc', 'Name': 'Stan'},
                ]
              : [],
        });
      }

      final client = emby ? testEmbyClient(handler: handler) : testJellyfinClient(handler: handler);
      addTearDown(client.close);
      final network = (await client.fetchLibraryNetworks('7')).single;
      expect(urls.single.path, endsWith('/Studios'));
      expect(urls.single.queryParameters, containsPair('ParentId', '7'));
      expect(urls.single.queryParameters, containsPair('IncludeItemTypes', 'Series'));
      await client.fetchLibraryPagedContent('7', query: network.shows(0, 200));
      expect(urls.last.queryParameters, containsPair('StudioIds', 'abc'));
      expect(urls.last.queryParameters, containsPair('IncludeItemTypes', 'Series'));
      await loadNetworkRow(groupNetworks([network]).single.networks.single, (_) => client, AbortController());
      expect(urls.length, 3);
      expect(urls.last.queryParameters, containsPair('SortBy', 'CommunityRating'));
      expect(urls.last.queryParameters, containsPair('SortOrder', 'Descending'));
      expect(urls.last.queryParameters, containsPair('Limit', '20'));
    });
  }
}
