import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_network.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import 'multi_server_fixtures.dart';

class MissingNetworkLogo extends ImageProvider<MissingNetworkLogo> {
  const MissingNetworkLogo();
  @override
  Future<MissingNetworkLogo> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(MissingNetworkLogo key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Future.error(StateError('Missing test logo')));
}

List<LibraryNetwork> networkRows(Iterable<String> names) => [
  for (final (i, name) in names.indexed)
    LibraryNetwork(serverId: ServerId('server'), libraryId: '7', key: '$i', title: name),
];

/// [artwork] gives each title a poster URL (`https://img.test/poster/<index>.png`) for harnesses that stub artwork.
List<MediaItem> sampleShows({bool mixed = false, bool artwork = false}) => [
  for (final (i, name) in [
    'After Midnight',
    'Black Ice',
    'Blue Harbour',
    'Castaways',
    'Cold Case Files',
    'Deep Water',
    'East Street',
    'Fault Lines',
    'First Light',
    'Frontier',
    'Ghost Town',
    'Hidden Worlds',
    'High Tide',
    'Last Call',
    'Long Way Home',
    'North Shore',
    'Outback',
    'Pacific',
    'Red Dust',
    'Second Chances',
    'Southbound',
    'The Summit',
    'West End',
    'Wild Country',
  ].indexed)
    MediaItem.plex(
      id: '$i',
      kind: mixed && i % 4 == 1 ? MediaKind.movie : MediaKind.show,
      serverId: 'server',
      title: name,
      year: 2020 + i % 6,
      thumbPath: artwork ? 'https://img.test/poster/$i.png' : null,
    ),
];

Widget networkApp(Widget page, {List<MediaServerClient> clients = const []}) {
  final theme = monoTheme(MonoPalette.dark);
  return TranslationProvider(
    child: ChangeNotifierProvider<MultiServerProvider>.value(
      value: testMultiServer(clients: clients).provider,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.copyWith(
          platform: TargetPlatform.android,
          textTheme: theme.textTheme.apply(fontFamily: 'Roboto'),
          appBarTheme: theme.appBarTheme.copyWith(
            titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(fontFamily: 'Roboto'),
          ),
        ),
        home: InputModeTracker(child: page),
      ),
    ),
  );
}
