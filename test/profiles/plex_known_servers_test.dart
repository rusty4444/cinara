import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/exceptions/media_server_exceptions.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/profiles/active_profile_binder.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/plex_known_servers.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/plex_auth_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/utils/error_message_utils.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:plezy/utils/media_server_timeouts.dart';

import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  tearDown(() {
    debugKeepKnownPlexServersOverride = null;
    SignInRejectionReporter.debugReset();
  });

  group('classifyPlexResourceFetchError', () {
    MediaServerHttpException http(int? status, {MediaServerHttpErrorType type = MediaServerHttpErrorType.unknown}) =>
        MediaServerHttpException(type: type, statusCode: status);

    test('auth and cancellation keep their meaning either way', () {
      for (final keep in [true, false]) {
        expect(
          classifyPlexResourceFetchError(http(401), keepKnownServers: keep),
          PlexResourceFetchFailure.authRejected,
        );
        expect(
          classifyPlexResourceFetchError(http(403), keepKnownServers: keep),
          PlexResourceFetchFailure.authRejected,
        );
        expect(
          classifyPlexResourceFetchError(http(null, type: MediaServerHttpErrorType.cancelled), keepKnownServers: keep),
          PlexResourceFetchFailure.cancelled,
        );
        expect(
          classifyPlexResourceFetchError(
            http(null, type: MediaServerHttpErrorType.connectionError),
            keepKnownServers: keep,
          ),
          PlexResourceFetchFailure.unavailable,
        );
      }
    });

    test('a plex.tv outage keeps known servers only with the setting on', () {
      expect(classifyPlexResourceFetchError(http(503), keepKnownServers: true), PlexResourceFetchFailure.unavailable);
      expect(classifyPlexResourceFetchError(http(503), keepKnownServers: false), PlexResourceFetchFailure.failure);
      const unparseable = FormatException('<html>');
      expect(classifyPlexResourceFetchError(unparseable, keepKnownServers: true), PlexResourceFetchFailure.unavailable);
      expect(classifyPlexResourceFetchError(unparseable, keepKnownServers: false), PlexResourceFetchFailure.failure);
    });
  });

  group('resource owner fingerprint', () {
    test('matches only the token that fetched the list, and never stores the token', () {
      final fingerprint = plexResourceOwnerFingerprint('user-token-a');
      expect(fingerprint, isNot(contains('user-token-a')));
      expect(plexResourceListOwnedBy(storedFingerprint: fingerprint, userToken: 'user-token-a'), isTrue);
      expect(plexResourceListOwnedBy(storedFingerprint: fingerprint, userToken: 'user-token-b'), isFalse);
      expect(plexResourceListOwnedBy(storedFingerprint: null, userToken: 'user-token-a'), isFalse);
      expect(plexResourceListOwnedBy(storedFingerprint: '', userToken: 'user-token-a'), isFalse);
    });
  });

  group('Needs sign-in presentation', () {
    setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

    final rejected = MediaServerHttpException(type: MediaServerHttpErrorType.unknown, statusCode: 401);

    test('a 401 reads Needs sign-in with the setting on, Unable to load without it', () {
      debugKeepKnownPlexServersOverride = true;
      expect(localizedLoadErrorText(rejected, context: 'Movies'), t.errors.needsSignIn(context: 'Movies'));
      debugKeepKnownPlexServersOverride = false;
      expect(localizedLoadErrorText(rejected, context: 'Movies'), t.errors.unableToLoad(context: 'Movies'));
    });

    test('a 403 or an outage is not a sign-in rejection', () {
      expect(isSignInRejection(rejected), isTrue);
      expect(isSignInRejection(const MediaServerAuthException('expired')), isTrue);
      expect(
        isSignInRejection(MediaServerHttpException(type: MediaServerHttpErrorType.unknown, statusCode: 403)),
        isFalse,
      );
      expect(isSignInRejection(MediaServerHttpException(type: MediaServerHttpErrorType.connectionError)), isFalse);
    });

    test('a rejected browse request re-checks server health once per burst', () {
      fakeAsync((async) {
        debugKeepKnownPlexServersOverride = true;
        var checks = 0;
        void handler() => checks++;
        SignInRejectionReporter.install(handler);
        for (var i = 0; i < 3; i++) {
          localizedLoadErrorMessage(rejected, StackTrace.empty, context: 'Movies');
        }
        async.elapse(const Duration(seconds: 1));
        expect(checks, 1);

        debugKeepKnownPlexServersOverride = false;
        localizedLoadErrorMessage(rejected, StackTrace.empty, context: 'Movies');
        async.elapse(const Duration(seconds: 1));
        expect(checks, 1);
        SignInRejectionReporter.uninstall(handler);
      });
    });
  });

  group('binder keeps known servers while plex.tv is down', () {
    late AppDatabase db;
    late ConnectionRegistry connections;
    late ProfileConnectionRegistry profileConnections;
    late ProfileRegistry profiles;
    late PlexHomeService plexHome;
    late ActiveProfileProvider activeProfile;
    late StorageService storage;
    late _CapturingManager manager;
    late MultiServerProvider multiServerProvider;
    ActiveProfileBinder? binder;

    setUp(() async {
      resetSharedPreferencesForTest();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      connections = ConnectionRegistry(db);
      profileConnections = ProfileConnectionRegistry(db);
      profiles = ProfileRegistry(db);
      storage = await StorageService.getInstance();
      plexHome = PlexHomeService(
        connections: connections,
        profileConnections: profileConnections,
        storage: storage,
        plexHomeUserFetcher: (_) async => const [],
      );
      activeProfile = ActiveProfileProvider(
        registry: profiles,
        plexHome: plexHome,
        connections: connections,
        profileConnections: profileConnections,
        storage: storage,
      );
      manager = _CapturingManager();
      multiServerProvider = testMultiServerProvider(manager);
    });

    tearDown(() async {
      binder?.dispose();
      binder = null;
      multiServerProvider.dispose();
      manager.dispose();
      await activeProfile.resetForTesting();
      activeProfile.dispose();
      await plexHome.dispose();
      await db.close();
    });

    /// A local profile bound to a Plex account whose cached server list holds
    /// a shared server with its own PMS token (distinct from the user token).
    Future<void> prepare({required http.Client httpClient}) async {
      binder = ActiveProfileBinder(
        activeProfile: activeProfile,
        connections: connections,
        profileConnections: profileConnections,
        serverManager: manager,
        multiServerProvider: multiServerProvider,
        pinPrompt: (_, {String? errorMessage}) async => null,
        shouldDeferInitialBind: (_) async => false,
        plexAuth: PlexAuthService.forTesting(http: MediaServerHttpClient(client: httpClient)),
      );
      final account = PlexAccountConnection(
        id: 'plex.known',
        accountToken: 'account-token',
        clientIdentifier: 'client-id',
        accountLabel: 'Owner',
        servers: [_sharedServer()],
        createdAt: DateTime(2026, 1, 1),
      );
      await connections.upsert(account);
      final profile = Profile.local(id: 'local-known', displayName: 'Owner', createdAt: DateTime(2026, 1, 1));
      await profiles.upsert(profile);
      await storage.setActiveProfileId(profile.id);
      await activeProfile.initialize();
      await profileConnections.upsert(
        ProfileConnection(
          profileId: profile.id,
          connectionId: account.id,
          userToken: 'cached-user-token',
          userIdentifier: 'home-user-uuid',
        ),
      );
    }

    http.Client outage() => MockClient((request) async {
      if (request.url.path.endsWith('/switch')) return http.Response('{}', 503);
      return http.Response('<html>Service Unavailable</html>', 503, headers: {'content-type': 'text/html'});
    });

    test('reuses the shared server on its last token when the list was fetched by this user', () async {
      debugKeepKnownPlexServersOverride = true;
      await PlexResourceOwnerStore.record('plex.known', 'cached-user-token');
      await prepare(httpClient: outage());

      await binder!.rebindActive();

      expect(activeProfile.lastBindingSucceeded, isTrue);
      expect(manager.lastConnection?.servers.single.clientIdentifier, 'srv-shared');
      expect(manager.lastConnection?.servers.single.accessToken, 'shared-pms-token');
    });

    test('legacy behaviour (setting off) still hides it', () async {
      debugKeepKnownPlexServersOverride = false;
      await PlexResourceOwnerStore.record('plex.known', 'cached-user-token');
      await prepare(httpClient: outage());

      await binder!.rebindActive();

      expect(activeProfile.lastBindingSucceeded, isFalse);
      expect(manager.refreshCalls, 0);
    });

    test('a list fetched by another user is never reused', () async {
      debugKeepKnownPlexServersOverride = true;
      await PlexResourceOwnerStore.record('plex.known', 'other-home-user-token');
      await prepare(httpClient: outage());

      await binder!.rebindActive();

      expect(manager.lastConnection?.servers ?? const <PlexServer>[], isEmpty);
    });

    test('a successful refresh records which user the list belongs to', () async {
      debugKeepKnownPlexServersOverride = true;
      await prepare(
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode([_sharedServerJson(accessToken: 'fresh-pms-token')]),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );

      await binder!.rebindActive();

      final deadline = DateTime.now().add(const Duration(seconds: 2));
      String? owner;
      while (DateTime.now().isBefore(deadline)) {
        owner = await PlexResourceOwnerStore.read('plex.known');
        if (owner != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(plexResourceListOwnedBy(storedFingerprint: owner, userToken: 'cached-user-token'), isTrue);
    });
  });
}

PlexServer _sharedServer() => PlexServer(
  name: 'Friend Server',
  clientIdentifier: 'srv-shared',
  accessToken: 'shared-pms-token',
  connections: [
    PlexConnection(
      protocol: 'https',
      address: '203.0.113.9',
      port: 32400,
      uri: 'https://203-0-113-9.machine.plex.direct:32400',
      local: false,
      relay: false,
      ipv6: false,
    ),
  ],
  owned: false,
);

Map<String, dynamic> _sharedServerJson({required String accessToken}) => {
  'name': 'Friend Server',
  'clientIdentifier': 'srv-shared',
  'accessToken': accessToken,
  'owned': false,
  'provides': 'server',
  'connections': [
    {
      'protocol': 'https',
      'address': '203.0.113.9',
      'port': 32400,
      'uri': 'https://203-0-113-9.machine.plex.direct:32400',
      'local': false,
      'relay': false,
      'IPv6': false,
    },
  ],
};

class _CapturingManager extends MultiServerManager {
  int refreshCalls = 0;
  PlexAccountConnection? lastConnection;

  @override
  Future<Set<String>> refreshTokensForProfile(
    PlexAccountConnection connection, {
    required String profileId,
    Duration timeout = MediaServerTimeouts.perServerConnect,
  }) async {
    refreshCalls++;
    lastConnection = connection;
    return connection.servers.map((server) => server.clientIdentifier).toSet();
  }
}
