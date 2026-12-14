import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_change_event.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/providers/discover_provider.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/data_aggregation_service.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/startup_network_gate.dart';
import 'package:plezy/utils/app_logger.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

class _GatedAggregation extends DataAggregationService {
  _GatedAggregation(super.serverManager);

  Completer<void> onDeckGate = Completer<void>();
  bool fail = false;

  @override
  Future<OnDeckAggregationResult> getOnDeckFromAllServers({
    int? limit,
    Set<String>? hiddenLibraryKeys,
    Set<String>? serverIds,
  }) async {
    await onDeckGate.future;
    if (fail) throw Exception('server unreachable');
    final item = testMediaItem(
      id: 'a',
      backend: MediaBackend.plex,
      kind: MediaKind.episode,
      title: 'a',
      serverId: 'server_1',
      serverName: 'Server',
    );
    return (
      items: [item],
      copies: const <String, List<MediaItem>>{},
      observedItems: const <ObservedRow>[],
      succeededServerIds: const {'server_1'},
      cancelledServerIds: const <String>{},
      failedServerIds: const <String>{},
    );
  }

  @override
  Future<HubAggregationResult> getHubsFromAllServers({
    int? limit,
    Set<String>? hiddenLibraryKeys,
    bool useGlobalHubs = true,
    bool includePlaybackHubs = true,
    Set<String>? serverIds,
  }) async {
    await onDeckGate.future;
    return (
      hubs: const <MediaHub>[],
      observedItems: const <ObservedRow>[],
      succeededServerIds: const {'server_1'},
      cancelledServerIds: const <String>{},
      failedServerIds: const <String>{},
    );
  }
}

class _Channel implements LibraryEventChannel {
  final _events = StreamController<LibraryChangeEvent>.broadcast();
  @override
  Stream<LibraryChangeEvent> get events => _events.stream;
  @override
  void start() {}
  @override
  void stop() {}
  @override
  void dispose() => unawaited(_events.close());
}

class _Client implements MediaServerClient {
  final _channel = _Channel();
  @override
  final Object authenticationSessionId = Object();
  @override
  LibraryEventChannel createLibraryEventChannel() => _channel;
  @override
  ServerId get serverId => ServerId('server_1');
  @override
  String? get serverName => 'Server';
  @override
  MediaBackend get backend => MediaBackend.plex;
  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _GatedAggregation aggregation;
  late MultiServerProvider multiServer;
  late HiddenLibrariesProvider hiddenLibraries;
  late LibrariesProvider libraries;
  late DiscoverProvider provider;
  var binding = false;

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    StartupNetworkGate.instance.resetForTest();
    MemoryLogOutput.clearLogs();
    setLoggerLevel(true);
    binding = false;
    final manager = MultiServerManager()..debugRegisterClientForTesting(_Client());
    aggregation = _GatedAggregation(manager);
    multiServer = MultiServerProvider(manager, aggregation);
    hiddenLibraries = HiddenLibrariesProvider();
    await hiddenLibraries.ensureInitialized();
    libraries = LibrariesProvider();
    provider = DiscoverProvider(
      multiServer,
      hiddenLibraries,
      libraries,
      profileId: 'profile-a',
      isProfileBinding: () => binding,
      syncSystemShelf: (_, _) async {},
    );
  });

  tearDown(() {
    provider.dispose();
    libraries.dispose();
    hiddenLibraries.dispose();
    multiServer.dispose();
    StartupNetworkGate.instance.resetForTest();
  });

  test('the first Home pass opens the startup gate only once it has settled', () async {
    StartupNetworkGate.instance.arm();
    final load = provider.load();
    await Future<void>.delayed(Duration.zero);
    expect(StartupNetworkGate.instance.isHolding, isTrue, reason: 'Home requests are still in flight');

    aggregation.onDeckGate.complete();
    await load;

    expect(provider.onDeck.map((i) => i.id), ['a']);
    expect(StartupNetworkGate.instance.isHolding, isFalse);
    final messages = MemoryLogOutput.getLogs().map((e) => e.message).toList();
    expect(messages, contains('Startup network gate: opened'));
  });

  test('a failed first pass still opens the gate', () async {
    StartupNetworkGate.instance.arm();
    aggregation.fail = true;
    aggregation.onDeckGate.complete();
    await provider.load();

    expect(provider.errorMessage, isNotNull);
    expect(StartupNetworkGate.instance.isHolding, isFalse);
  });

  test('a pass skipped while the profile binds leaves the gate closed', () async {
    StartupNetworkGate.instance.arm();
    binding = true;
    await provider.load();

    expect(StartupNetworkGate.instance.isHolding, isTrue);
  });
}
