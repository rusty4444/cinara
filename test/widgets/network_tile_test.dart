import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/networks/network_brand.dart';
import 'package:plezy/networks/network_sections.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/network_tile.dart';

import '../test_helpers/network_fixtures.dart';

void main() {
  tearDown(() => NetworkLogo.debugLogoProviderOverride = null);
  Widget tile(NetworkBrand? brand) => MaterialApp(
    theme: monoTheme(MonoPalette.dark),
    home: Scaffold(
      body: SizedBox(
        width: 288,
        height: 162,
        child: NetworkTile(network: MergedNetwork('Example', brand, []), onOpen: () {}),
      ),
    ),
  );

  testWidgets('logo uses the supplied path and falls back to the accessible name on error', (tester) async {
    const brand = NetworkBrand(
      names: ['Example'],
      group: NetworkGroup.streaming,
      logoPath: '/example.png',
      color: 0xFF902018,
    );
    String? path;
    NetworkLogo.debugLogoProviderOverride = (b) {
      path = b.logoPath;
      return const MissingNetworkLogo();
    };
    await tester.pumpWidget(tile(brand));
    expect(path, '/example.png');
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
    await tester.pumpAndSettle();
    expect(find.text('Example'), findsOneWidget);
    final data = tester.getSemantics(find.bySemanticsLabel('Example')).getSemanticsData();
    expect(data.label, 'Example');
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
  });

  testWidgets('neutral and branded gradients have different directions and colours', (tester) async {
    await tester.pumpWidget(tile(null));
    expect(find.text('Example'), findsOneWidget);
    final context = tester.element(find.byType(NetworkTile));
    final neutral = networkGradient(context, null);
    expect(neutral.begin, Alignment.topCenter);
    expect(neutral.colors.first, MonoPalette.dark.surface);
    const brand = NetworkBrand(names: ['Example'], group: NetworkGroup.kids, color: 0xFF902018);
    final gradient = networkGradient(context, brand);
    expect(gradient.begin, Alignment.topLeft);
    expect(gradient.colors.first, const Color(0xFF902018));
    expect(gradient.colors.last.computeLuminance(), lessThan(gradient.colors.first.computeLuminance()));
  });
}
