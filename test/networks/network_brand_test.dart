import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/networks/network_brand.dart';
import 'package:plezy/networks/network_brand_data.dart';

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
}
