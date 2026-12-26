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

  test('every spelling of one brand shares a tile named after the brand', () {
    const seven = NetworkBrand(names: ['Seven Network', 'Seven', 'Channel 7'], group: NetworkGroup.australia);
    final sections = groupNetworks([
      for (final (i, title) in ['Channel 7', 'Seven', 'Other'].indexed)
        LibraryNetwork(serverId: ServerId('s'), libraryId: 'l', key: '$i', title: title),
    ], lookup: (s) => s == 'other' ? null : seven);
    expect(sections.first.networks.single.name, 'Seven Network');
    expect(sections.first.networks.single.sources.map((s) => s.key), ['0', '1']);
    expect(sections.last.networks.single.name, 'Other');
  });

  test('unranked brands with a logo come before name-only ones', () {
    final sections = groupNetworks([
      for (final (i, title) in ['Aaa', 'Bbb', 'Ccc'].indexed)
        LibraryNetwork(serverId: ServerId('s'), libraryId: 'l', key: '$i', title: title),
    ], lookup: (s) => NetworkBrand(names: [s], group: NetworkGroup.kids, logoPath: s == 'aaa' ? null : 'assets/x.png'));
    expect(sections.single.networks.map((n) => n.name), ['Bbb', 'Ccc', 'Aaa']);
  });
}
