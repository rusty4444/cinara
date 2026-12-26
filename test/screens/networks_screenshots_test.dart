import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/networks/network_sections.dart';
import 'package:plezy/screens/network_detail_screen.dart';
import 'package:plezy/screens/networks_home_screen.dart';
import 'package:plezy/screens/networks_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/utils/media_image_helper.dart';
import 'package:plezy/widgets/network_tile.dart';

import '../test_helpers/network_fixtures.dart';
import '../test_helpers/prefs.dart';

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

const _sample = [
  'Netflix',
  'HBO Max',
  'Disney+',
  'Stan',
  'ABC',
  'BBC One',
  'Sky Atlantic',
  'Nickelodeon',
  'TV Tokyo',
  'Canal+',
  'Prime Video',
  'Apple TV+',
  'Hulu',
  'Paramount+',
  'Peacock',
  'Binge',
  'SBS',
  'Seven Network',
  'Nine Network',
  'Network 10',
  'ABC Kids',
  'FX',
  'Fox',
  'CBS',
  'NBC',
  'AMC',
  'HBO',
  'Showtime',
  'The CW',
  'Syfy',
  'BBC Two',
  'BBC Three',
  'ITV',
  'Channel 4',
  'Channel 5',
  'CBeebies',
  'Cartoon Network',
  'Fuji TV',
  'NHK',
  'ZDF',
  'Arte',
  'TVNZ 1',
];

final _boundary = GlobalKey();

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  final boundary = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    expect(Size(image.width.toDouble(), image.height.toDouble()), tester.view.physicalSize);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    Directory('build/network-shots').createSync(recursive: true);
    File('build/network-shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

class _DecodedLogo extends ImageProvider<_DecodedLogo> {
  const _DecodedLogo(this.image);
  final ui.Image image;

  @override
  Future<_DecodedLogo> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_DecodedLogo key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image.clone())));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final enabled = Platform.environment['NETWORK_SHOTS'] == '1';
  if (enabled) setUpAll(_loadFonts);
  testWidgets('Networks landing, wall, scrolled wall and detail at TV and phone sizes', (tester) async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
    TvDetectionService.debugSetAppleTVOverride(true);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(() {
      NetworkLogo.debugLogoProviderOverride = null;
      MediaImageHelper.debugServerArtworkProviderOverride = null;
      TvDetectionService.debugSetAppleTVOverride(null);
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
      SettingsService.resetForTesting();
    });
    final namesPath = Platform.environment['NETWORK_SHOT_NAMES'];
    final logoDir = Platform.environment['NETWORK_SHOT_LOGO_DIR'];
    final rows = networkRows(namesPath == null ? _sample : File(namesPath).readAsLinesSync());
    // Decode every logo up front: file reads and codecs never finish inside
    // the fake-async zone, so tiles get an already-decoded image.
    final decoded = <String, ui.Image>{};
    if (logoDir != null) {
      await tester.runAsync(() async {
        for (final file in Directory(logoDir).listSync().whereType<File>().where((f) => f.path.endsWith('.png'))) {
          final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
          decoded[file.uri.pathSegments.last] = (await codec.getNextFrame()).image;
        }
      });
    }
    // Optional invented posters, named <index>.png in sampleShows() order.
    final posterDir = Platform.environment['NETWORK_SHOT_POSTER_DIR'];
    final posters = <String, ui.Image>{};
    if (posterDir != null) {
      await tester.runAsync(() async {
        for (final file in Directory(posterDir).listSync().whereType<File>().where((f) => f.path.endsWith('.png'))) {
          final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
          posters[file.uri.pathSegments.last] = (await codec.getNextFrame()).image;
        }
      });
      MediaImageHelper.debugServerArtworkProviderOverride = (url) {
        final image = posters[Uri.parse(url).pathSegments.last];
        return image == null ? const MissingNetworkLogo() : _DecodedLogo(image);
      };
    }
    final art = posters.isNotEmpty;
    NetworkLogo.debugLogoProviderOverride = (brand) {
      final image = decoded[brand.logoPath!.split('/').last];
      return image == null ? const MissingNetworkLogo() : _DecodedLogo(image);
    };
    Future<void> show(Widget page) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(networkApp(RepaintBoundary(key: _boundary, child: page)));
      await tester.pumpAndSettle();
    }

    NetworksScreen wall() => NetworksScreen(cache: NetworkSessionCache(), loadNetworks: () async => rows);
    NetworksHomeScreen home() => NetworksHomeScreen(
      cache: NetworkSessionCache(),
      loadNetworks: () async => rows,
      loadRow: (network) async {
        final shows = sampleShows(mixed: network.brand?.movieStudios.isNotEmpty ?? false, artwork: art);
        final start = ((network.brand?.rank ?? 1) - 1) * 8 % shows.length;
        return [...shows.skip(start), ...shows.take(start)];
      },
    );
    await show(home());
    expect(FocusManager.instance.primaryFocus?.debugLabel, startsWith('hub_network:'));
    await _capture(tester, 'networks-home-1920x1080');
    await show(wall());
    await _capture(tester, 'networks-1920x1080');
    for (var i = 0; i < 7; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, startsWith('network:'));
    expect(tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels, greaterThan(0));
    await _capture(tester, 'networks-scrolled-1920x1080');
    final networks = groupNetworks(rows).expand((section) => section.networks);
    final network = networks.firstWhere((n) => n.name.toLowerCase() == 'netflix', orElse: () => networks.first);
    await show(
      NetworkDetailScreen(
        network: network,
        loadShows: () async => sampleShows(artwork: art),
      ),
    );
    expect(find.text('24 shows'), findsOneWidget);
    await _capture(tester, 'network-detail-1920x1080');
    TvDetectionService.debugSetAppleTVOverride(false);
    tester.view.physicalSize = const Size(390, 844);
    await show(home());
    await _capture(tester, 'networks-home-phone-390x844');
    await show(wall());
    await _capture(tester, 'networks-phone-390x844');
  }, skip: !enabled);
}
