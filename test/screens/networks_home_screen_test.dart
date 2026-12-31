import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/library_network.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/mixins/refreshable.dart';
import 'package:plezy/navigation/main_screen_scope.dart';
import 'package:plezy/networks/network_brand_data.dart';
import 'package:plezy/networks/network_sections.dart';
import 'package:plezy/screens/network_detail_screen.dart';
import 'package:plezy/screens/networks_home_screen.dart';
import 'package:plezy/screens/networks_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/skins/interface_style.dart';
import 'package:plezy/skins/plezy3/widgets/plezy3_cards.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/cinara_logo.dart';
import 'package:plezy/widgets/hub_section.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/network_tile.dart';

import '../test_helpers/network_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  Future<void> setup(WidgetTester tester, {bool settings = true}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    if (settings) await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    TvDetectionService.debugSetAppleTVOverride(true);
    NetworkLogo.debugLogoProviderOverride = (_) => const MissingNetworkLogo();
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
      TvDetectionService.debugSetAppleTVOverride(null);
      NetworkLogo.debugLogoProviderOverride = null;
      SettingsService.resetForTesting();
    });
  }

  String? focus() => FocusManager.instance.primaryFocus?.debugLabel;
  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  testWidgets('ranked rows skip empty shows, move focus and share one list with the wall', (tester) async {
    await setup(tester);
    var loads = 0;
    await tester.pumpWidget(
      networkApp(
        NetworksHomeScreen(
          cache: NetworkSessionCache(),
          loadNetworks: () async {
            loads++;
            return networkRows(['ABC TV', 'HBO Max', 'Netflix']);
          },
          loadRow: (n) async => n.name == 'HBO Max' ? [] : sampleShows().take(4).toList(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widgetList<HubSection>(find.byType(HubSection)).map((h) => h.hub.title), ['Netflix', 'ABC TV']);
    expect(find.bySemanticsLabel('Netflix Originals'), findsOneWidget);
    expect(find.bySemanticsLabel('ABC TV'), findsOneWidget);
    expect(find.text('Originals'), findsOneWidget);
    expect(find.text('See all'), findsNothing);
    expect(find.byType(MediaCard), findsWidgets);
    expect(focus(), 'hub_network:Netflix');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focus(), 'all_networks');
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(NetworksScreen), findsOneWidget);
    expect(loads, 1);
    expect(focus(), 'network:Netflix');
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(NetworksScreen), findsNothing);
    expect(focus(), 'all_networks');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focus(), 'hub_network:Netflix');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focus(), 'hub_network:ABC TV');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focus(), 'hub_network:Netflix');
  });

  testWidgets('each row starts at its first card and keeps its own place without sliding', (tester) async {
    await setup(tester);
    final entries = networkRows(networkBrands.where((b) => b.rank != null).map((b) => b.names.first));
    final names = featuredNetworks(groupNetworks(entries)).map((n) => n.name).toList();
    await tester.pumpWidget(
      networkApp(
        NetworksHomeScreen(
          cache: NetworkSessionCache(),
          loadNetworks: () async => entries,
          loadRow: (_) async => sampleShows(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double offset(String name) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byWidgetPredicate((w) => w is HubSection && w.hub.title == name),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels;

    for (var i = 0; i < 20; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    final scrolled = offset(names.first);
    expect(scrolled, greaterThan(0));

    // Far enough down that the first row is disposed.
    for (final name in names.skip(1).take(6)) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(focus(), 'hub_network:$name');
      expect(offset(name), 0);
      await tester.pumpAndSettle();
      expect(offset(name), 0);
    }
    expect(find.byWidgetPredicate((w) => w is HubSection && w.hub.title == names.first), findsNothing);

    for (var i = 0; i < 5; i++) {
      await press(tester, LogicalKeyboardKey.arrowUp);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(focus(), 'hub_network:${names.first}');
    expect(offset(names.first), scrolled);
    await tester.pumpAndSettle();
    expect(offset(names.first), scrolled);
  });

  testWidgets('tab hand-off reaches a card and Left and Back return to the sidebar', (tester) async {
    await setup(tester);
    var handoffs = 0;
    await tester.pumpWidget(
      networkApp(
        MainScreenFocusScope(
          sideNavigationWidth: 80,
          focusSidebar: () => handoffs++,
          child: NetworksHomeScreen(
            cache: NetworkSessionCache(),
            loadNetworks: () async => networkRows(['Netflix']),
            loadRow: (_) async => sampleShows(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tab = tester.state(find.byType(NetworksHomeScreen)) as FocusableTab;
    tab.focusActiveTabIfReady();
    await tester.pumpAndSettle();
    expect(focus(), 'hub_network:Netflix');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(handoffs, 1);
    await press(tester, LogicalKeyboardKey.escape);
    expect(handoffs, 2);
  });

  testWidgets('See all opens the network and returns to the same card', (tester) async {
    await setup(tester);
    await tester.pumpWidget(
      networkApp(
        NetworksHomeScreen(
          cache: NetworkSessionCache(),
          loadNetworks: () async => networkRows(['Netflix']),
          loadRow: (_) async => sampleShows(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 20; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(find.text('See all').hitTestable(), findsOneWidget);
    final before = tester.getRect(find.text('See all'));
    await press(tester, LogicalKeyboardKey.enter);
    expect(tester.widget<NetworkDetailScreen>(find.byType(NetworkDetailScreen)).network.name, 'Netflix');
    Navigator.of(tester.element(find.byType(NetworkDetailScreen))).pop();
    await tester.pumpAndSettle();
    expect(focus(), 'hub_network:Netflix');
    expect(tester.getRect(find.text('See all')), before);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(NetworkDetailScreen), findsOneWidget);
  });

  testWidgets('lazy rows reserve their height and never run more than three loads', (tester) async {
    await setup(tester);
    final gate = Completer<void>();
    var active = 0, peak = 0, loads = 0;
    final rows = networkRows(networkBrands.where((b) => b.rank != null).map((b) => b.names.first));
    await tester.pumpWidget(
      networkApp(
        NetworksHomeScreen(
          cache: NetworkSessionCache(),
          loadNetworks: () async => rows,
          loadRow: (_) async {
            loads++;
            active++;
            if (active > peak) peak = active;
            await gate.future;
            active--;
            return sampleShows();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(active, 3);
    expect(find.byType(MediaCard), findsNothing);
    expect(find.byType(CinaraLoadingLogo), findsNothing);
    final height = tester.getSize(find.byType(HubSection).first).height;
    expect(height, greaterThan(200));
    await tester.drag(find.byType(ListView).first, const Offset(0, -520));
    await tester.pumpAndSettle();
    expect(loads, 3);
    gate.complete();
    await tester.pumpAndSettle();
    expect(peak, 3);
    expect(loads, greaterThan(3));
    expect(loads, lessThan(24));
    expect(tester.getSize(find.byType(HubSection).first).height, height);
  });

  testWidgets('D-pad crosses lazy boundaries and unavailable rows in both directions', (tester) async {
    await setup(tester);
    final entries = networkRows(networkBrands.where((b) => b.rank != null).map((b) => b.names.first));
    final names = featuredNetworks(groupNetworks(entries)).map((n) => n.name).toList();
    expect(names.take(6), ['Netflix', 'Disney+', 'HBO Max', 'Max', 'Prime Video', 'Apple TV']);
    final failed = names.sublist(2, 5);
    await tester.pumpWidget(
      networkApp(
        NetworksHomeScreen(
          cache: NetworkSessionCache(),
          loadNetworks: () async => entries,
          loadRow: (n) async {
            if (failed.contains(n.name)) throw StateError('unavailable');
            return sampleShows().take(2).toList();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    names.removeWhere(failed.contains);
    for (final name in names.skip(1)) {
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focus(), 'hub_network:$name');
    }
    for (final name in names.reversed.skip(1)) {
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focus(), 'hub_network:$name');
    }
  });

  testWidgets('second open paints cached shows during both pending refreshes', (tester) async {
    await setup(tester);
    final cache = NetworkSessionCache();
    final rows = networkRows(['Netflix']);
    final pending = Completer<List<LibraryNetwork>>();
    final shows = Completer<List<MediaItem>>();
    await tester.pumpWidget(
      networkApp(NetworksHomeScreen(cache: cache, loadNetworks: () async => rows, loadRow: (_) async => sampleShows())),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      networkApp(NetworksHomeScreen(cache: cache, loadNetworks: () => pending.future, loadRow: (_) => shows.future)),
    );
    expect(find.byType(CinaraLoadingLogo), findsNothing);
    expect(find.text('After Midnight'), findsOneWidget);
    pending.complete(rows);
    await tester.pumpAndSettle();
    expect(find.text('After Midnight'), findsOneWidget);
    shows.complete(sampleShows().skip(1).toList());
    await tester.pumpAndSettle();
    expect(find.text('After Midnight'), findsNothing);
  });

  testWidgets('failed row stays in place and retries on the next open', (tester) async {
    await setup(tester);
    final cache = NetworkSessionCache();
    var attempts = 0;
    Widget page() => networkApp(
      NetworksHomeScreen(
        cache: cache,
        loadNetworks: () async => networkRows(['Netflix', 'ABC TV']),
        loadRow: (n) async {
          if (n.name == 'Netflix' && attempts++ == 0) throw StateError('offline');
          return sampleShows();
        },
      ),
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.byType(HubSection), findsNWidgets(2));
    expect(focus(), 'hub_network:ABC TV');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(focus(), 'hub_network:Netflix');
  });

  testWidgets('Modern uses home poster cards', (tester) async {
    await setup(tester);
    await tester.pumpWidget(
      networkApp(
        InterfaceStyleOverride(
          style: InterfaceStyle.plezy3,
          child: NetworksHomeScreen(
            cache: NetworkSessionCache(),
            loadNetworks: () async => networkRows(['Netflix', 'ABC TV']),
            loadRow: (_) async => sampleShows(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Plezy3PosterCard), findsWidgets);
    expect(focus(), 'poster:Netflix');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focus(), 'poster:ABC TV');
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focus(), 'all_networks');
  });

  testWidgets('unranked rows render with default settings', (tester) async {
    await setup(tester, settings: false);
    await tester.pumpWidget(
      networkApp(
        NetworksHomeScreen(
          cache: NetworkSessionCache(),
          loadNetworks: () async => networkRows(['Local channel']),
          loadRow: (_) async => sampleShows().take(1).toList(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Local channel'), findsOneWidget);
    expect(find.text('After Midnight'), findsOneWidget);
  });
}
