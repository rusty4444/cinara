import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/providers/theme_provider.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart' hide ThemeMode;
import 'package:plezy/services/supporter/supporter_mode.dart';
import 'package:plezy/services/supporter/supporter_service.dart';
import 'package:plezy/skins/interface_style.dart';
import 'package:plezy/skins/plezy3/plezy3_detail_view.dart';
import 'package:plezy/skins/plezy3/plezy3_home_view.dart';
import 'package:plezy/skins/plezy3/plezy3_library_bar.dart';
import 'package:plezy/skins/plezy3/plezy3_navigation_rail.dart';
import 'package:plezy/skins/plezy3/plezy3_player_controls.dart';
import 'package:plezy/skins/plezy3/plezy3_theme.dart';
import 'package:plezy/skins/plezy3/widgets/plezy3_cards.dart';
import 'package:plezy/skins/plezy3/widgets/plezy3_focusable.dart';
import 'package:plezy/theme/mono_tokens.dart';
import 'package:plezy/widgets/side_navigation_rail.dart';
import 'package:provider/provider.dart';

import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';
import 'plezy3_fixtures.dart';

Widget _host(Widget child, {Size size = const Size(1920, 1080)}) {
  return TranslationProvider(
    child: MaterialApp(
      theme: plezy3Theme(),
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: Plezy3Artwork(
          builder: fakeArtwork,
          child: Scaffold(body: child),
        ),
      ),
    ),
  );
}

Future<void> _setScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

String? _focusedLabel() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  group('InterfaceStyle setting', () {
    test('defaults to Classic and persists Plezy 3', () async {
      final settings = await SettingsService.getInstance();
      expect(settings.read(SettingsService.interfaceStyle), InterfaceStyle.classic);
      expect(InterfaceStyle.current, InterfaceStyle.classic);
      await settings.write(SettingsService.interfaceStyle, InterfaceStyle.plezy3);
      expect(InterfaceStyle.current, InterfaceStyle.plezy3);
      expect(InterfaceStyle.current.isPlezy3, isTrue);
    });

    testWidgets('InterfaceStyleScope rebuilds dependants when the setting changes', (tester) async {
      final settings = await SettingsService.getInstance();
      final seen = <InterfaceStyle>[];
      await tester.pumpWidget(
        InterfaceStyleScope(
          child: Builder(
            builder: (context) {
              seen.add(InterfaceStyle.of(context));
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(seen.last, InterfaceStyle.classic);
      await settings.write(SettingsService.interfaceStyle, InterfaceStyle.plezy3);
      await tester.pump();
      expect(seen.last, InterfaceStyle.plezy3);
    });

    testWidgets('InterfaceStyleOverride forces a style', (tester) async {
      late InterfaceStyle style;
      await tester.pumpWidget(
        InterfaceStyleOverride(
          style: InterfaceStyle.plezy3,
          child: Builder(
            builder: (context) {
              style = InterfaceStyle.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(style, InterfaceStyle.plezy3);
    });
  });

  group('Plezy 3 theme', () {
    test('palette is near-black with a white accent and dark text on it', () {
      final theme = plezy3Theme();
      expect(theme.scaffoldBackgroundColor, Plezy3Colors.background);
      expect(theme.colorScheme.primary, Colors.white);
      // White primary buttons carry dark text.
      expect(theme.colorScheme.onPrimary.computeLuminance(), lessThan(0.05));
      final t = theme.extension<MonoTokens>()!;
      expect(t.radiusSm, Plezy3Metrics.posterRadius);
      expect(t.radiusMd, Plezy3Metrics.cardRadius);
      expect(identical(plezy3Theme(), theme), isTrue, reason: 'cached');
    });

    test('ThemeProvider paints the skin theme while Plezy 3 is selected', () async {
      final settings = await SettingsService.getInstance();
      final supporter = SupporterService.forTesting(availability: SupporterAvailability.free);
      addTearDown(supporter.dispose);
      final provider = ThemeProvider(supporter: supporter);
      addTearDown(provider.dispose);
      await provider.reload();
      expect(provider.darkTheme.scaffoldBackgroundColor, isNot(Plezy3Colors.background));

      var notified = 0;
      provider.addListener(() => notified++);
      await settings.write(SettingsService.interfaceStyle, InterfaceStyle.plezy3);
      await Future<void>.delayed(Duration.zero);
      expect(notified, greaterThan(0));
      expect(identical(provider.darkTheme, plezy3Theme()), isTrue);
      expect(identical(provider.lightTheme, plezy3Theme()), isTrue);
      expect(provider.materialThemeMode, ThemeMode.dark);
      expect(provider.isDarkMode, isTrue);

      await settings.write(SettingsService.interfaceStyle, InterfaceStyle.classic);
      await Future<void>.delayed(Duration.zero);
      expect(identical(provider.darkTheme, plezy3Theme()), isFalse);
    });
  });

  group('cards', () {
    test('progress and captions', () {
      final episode = fakeContinueWatching.first;
      expect(plezy3Progress(episode), closeTo(0.12, 0.001));
      expect(plezy3Title(episode), 'Curb Your Enthusiasm');
      expect(plezy3Subtitle(episode), 'S9 E2 · The Pickle Gambit');
      final movie = fakeMovie('Arrival', 2016, watched: true);
      expect(plezy3Progress(movie), isNull);
      expect(plezy3Subtitle(movie), '2016');
    });

    testWidgets('poster card shows title, year and the watched tick', (tester) async {
      await _setScreen(tester);
      var selected = 0;
      await tester.pumpWidget(
        _host(
          Center(
            child: Plezy3PosterCard(item: fakeMovie('Arrival', 2016, watched: true), onSelect: () => selected++),
          ),
        ),
      );
      expect(find.text('Arrival'), findsOneWidget);
      expect(find.text('2016'), findsOneWidget);
      expect(find.byType(Plezy3WatchedBadge), findsOneWidget);
      await tester.tap(find.byType(Plezy3PosterCard));
      expect(selected, 1);
    });
  });

  group('home', () {
    testWidgets('builds Continue Watching, shortcuts and poster rows; D-pad moves through them', (tester) async {
      await _setScreen(tester);
      final key = GlobalKey<Plezy3HomeViewState>();
      final opened = <(String, bool)>[];
      var leftEdge = 0;
      var refreshed = 0;
      await tester.pumpWidget(
        _host(
          Plezy3HomeView(
            key: key,
            continueWatching: fakeContinueWatching,
            hubs: fakeHubs,
            shortcuts: [
              Plezy3HomeShortcut(label: 'Watch Together', icon: Symbols.group_rounded, onSelect: () {}),
              ...Plezy3HomeShortcut.forLibraries(fakeLibraries, (_) {}),
              Plezy3HomeShortcut(label: 'Refresh', icon: Symbols.refresh_rounded, onSelect: () => refreshed++),
            ],
            onOpenItem: (item, {required fromContinueWatching}) => opened.add((item.id, fromContinueWatching)),
            onLeftEdge: () => leftEdge++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Continue Watching'), findsOneWidget);
      expect(find.text('Recently Added in Movies'), findsOneWidget);
      expect(find.text('Watch Together'), findsOneWidget);
      expect(find.text('Movies'), findsOneWidget);
      expect(find.byType(Plezy3WideCard), findsWidgets);

      expect(key.currentState!.focusInitial(), isTrue);
      await tester.pumpAndSettle();
      expect(_focusedLabel(), 'plezy3_home_first_card');

      await _press(tester, LogicalKeyboardKey.select);
      expect(opened.single, (fakeContinueWatching.first.id, true));

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(leftEdge, 1, reason: 'Left from the first card goes to the sidebar');

      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.select);
      expect(opened.last, (fakeContinueWatching[1].id, true));

      await _press(tester, LogicalKeyboardKey.arrowDown);
      // Down from the cards lands in the shortcut row.
      final focusedPill = FocusManager.instance.primaryFocus!.context!.findAncestorWidgetOfExactType<Plezy3Focusable>();
      expect(focusedPill, isNotNull);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      expect(opened.last.$2, isFalse, reason: 'poster rows are not Continue Watching');
      expect(refreshed, 0);
    });

    testWidgets('empty error state offers Retry', (tester) async {
      await _setScreen(tester);
      var retried = 0;
      await tester.pumpWidget(
        _host(
          Plezy3HomeView(
            continueWatching: const [],
            hubs: const [],
            shortcuts: const [],
            errorMessage: 'Unable to load',
            onRetry: () => retried++,
            onOpenItem: (_, {required fromContinueWatching}) {},
          ),
        ),
      );
      expect(find.text('Unable to load'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(retried, 1);
    });
  });

  group('detail', () {
    testWidgets('shows the hero, next-episode Play, actions, file info, seasons and episodes', (tester) async {
      await _setScreen(tester);
      var played = 0;
      final seasons = <int>[];
      MediaItem? episode;
      await tester.pumpWidget(
        _host(
          Plezy3DetailView(
            title: fakeCurbShow.title!,
            background: const ColoredBox(color: Colors.black),
            metadataParts: const ['2000', 'TV-MA', 'Comedy'],
            score: '8.1',
            synopsis: fakeCurbShow.summary,
            playLabel: 'S9 E2',
            playIcon: Symbols.play_arrow_rounded,
            playSemanticLabel: 'Play S9 E2',
            onPlay: () => played++,
            actions: [
              Plezy3DetailAction(icon: Symbols.shuffle_rounded, tooltip: 'Shuffle', onSelect: () {}),
              Plezy3DetailAction(icon: Symbols.more_vert_rounded, tooltip: 'More', onSelect: () {}),
            ],
            fileInfo: '1080p · H.264 · AAC · Stereo',
            seasonLabels: const ['Season 9', 'Season 10'],
            onSeasonSelected: seasons.add,
            episodes: fakeCurbEpisodes,
            onEpisodeSelected: (e) => episode = e,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Curb Your Enthusiasm'), findsOneWidget);
      expect(find.text('2000  ·  TV-MA  ·  Comedy'), findsOneWidget);
      expect(find.text('8.1'), findsOneWidget);
      expect(find.text('S9 E2'), findsOneWidget);
      expect(find.text('1080p · H.264 · AAC · Stereo'), findsOneWidget);
      expect(find.text('Season 10'), findsOneWidget);

      // Play has initial focus.
      expect(_focusedLabel(), 'plezy3_detail_play');
      await _press(tester, LogicalKeyboardKey.select);
      expect(played, 1);

      // Down reaches the season chips; Right then Select picks Season 10.
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.select);
      expect(seasons, [1]);

      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      expect(episode, isNotNull);
      expect(find.textContaining('The Pickle Gambit'), findsWidgets);
      expect(find.text('1. Foisted!'), findsOneWidget);
    });
  });

  group('library bar', () {
    testWidgets('library and view chips open their pickers; Down hands off to the content', (tester) async {
      await _setScreen(tester);
      var libraryPicks = 0;
      var viewPicks = 0;
      var down = 0;
      final viewNode = FocusNode(debugLabel: 'view_chip');
      addTearDown(viewNode.dispose);
      await tester.pumpWidget(
        _host(
          Plezy3LibraryBar(
            libraryLabel: 'Movies',
            libraryIcon: Symbols.movie_rounded,
            viewLabel: 'Browse',
            viewFocusNode: viewNode,
            onPickLibrary: (_) => libraryPicks++,
            onPickView: (_) => viewPicks++,
            onNavigateDown: () => down++,
          ),
        ),
      );
      expect(find.text('Movies'), findsOneWidget);
      expect(find.text('Browse'), findsOneWidget);
      await tester.tap(find.text('Movies'));
      expect(libraryPicks, 1);
      viewNode.requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.select);
      expect(viewPicks, 1);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(down, 1);
    });
  });

  group('player', () {
    test('remaining label reads "-remaining · total"', () {
      expect(
        Plezy3SeekBar.remainingLabel(
          const Duration(minutes: 20, seconds: 51),
          const Duration(minutes: 23, seconds: 56),
        ),
        '-3:05 · 23:56',
      );
    });

    testWidgets('play disc activates from Select and pointer', (tester) async {
      await _setScreen(tester);
      var pressed = 0;
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        _host(
          Center(
            child: Plezy3PlayPauseButton(
              isPlaying: false,
              semanticLabel: 'Play',
              focusNode: node,
              onPressed: () => pressed++,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(Plezy3PlayPauseButton));
      node.requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.select);
      expect(pressed, 2);
    });
  });

  group('rail', () {
    Future<void> pumpRail(WidgetTester tester, {required bool expanded}) async {
      final nodes = [for (var i = 0; i < 3; i++) FocusNode(debugLabel: 'rail_$i')];
      final profile = FocusNode(debugLabel: 'rail_profile');
      addTearDown(() {
        for (final n in nodes) {
          n.dispose();
        }
        profile.dispose();
      });
      await tester.pumpWidget(
        _host(
          Align(
            alignment: Alignment.centerLeft,
            child: Plezy3NavigationRail(
              expanded: expanded,
              expandedWidth: 220,
              profileFocusNode: profile,
              onOpenSettings: () {},
              destinations: [
                for (final (i, label) in ['Home', 'Libraries', 'Search'].indexed)
                  Plezy3RailDestination(
                    id: label,
                    icon: Symbols.home_rounded,
                    label: label,
                    selected: i == 0,
                    onSelect: () {},
                    focusNode: nodes[i],
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('labels show only while expanded', (tester) async {
      await _setScreen(tester);
      await pumpRail(tester, expanded: false);
      expect(find.text('Libraries'), findsNothing);
      expect(tester.getSize(find.byType(Plezy3NavigationRail)).width, Plezy3Metrics.railCollapsedWidth);
      await pumpRail(tester, expanded: true);
      expect(find.text('Libraries'), findsOneWidget);
    });

    testWidgets('SideNavigationRail swaps to the Plezy 3 rail when the style changes', (tester) async {
      await _setScreen(tester);
      final settings = await SettingsService.getInstance();
      final librariesProvider = LibrariesProvider();
      addTearDown(librariesProvider.dispose);
      final hidden = HiddenLibrariesProvider();
      await hidden.ensureInitialized();
      addTearDown(hidden.dispose);
      final multiServer = testMultiServerProvider(MultiServerManager());
      addTearDown(multiServer.dispose);

      await tester.pumpWidget(
        TranslationProvider(
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
              ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hidden),
              ChangeNotifierProvider<MultiServerProvider>.value(value: multiServer),
            ],
            child: MaterialApp(
              theme: plezy3Theme(),
              home: InterfaceStyleScope(
                child: Scaffold(
                  body: SideNavigationRail(
                    selectedTab: NavigationTabId.discover,
                    onDestinationSelected: (_) {},
                    onLibrarySelected: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Plezy3NavigationRail), findsNothing);
      expect(find.byType(NavigationRailItem), findsWidgets);

      await settings.write(SettingsService.interfaceStyle, InterfaceStyle.plezy3);
      await tester.pumpAndSettle();
      expect(find.byType(Plezy3NavigationRail), findsOneWidget);
      expect(find.byType(NavigationRailItem), findsNothing);
      expect(find.byType(Plezy3ProfileButton), findsOneWidget, reason: 'Settings moves into the profile menu');

      await settings.write(SettingsService.interfaceStyle, InterfaceStyle.classic);
      await tester.pumpAndSettle();
      expect(find.byType(Plezy3NavigationRail), findsNothing);
    });
  });
}
