import '../media/library_network.dart';
import 'bundled_network_brands.dart' as bundled;
import 'network_brand.dart';

final _bundledByName = {
  for (final brand in bundled.networkBrands)
    for (final name in brand.names) normaliseNetworkName(name): brand,
};

NetworkBrand? _browseBrand(String name) => _bundledByName[name] ?? networkBrandFor(name);

class MergedNetwork {
  final String name;
  final NetworkBrand? brand;
  final List<LibraryNetwork> sources;
  const MergedNetwork(this.name, this.brand, this.sources);
}

typedef NetworkSection = ({NetworkGroup? group, List<MergedNetwork> networks});

/// [groupNetworks] already orders the wall by group, rank and tie-breakers.
List<MergedNetwork> featuredNetworks(List<NetworkSection> sections) {
  final wall = sections.expand((section) => section.networks);
  final ranked = wall.where((network) => network.brand?.rank != null).take(24).toList();
  return ranked.isEmpty ? wall.take(12).toList() : ranked;
}

List<NetworkSection> groupNetworks(
  Iterable<LibraryNetwork> entries, {
  NetworkBrand? Function(String) lookup = _browseBrand,
}) {
  // Keyed by the catalogue brand when there is one, so every spelling of a
  // brand ('Seven', 'Seven Network', 'Channel 7') shares one tile.
  final byName = <Object, MergedNetwork>{};
  for (final entry in entries) {
    final key = normaliseNetworkName(entry.title);
    if (key.isEmpty) continue;
    final brand = lookup(key);
    final title = brand != null && brand.names.length > 1 ? brand.names.first : entry.title.trim();
    final network = byName.putIfAbsent(brand ?? key, () => MergedNetwork(title, brand, []));
    if (!network.sources.any(
      (s) => s.serverId == entry.serverId && s.libraryId == entry.libraryId && s.key == entry.key,
    )) {
      network.sources.add(entry);
    }
  }
  final sections = <NetworkGroup?, List<MergedNetwork>>{};
  for (final network in byName.values) {
    (sections[network.brand?.group] ??= []).add(network);
  }
  int compare(MergedNetwork a, MergedNetwork b) {
    final x = a.brand?.rank;
    final y = b.brand?.rank;
    if (x != y) {
      if (x == null) return 1;
      if (y == null) return -1;
      return x.compareTo(y);
    }
    return normaliseNetworkName(a.name).compareTo(normaliseNetworkName(b.name));
  }

  return [
    for (final group in [...NetworkGroup.values, null])
      if (sections[group] case final networks?) (group: group, networks: networks..sort(compare)),
  ];
}
