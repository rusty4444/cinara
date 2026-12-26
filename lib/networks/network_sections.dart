import '../media/library_network.dart';
import 'network_brand.dart';

class MergedNetwork {
  final String name;
  final NetworkBrand? brand;
  final List<LibraryNetwork> sources;
  const MergedNetwork(this.name, this.brand, this.sources);
}

typedef NetworkSection = ({NetworkGroup? group, List<MergedNetwork> networks});

List<NetworkSection> groupNetworks(
  Iterable<LibraryNetwork> entries, {
  NetworkBrand? Function(String) lookup = networkBrandFor,
}) {
  final byName = <String, MergedNetwork>{};
  for (final entry in entries) {
    final key = normaliseNetworkName(entry.title);
    if (key.isEmpty) continue;
    final network = byName.putIfAbsent(key, () => MergedNetwork(entry.title.trim(), lookup(key), []));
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
    if (x != y)
      return x == null
          ? 1
          : y == null
          ? -1
          : x.compareTo(y);
    return normaliseNetworkName(a.name).compareTo(normaliseNetworkName(b.name));
  }

  return [
    for (final group in [...NetworkGroup.values, null])
      if (sections[group] case final networks?) (group: group, networks: networks..sort(compare)),
  ];
}
