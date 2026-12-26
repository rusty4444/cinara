import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/networks/network_brand.dart';
import 'package:plezy/networks/network_brand_data.dart';

import 'package:plezy/networks/bundled_network_brands.dart' as legacy;

void main() {
  test('normalises whitespace and case; unknown names have no brand', () {
    expect(normaliseNetworkName('  sKy \t ATLANTIC '), 'sky atlantic');
    expect(networkBrandFor('unknown fixture 94621'), isNull);
    expect(networkBrandFor(' NETFLIX '), isNotNull);
  });

  test('every alias resolves to exactly one brand', () {
    final seen = <String>{};
    for (final brand in networkBrands) {
      for (final name in brand.names) {
        expect(seen.add(normaliseNetworkName(name)), isTrue, reason: name);
        expect(networkBrandFor(' ${name.toUpperCase()} '), same(brand));
      }
    }
  });

  test('remote logos resolve to PNGs on the catalogue host', () {
    for (final path in networkBrands.map((b) => b.logoPath).nonNulls) {
      expect(path, matches(r'^/[^/]+\.png$'));
      expect(Uri.parse('$networkLogoBaseUrl$path').host, 'image.tmdb.org');
    }
  });

  test('every legacy catalogue logo is bundled and credited', () {
    final credits = File('assets/networks/CREDITS.md').readAsStringSync();
    final bundled = Directory('assets/networks').listSync().whereType<File>().where((f) => f.path.endsWith('.png'));
    final used = <String>{};
    for (final brand in legacy.networkBrands) {
      final path = brand.logoPath;
      if (path == null) continue;
      expect(File(path).existsSync(), isTrue, reason: path);
      expect(credits, contains('| ${brand.names.first.replaceAll('|', r'\|')} |'), reason: brand.names.first);
      used.add(path);
    }
    expect(bundled.map((f) => f.path).toSet(), used, reason: 'no unused logo files');
  });
}
