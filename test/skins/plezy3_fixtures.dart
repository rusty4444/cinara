import 'package:flutter/material.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/skins/plezy3/widgets/plezy3_cards.dart';

/// Fake data and placeholder artwork for the Plezy 3 skin tests and review
/// screenshots. Titles mirror the 3.0 reference screenshots.

MediaItem fakeEpisode(
  String show,
  int season,
  int episode,
  String title, {
  double progress = 0,
  bool watched = false,
  String? summary,
}) {
  const duration = 30 * 60 * 1000;
  return MediaItem.plex(
    id: '$show-$season-$episode',
    kind: MediaKind.episode,
    title: title,
    grandparentTitle: show,
    parentIndex: season,
    index: episode,
    durationMs: duration,
    viewOffsetMs: progress > 0 ? (duration * progress).round() : null,
    viewCount: watched ? 1 : 0,
    summary: summary,
    serverId: 'srv',
  );
}

MediaItem fakeMovie(String title, int year, {double progress = 0, bool watched = false}) {
  const duration = 120 * 60 * 1000;
  return MediaItem.plex(
    id: 'movie-$title',
    kind: MediaKind.movie,
    title: title,
    year: year,
    durationMs: duration,
    viewOffsetMs: progress > 0 ? (duration * progress).round() : null,
    viewCount: watched ? 1 : 0,
    serverId: 'srv',
  );
}

final fakeContinueWatching = <MediaItem>[
  fakeEpisode('Curb Your Enthusiasm', 9, 2, 'The Pickle Gambit', progress: 0.12),
  fakeEpisode('Severance', 1, 1, 'Good News About Hell', progress: 0.62),
  fakeEpisode('Better Call Saul', 2, 2, 'Cobbler', progress: 0.3),
  fakeEpisode('Frieren: Beyond Journey’s End', 1, 2, 'It Didn’t Have to Be Magic...', progress: 0.45),
  fakeMovie('1917', 2019, progress: 0.2),
];

final fakeRecentMovies = <MediaItem>[
  fakeMovie('Cosmos Laundromat', 2015),
  fakeMovie('Charge', 2022, watched: true),
  fakeMovie('Spring', 2019),
  fakeMovie('Tears of Steel', 2012, watched: true),
  fakeMovie('Sintel', 2010),
  fakeMovie('Sinners', 2025),
  fakeMovie('The Holdovers', 2023),
  fakeMovie('Godzilla Minus One', 2023),
];

final fakeLibraryMovies = <MediaItem>[
  fakeMovie('1917', 2019, progress: 0.2),
  fakeMovie('Anatomy of a Fall', 2023),
  fakeMovie('Arrival', 2016, watched: true),
  fakeMovie('Barbie', 2023),
  fakeMovie('The Batman', 2022),
  fakeMovie('Blade Runner 2049', 2017),
  fakeMovie('Charge', 2022),
  fakeMovie('Cosmos Laundromat', 2015),
  fakeMovie('The Dark Knight', 2008, watched: true),
  fakeMovie('Drive', 2011),
  fakeMovie('Dune', 2021),
  fakeMovie('Dune: Part Two', 2024),
  fakeMovie('Everything Everywhere All at Once', 2022),
  fakeMovie('Get Out', 2017),
];

final fakeHubs = <MediaHub>[
  MediaHub(id: 'recent', title: 'Recently Added in Movies', type: 'movie', items: fakeRecentMovies, size: 8),
  MediaHub(
    id: 'shows',
    title: 'Recently Added in TV Shows',
    type: 'show',
    items: fakeRecentMovies.reversed.toList(),
    size: 8,
  ),
];

final fakeLibraries = <MediaLibrary>[
  const MediaLibrary(id: '1', backend: MediaBackend.plex, title: 'Movies', kind: MediaKind.movie, serverId: 'srv'),
  const MediaLibrary(id: '2', backend: MediaBackend.plex, title: 'TV Shows', kind: MediaKind.show, serverId: 'srv'),
];

final fakeCurbShow = MediaItem.plex(
  id: 'curb',
  kind: MediaKind.show,
  title: 'Curb Your Enthusiasm',
  year: 2000,
  contentRating: 'TV-MA',
  genres: const ['Comedy'],
  rating: 8.1,
  summary:
      'The off-kilter, unscripted comic vision of Larry David, who plays himself in a parallel universe in which '
      'he can’t seem to do anything right, and, by his standards, neither can anyone else.',
  serverId: 'srv',
);

final fakeCurbEpisodes = <MediaItem>[
  fakeEpisode(
    'Curb Your Enthusiasm',
    9,
    1,
    'Foisted!',
    watched: true,
    summary: 'Larry has a falling-out with a coffee shop owner and is caught up in a fatwa.',
  ),
  fakeEpisode(
    'Curb Your Enthusiasm',
    9,
    2,
    'The Pickle Gambit',
    progress: 0.12,
    summary: 'Larry tries to get out of a wedding; a pickle jar proves a formidable opponent.',
  ),
  fakeEpisode(
    'Curb Your Enthusiasm',
    9,
    3,
    'A Disturbance in the Kitchen',
    summary: 'Larry is accused of stealing a pen and makes a stand about a sign in a restaurant.',
  ),
];

const _palettes = <List<Color>>[
  [Color(0xFF3B2A5A), Color(0xFF0E0B1A)],
  [Color(0xFF1F4E5F), Color(0xFF07161C)],
  [Color(0xFF6B3A1F), Color(0xFF1A0D06)],
  [Color(0xFF2E5530), Color(0xFF0A170B)],
  [Color(0xFF5A1F2E), Color(0xFF19070C)],
  [Color(0xFF4A4A20), Color(0xFF151506)],
  [Color(0xFF203A6B), Color(0xFF070F1E)],
];

/// Deterministic gradient "artwork" with the title, standing in for server
/// images in tests and review screenshots.
Widget fakeArtwork(BuildContext context, MediaItem item, Plezy3ArtworkKind kind) {
  final name = plezy3Title(item);
  final colors = _palettes[name.codeUnits.fold<int>(0, (a, b) => a + b) % _palettes.length];
  final isBackdrop = kind == Plezy3ArtworkKind.backdrop;
  return DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: isBackdrop ? Alignment.topRight : Alignment.topLeft,
        end: isBackdrop ? Alignment.bottomLeft : Alignment.bottomRight,
        colors: colors,
      ),
    ),
    child: isBackdrop
        ? const SizedBox.expand()
        : Padding(
            padding: const EdgeInsets.all(14),
            child: Align(
              alignment: kind == Plezy3ArtworkKind.poster ? Alignment.bottomLeft : Alignment.center,
              child: Text(
                name.toUpperCase(),
                maxLines: 3,
                textAlign: kind == Plezy3ArtworkKind.poster ? TextAlign.start : TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: kind == Plezy3ArtworkKind.poster ? 22 : 28,
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
            ),
          ),
  );
}
