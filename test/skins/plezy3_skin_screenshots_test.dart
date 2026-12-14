// Review screenshots of the Plezy 3 skin at 1920×1080.
//
// Every scene builds (and is checked) on each run. PNGs are written only when
// PLEZY_SKIN_SHOTS is set, to that directory or, for "1", docs/skin-plezy3:
//
//   PLEZY_SKIN_SHOTS=1 flutter test test/skins/plezy3_skin_screenshots_test.dart
//
// Real Roboto and Material Symbols fonts are loaded so the captures read like
// the app (the test default font draws boxes); artwork is placeholder.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/skins/plezy3/plezy3_detail_view.dart';
import 'package:plezy/skins/plezy3/plezy3_home_view.dart';
import 'package:plezy/skins/plezy3/plezy3_library_bar.dart';
import 'package:plezy/skins/plezy3/plezy3_navigation_rail.dart';
import 'package:plezy/skins/plezy3/plezy3_player_controls.dart';
import 'package:plezy/skins/plezy3/plezy3_theme.dart';
import 'package:plezy/skins/plezy3/widgets/plezy3_cards.dart';
import 'package:plezy/skins/plezy3/widgets/plezy3_controls.dart';
import 'package:plezy/widgets/video_controls/video_control_button.dart';

import '../test_helpers/prefs.dart';
import 'plezy3_fixtures.dart';

const _size = Size(1920, 1080);
final _boundaryKey = GlobalKey();

String? get _outputDir {
  final value = Platform.environment['PLEZY_SKIN_SHOTS'];
  if (value == null || value.isEmpty) return null;
  return value == '1' ? 'docs/skin-plezy3' : value;
}

/// The `lib/` directory of [package], from the package config `flutter test`
/// runs with (the test isolate cannot resolve package URIs itself).
Uri? _packageLibUri(String package) {
  final config = File('.dart_tool/package_config.json');
  if (!config.existsSync()) return null;
  final packages = (jsonDecode(config.readAsStringSync()) as Map<String, dynamic>)['packages'] as List<dynamic>;
  for (final entry in packages.cast<Map<String, dynamic>>()) {
    if (entry['name'] != package) continue;
    final root = Uri.parse(entry['rootUri'] as String);
    final base = root.isAbsolute ? root : config.absolute.uri.resolveUri(root);
    final withSlash = base.path.endsWith('/') ? base : base.replace(path: '${base.path}/');
    return withSlash.resolve(entry['packageUri'] as String? ?? 'lib/');
  }
  return null;
}

Future<void> _loadFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final dir = '$flutterRoot/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final name in ['Regular', 'Medium', 'Bold', 'Black']) {
      final file = File('$dir/Roboto-$name.ttf');
      if (file.existsSync()) roboto.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await roboto.load();
  }
  final symbolsUri = _packageLibUri('material_symbols_icons');
  if (symbolsUri != null) {
    final file = File.fromUri(symbolsUri.resolve('fonts/MaterialSymbolsRounded.ttf'));
    if (file.existsSync()) {
      final loader = FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded')
        ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      await loader.load();
    }
  }
}

Widget _app(Widget child) {
  return TranslationProvider(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: plezy3Theme().copyWith(platform: TargetPlatform.android),
      home: Plezy3Artwork(
        builder: fakeArtwork,
        child: RepaintBoundary(
          key: _boundaryKey,
          child: Scaffold(backgroundColor: Plezy3Colors.background, body: child),
        ),
      ),
    ),
  );
}

Future<void> _capture(WidgetTester tester, String name) async {
  final dir = _outputDir;
  if (dir == null) return;
  final boundary = _boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Widget _rail({bool expanded = false, int selected = 0, List<FocusNode>? nodes, FocusNode? profile}) {
  final labels = ['Home', 'Libraries', 'Live TV', 'Downloads', 'Search'];
  final icons = [
    Symbols.home_rounded,
    Symbols.video_library_rounded,
    Symbols.live_tv_rounded,
    Symbols.download_rounded,
    Symbols.search_rounded,
  ];
  return Plezy3NavigationRail(
    expanded: expanded,
    expandedWidth: 220,
    profileFocusNode: profile ?? FocusNode(),
    onOpenSettings: () {},
    destinations: [
      for (var i = 0; i < labels.length; i++)
        Plezy3RailDestination(
          id: labels[i],
          icon: icons[i],
          label: labels[i],
          selected: i == selected,
          onSelect: () {},
          focusNode: nodes?[i] ?? FocusNode(),
        ),
    ],
  );
}

Widget _home(GlobalKey<Plezy3HomeViewState> key) => Plezy3HomeView(
  key: key,
  continueWatching: fakeContinueWatching,
  hubs: fakeHubs,
  shortcuts: [
    Plezy3HomeShortcut(label: 'Watch Together', icon: Symbols.group_rounded, onSelect: () {}),
    ...Plezy3HomeShortcut.forLibraries(fakeLibraries, (_) {}),
    Plezy3HomeShortcut(label: 'Refresh', icon: Symbols.refresh_rounded, onSelect: () {}),
  ],
  onOpenItem: (_, {required fromContinueWatching}) {},
);

Widget _detail() => Plezy3DetailView(
  title: fakeCurbShow.title!,
  background: fakeArtworkBackdrop,
  metadataParts: const ['2000', 'TV-MA', 'Comedy'],
  score: '8.1',
  synopsis: fakeCurbShow.summary,
  playLabel: 'S9 E2',
  playIcon: Symbols.resume_rounded,
  playSemanticLabel: 'Resume S9 E2',
  onPlay: () {},
  actions: [
    Plezy3DetailAction(icon: Symbols.shuffle_rounded, tooltip: 'Shuffle', onSelect: () {}),
    Plezy3DetailAction(icon: Symbols.download_rounded, tooltip: 'Download', onSelect: () {}),
    Plezy3DetailAction(icon: Symbols.visibility_rounded, tooltip: 'Mark as watched', onSelect: () {}),
    Plezy3DetailAction(icon: Symbols.more_vert_rounded, tooltip: 'More', onSelect: () {}),
  ],
  fileInfo: '1080p · H.264 · AAC · Stereo · Subtitles off',
  seasonLabels: const ['Season 9', 'Season 10'],
  onSeasonSelected: (_) {},
  episodes: fakeCurbEpisodes,
  onEpisodeSelected: (_) {},
  onBack: () {},
);

final Widget fakeArtworkBackdrop = Builder(
  builder: (context) => fakeArtwork(context, fakeCurbShow, Plezy3ArtworkKind.backdrop),
);

Widget _library(FocusNode first) {
  const columns = 7;
  const gap = 26.0;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _rail(selected: 1),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Plezy3Metrics.contentInset - 8, 28, 40, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Plezy3LibraryBar(
                      libraryLabel: 'Movies',
                      libraryIcon: Symbols.movie_rounded,
                      viewLabel: 'Browse',
                      onPickLibrary: (_) {},
                      onPickView: (_) {},
                    ),
                  ),
                  const Plezy3RoundIconButton(icon: Symbols.shuffle_rounded, tooltip: 'Shuffle', size: 52),
                  const SizedBox(width: 12),
                  const Plezy3RoundIconButton(icon: Symbols.refresh_rounded, tooltip: 'Refresh', size: 52),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Plezy3Pill(label: 'Movies', icon: Symbols.category_rounded, height: 46, onSelect: () {}),
                  const SizedBox(width: 12),
                  Plezy3Pill(label: 'Filters', icon: Symbols.filter_alt_rounded, height: 46, onSelect: () {}),
                  const SizedBox(width: 12),
                  Plezy3Pill(label: 'Title', icon: Symbols.sort_rounded, height: 46, onSelect: () {}),
                ],
              ),
              const SizedBox(height: 24),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(4),
                      child: Wrap(
                        spacing: gap - 2,
                        runSpacing: 24,
                        children: [
                          for (final (i, item) in fakeLibraryMovies.indexed)
                            Plezy3PosterCard(item: item, width: width - 2, focusNode: i == 0 ? first : null),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

Widget _player(FocusNode playNode) {
  Widget icon(IconData data, {double size = 30, Color color = Colors.white}) =>
      VideoControlButton(icon: data, iconSize: size, color: color, semanticLabel: '', onPressed: () {});
  const position = Duration(minutes: 9, seconds: 5);
  const duration = Duration(minutes: 23, seconds: 56);
  return Stack(
    fit: StackFit.expand,
    children: [
      Builder(builder: (context) => fakeArtwork(context, fakeRecentMovies.first, Plezy3ArtworkKind.wide)),
      Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(32, 36, 32, 36),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xE6000000), Color(0x00000000)],
              ),
            ),
            child: Row(
              children: [
                icon(Symbols.arrow_back_rounded, size: 34),
                const SizedBox(width: 16),
                const Text(
                  'Cosmos Laundromat',
                  style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const Spacer(),
          Plezy3PlayerBottomBar(
            seekBar: Plezy3SeekBar(
              position: position,
              duration: duration,
              slider: Slider(value: position.inSeconds / duration.inSeconds, onChanged: (_) {}),
            ),
            leading: [
              icon(Symbols.skip_previous_rounded, color: Colors.white54),
              icon(Symbols.fast_rewind_rounded),
              icon(Symbols.replay_10_rounded),
            ],
            playButton: Plezy3PlayPauseButton(
              isPlaying: false,
              semanticLabel: 'Play',
              focusNode: playNode,
              onPressed: () {},
            ),
            trailing: [
              icon(Symbols.forward_10_rounded),
              icon(Symbols.fast_forward_rounded),
              icon(Symbols.skip_next_rounded),
            ],
            rightControls: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon(Symbols.subtitles_rounded),
                icon(Symbols.music_note_rounded),
                icon(Symbols.tune_rounded),
                icon(Symbols.list_rounded),
              ],
            ),
          ),
        ],
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await _loadFonts();
  });

  setUp(resetSharedPreferencesForTest);

  Future<void> setScreen(WidgetTester tester) async {
    tester.view.physicalSize = _size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('home', (tester) async {
    await setScreen(tester);
    final key = GlobalKey<Plezy3HomeViewState>();
    await tester.pumpWidget(
      _app(
        Row(
          children: [
            _rail(),
            Expanded(child: _home(key)),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(key.currentState!.focusInitial(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Continue Watching'), findsOneWidget);
    await _capture(tester, 'home');

    // Down twice: into the shortcut pills, then the first poster row.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _capture(tester, 'home-shortcuts');
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _capture(tester, 'home-posters');
  });

  testWidgets('rail expanded', (tester) async {
    await setScreen(tester);
    final nodes = [for (var i = 0; i < 5; i++) FocusNode()];
    final key = GlobalKey<Plezy3HomeViewState>();
    await tester.pumpWidget(
      _app(
        Stack(
          children: [
            Padding(padding: const EdgeInsets.only(left: 220), child: _home(key)),
            _rail(expanded: true, nodes: nodes),
          ],
        ),
      ),
    );
    nodes[1].requestFocus();
    await tester.pumpAndSettle();
    expect(find.text('Libraries'), findsOneWidget);
    await _capture(tester, 'rail-expanded');
  });

  testWidgets('detail', (tester) async {
    await setScreen(tester);
    await tester.pumpWidget(_app(_detail()));
    await tester.pumpAndSettle();
    expect(find.text('S9 E2'), findsOneWidget);
    await _capture(tester, 'detail');
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await _capture(tester, 'detail-episodes');
  });

  testWidgets('library', (tester) async {
    await setScreen(tester);
    final first = FocusNode();
    addTearDown(first.dispose);
    await tester.pumpWidget(_app(_library(first)));
    first.requestFocus();
    await tester.pumpAndSettle();
    expect(find.text('Browse'), findsOneWidget);
    await _capture(tester, 'library');
  });

  testWidgets('player overlay', (tester) async {
    await setScreen(tester);
    final play = FocusNode();
    addTearDown(play.dispose);
    await tester.pumpWidget(_app(_player(play)));
    play.requestFocus();
    await tester.pumpAndSettle();
    expect(find.text('-14:51 · 23:56'), findsOneWidget);
    await _capture(tester, 'player');
  });
}
