import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_network.dart';
import 'package:plezy/networks/network_brand.dart';
import 'package:plezy/networks/network_sections.dart';

void main() {
  test('orders nonempty groups and ranks, retains every distinct source', () {
    const names = ['zzz', 'B', 'a', 'Y', 'Z', 'Tokyo', 'Sky Atlantic ', ' sky   ATLANTIC', 'Alpha'];
    final sections = groupNetworks(
      [
        for (final (i, title) in names.indexed)
          LibraryNetwork(serverId: ServerId('s$i'), libraryId: 'l$i', key: '$i', title: title),
      ],
      lookup: (s) => switch (s) {
        'tokyo' => const NetworkBrand(names: ['Tokyo'], group: NetworkGroup.japan),
        'a' || 'b' || 'y' || 'z' => NetworkBrand(
          names: [s],
          group: NetworkGroup.streaming,
          rank: s == 'z'
              ? 1
              : s == 'y'
              ? 2
              : null,
        ),
        _ => null,
      },
    );
    expect(sections.map((s) => s.group), [NetworkGroup.streaming, NetworkGroup.japan, null]);
    expect(sections.first.networks.map((n) => n.name), ['Z', 'Y', 'a', 'B']);
    expect(sections.last.networks.map((n) => n.name), ['Alpha', 'Sky Atlantic', 'zzz']);
    expect(sections.last.networks[1].sources.map((s) => s.key), ['6', '7']);
    expect(groupNetworks([]), isEmpty);
  });
}
