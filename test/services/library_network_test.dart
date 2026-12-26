import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/networks/network_sections.dart';
import 'package:plezy/networks/network_shows.dart';
import 'package:plezy/utils/media_server_http_client.dart' show AbortController;
import 'package:plezy/services/plex_api_cache.dart';

import '../test_helpers/backend_client_fixtures.dart';

http.Response payload(Object data) =>
    http.Response(jsonEncode(data), 200, headers: {'content-type': 'application/json'});

void main() {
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
