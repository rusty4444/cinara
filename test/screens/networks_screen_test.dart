import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/library_network.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/networks/network_sections.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/screens/network_detail_screen.dart';
import 'package:plezy/screens/networks_home_screen.dart';
import 'package:plezy/screens/networks_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/cinara_logo.dart';
import 'package:plezy/widgets/focusable_media_card.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/network_tile.dart';
import 'package:provider/provider.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/network_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    TvDetectionService.debugSetAppleTVOverride(true);
    NetworkLogo.debugLogoProviderOverride = (_) => const MissingNetworkLogo();
  });
  tearDown(() {
    TvDetectionService.debugSetAppleTVOverride(null);
    NetworkLogo.debugLogoProviderOverride = null;
  });
  void size(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  final rows = networkRows(['Netflix', 'Disney+', 'Unknown fixture']);
  for (final (shows, movies, count) in [
    (1, 0, '1 show'),
    (0, 1, '1 movie'),
    (0, 6, '6 movies'),
    (1, 1, '1 show · 1 movie'),
    (24, 6, '24 shows · 6 movies'),
  ]) {
    testWidgets('detail count: $count', (tester) async {
      size(tester);
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      await SettingsService.getInstance();
      addTearDown(SettingsService.resetForTesting);
      final titles = [
        ...sampleShows().take(shows),
        ...sampleShows(
          mixed: true,
        ).where((i) => i.kind == MediaKind.movie).take(movies).map((i) => i.copyWith(id: 'movie${i.id}')),
      ];
      await tester.pumpWidget(
        networkApp(
          NetworkDetailScreen(network: const MergedNetwork('Example', null, []), loadShows: () async => titles),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(count), findsOneWidget);
    });
  }

  for (final failing in ['none', 'Movie', 'Series', 'both']) {
    testWidgets('mixed network from separate servers, failing: $failing', (tester) async {
      size(tester);
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      await SettingsService.getInstance();
      addTearDown(SettingsService.resetForTesting);
      final libraries = LibrariesProvider();
      addTearDown(libraries.dispose);
      final requests = <Uri>[];
      final clients = [
        for (final type in ['Series', 'Movie'])
          testJellyfinClient(
            connection: testJellyfinConnection(machineId: type),
            handler: (request) async {
              final url = request.url;
              requests.add(url);
              final studios = url.path.endsWith('/Studios');
              if (!studios && (failing == type || failing == 'both')) return http.Response('{}', 400);
              final movie = type == 'Movie';
              final offset = url.queryParameters['StartIndex'] ?? '0';
              return http.Response(
                jsonEncode({
                  'Items': [
                    if (studios)
                      {'Id': 'studio$type', 'Name': 'Netflix'}
                    else
                      {
                        'Id': '$type$offset',
                        'Name': movie ? 'Film $offset' : 'Drama',
                        'Type': type,
                        'CommunityRating': movie ? 9 : 8,
                      },
                  ],
                  'TotalRecordCount': movie && !studios ? 2 : 1,
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            },
          ),
      ];
      await libraries.updateLibraryOrder([
        for (final client in clients)
          MediaLibrary(
            id: 'lib${client.serverId}',
            backend: MediaBackend.jellyfin,
            title: 'Library',
            kind: client == clients.first ? MediaKind.show : MediaKind.movie,
            serverId: client.serverId,
          ),
      ]);
      final cache = NetworkSessionCache();
      await tester.pumpWidget(
        networkApp(
          ChangeNotifierProvider.value(
            value: libraries,
            child: failing == 'none' ? NetworksHomeScreen(cache: cache) : NetworksScreen(cache: cache),
          ),
          clients: clients,
        ),
      );
      await tester.pumpAndSettle();
      if (failing == 'none') {
        expect(tester.widgetList<MediaCard>(find.byType(MediaCard)).map((card) => (card.item as MediaItem).kind), [
          MediaKind.movie,
          MediaKind.show,
        ]);
        expect(find.text('See all'), findsOneWidget);
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(NetworkDetailScreen), findsOneWidget);
      expect(requests.where((u) => u.path.endsWith('/Studios')), hasLength(2));
      if (failing == 'both') {
        expect(find.text('Retry'), findsOneWidget);
        return;
      }
      expect(find.text('Retry'), findsNothing);
      expect(
        find.text(switch (failing) {
          'Series' => '2 movies',
          'Movie' => '1 show',
          _ => '1 show · 2 movies',
        }),
        findsOneWidget,
      );
      expect(
        tester
            .widgetList<FocusableMediaCard>(find.byType(FocusableMediaCard))
            .map((card) => (card.item as MediaItem).title),
        [
          if (failing != 'Series') 'Drama',
          if (failing != 'Movie') ...['Film 0', 'Film 1'],
        ],
      );
    });
  }

  testWidgets('TV wall moves right, clamps across sections, opens and restores the tile', (tester) async {
    size(tester);
    await tester.pumpWidget(networkApp(NetworksScreen(cache: NetworkSessionCache(), loadNetworks: () async => rows)));
    await tester.pumpAndSettle();
    expect(find.text('Streaming'), findsOneWidget);
    expect(find.text('More networks'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'network:Netflix');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'network:Disney+');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'network:Unknown fixture');
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(NetworkDetailScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(NetworkDetailScreen))).pop();
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'network:Unknown fixture');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'network:Netflix');
  });

  testWidgets('two connected libraries merge studios and open the combined shows', (tester) async {
    size(tester);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    addTearDown(SettingsService.resetForTesting);
    final libraries = LibrariesProvider();
    addTearDown(libraries.dispose);
    final requests = <Uri>[];
    final clients = [
      for (final id in ['a', 'b'])
        testJellyfinClient(
          connection: testJellyfinConnection(machineId: id),
          handler: (request) async {
            requests.add(request.url);
            final studios = request.url.path.endsWith('/Studios');
            return http.Response(
              jsonEncode({
                'Items': [
                  if (studios)
                    {'Id': 'studio$id', 'Name': id == 'a' ? 'Example' : 'Example '}
                  else
                    {'Id': 'show$id', 'Name': 'Show $id', 'Type': 'Series'},
                ],
                'TotalRecordCount': 1,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          },
        ),
    ];
    await libraries.updateLibraryOrder([
      for (final client in clients)
        MediaLibrary(
          id: 'tv',
          backend: MediaBackend.jellyfin,
          title: 'TV',
          kind: MediaKind.show,
          serverId: client.serverId,
        ),
    ]);
    await tester.pumpWidget(
      networkApp(
        ChangeNotifierProvider.value(
          value: libraries,
          child: NetworksScreen(cache: NetworkSessionCache()),
        ),
        clients: clients,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Example'), findsOneWidget);
    expect(requests.where((r) => r.path.endsWith('/Studios')), hasLength(2));
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('2 shows'), findsOneWidget);
    expect(find.byType(FocusableMediaCard), findsNWidgets(2));
    expect(requests.map((r) => r.queryParameters['StudioIds']).nonNulls, unorderedEquals(['studioa', 'studiob']));
  });

  testWidgets('a large lazy grid keeps its focused row and offset on return', (tester) async {
    size(tester);
    final many = networkRows(List.generate(342, (i) => 'Station ${i.toString().padLeft(3, '0')}'));
    await tester.pumpWidget(networkApp(NetworksScreen(cache: NetworkSessionCache(), loadNetworks: () async => many)));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkTile).evaluate().length, lessThan(100));
    for (var i = 0; i < 10; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    final label = FocusManager.instance.primaryFocus?.debugLabel;
    // Six columns at 1920 wide (tiles cap at 340), so ten rows down is index 60.
    expect(label, 'network:Station 060');
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final offset = position.pixels;
    expect(offset, greaterThan(0));
    await press(tester, LogicalKeyboardKey.enter);
    Navigator.of(tester.element(find.byType(NetworkDetailScreen))).pop();
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, label);
    expect(position.pixels, closeTo(offset, 1));
  });

  testWidgets('second open paints cached sections while the refresh is pending', (tester) async {
    size(tester);
    final cache = NetworkSessionCache();
    await tester.pumpWidget(networkApp(NetworksScreen(cache: cache, loadNetworks: () async => rows)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    final pending = Completer<List<LibraryNetwork>>();
    await tester.pumpWidget(networkApp(NetworksScreen(cache: cache, loadNetworks: () => pending.future)));
    expect(find.text('Streaming'), findsOneWidget);
    expect(find.byType(CinaraLoadingLogo), findsNothing);
    pending.complete([]);
    await tester.pumpAndSettle();
    expect(find.text(t.networks.empty), findsOneWidget);
    expect(find.text(t.networks.hint), findsOneWidget);
  });

  testWidgets('a failed first load offers Retry', (tester) async {
    size(tester);
    var attempts = 0;
    await tester.pumpWidget(
      networkApp(
        NetworksScreen(
          cache: NetworkSessionCache(),
          loadNetworks: () async {
            if (attempts++ == 0) throw StateError('offline');
            return rows;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.retry));
    await tester.pumpAndSettle();
    expect(find.text('Streaming'), findsOneWidget);
  });

  testWidgets('detail displays the loaded count and media cards', (tester) async {
    size(tester);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    addTearDown(SettingsService.resetForTesting);
    await tester.pumpWidget(
      networkApp(
        NetworkDetailScreen(network: const MergedNetwork('Example', null, []), loadShows: () async => sampleShows()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('24 shows'), findsOneWidget);
    expect(find.byType(FocusableMediaCard), findsWidgets);
  });
}
