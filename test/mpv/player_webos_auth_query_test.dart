import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/player/platform/player_webos.dart';

void main() {
  group('PlayerWebos.withAuthQuery', () {
    test('no headers leaves the URL alone', () {
      final uri = PlayerWebos.withAuthQuery('https://s.example.com/v.mkv?x=1', null);
      expect(uri.toString(), 'https://s.example.com/v.mkv?x=1');
    });

    test('Plex token header moves into the query', () {
      final uri = PlayerWebos.withAuthQuery('https://plex.example.com/library/parts/1/file.mkv', {
        'X-Plex-Token': 'abc',
        'X-Plex-Client-Identifier': 'id',
      });
      expect(uri.queryParameters, {'X-Plex-Token': 'abc'});
    });

    test('an existing Plex token in the query wins', () {
      final uri = PlayerWebos.withAuthQuery('https://p.example.com/a?X-Plex-Token=keep', {'X-Plex-Token': 'other'});
      expect(uri.queryParameters['X-Plex-Token'], 'keep');
    });

    test('Jellyfin Authorization header token becomes api_key', () {
      final uri = PlayerWebos.withAuthQuery('https://jf.example.com/Videos/1/stream?static=true', {
        'Authorization': 'MediaBrowser Client="Cinara", Device="TV", DeviceId="d", Version="2.30.0", Token="tok"',
      });
      expect(uri.queryParameters, {'static': 'true', 'api_key': 'tok'});
    });

    test('Emby token header becomes api_key unless one is present', () {
      expect(
        PlayerWebos.withAuthQuery('https://e.example.com/v', {'X-Emby-Token': 't'}).queryParameters['api_key'],
        't',
      );
      expect(
        PlayerWebos.withAuthQuery('https://e.example.com/v?api_key=keep', {
          'X-Emby-Token': 't',
        }).queryParameters['api_key'],
        'keep',
      );
    });
  });
}
