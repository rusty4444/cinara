import 'network_brand_data.dart';

enum NetworkGroup { streaming, australia, unitedStates, unitedKingdom, kids, japan, international }

class NetworkBrand {
  /// Every server-side spelling that maps to this brand.
  final List<String> names;

  /// Bundled asset or path appended to [networkLogoBaseUrl]. Null draws the name.
  final String? logoPath;

  /// ARGB brand colour. Null uses a neutral tile.
  final int? color;
  final NetworkGroup group;

  /// Lowest first. Null sorts after ranked brands, A to Z.
  final int? rank;
  const NetworkBrand({required this.names, this.logoPath, this.color, required this.group, this.rank});
}

final _spaces = RegExp(r'\s+');
String normaliseNetworkName(String name) => name.trim().toLowerCase().replaceAll(_spaces, ' ');

final _brands = {
  for (final brand in networkBrands)
    for (final name in brand.names) normaliseNetworkName(name): brand,
};

NetworkBrand? networkBrandFor(String name) => _brands[normaliseNetworkName(name)];
