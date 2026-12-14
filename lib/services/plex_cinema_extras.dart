import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../utils/app_logger.dart';
import 'plex_client.dart';
import 'settings_service.dart';

/// One cinema extra to play ahead of a movie: a trailer or the server's
/// pre-roll. Played from its direct URL only — never reported to the server,
/// so it records no progress or watched state of its own.
class CinemaExtraClip {
  const CinemaExtraClip({required this.title, required this.url, required this.isTrailer});

  final String title;
  final String url;
  final bool isTrailer;
}

/// What the user asked for before movies (#970).
class CinemaExtrasPreference {
  const CinemaExtrasPreference({required this.playPreroll, required this.trailerCount});

  factory CinemaExtrasPreference.fromSettings(SettingsService settings) => CinemaExtrasPreference(
    playPreroll: settings.read(SettingsService.plexPlayPrerolls),
    trailerCount: settings.read(SettingsService.plexCinemaTrailerCount),
  );

  final bool playPreroll;
  final int trailerCount;

  bool get wantsAny => playPreroll || trailerCount > 0;
}

/// Whether a launch of [item] is one that gets cinema extras: a Plex movie
/// started from the beginning, online, outside Watch Together and outside a
/// queue (a collection or playlist launch already owns what plays first).
bool launchGetsCinemaExtras({
  required MediaItem item,
  required CinemaExtrasPreference preference,
  required bool isOffline,
  required bool inWatchTogether,
  required bool fromQueue,
  required bool resuming,
}) {
  if (!preference.wantsAny) return false;
  if (item is! PlexMediaItem || item.kind != MediaKind.movie) return false;
  if (isOffline || inWatchTogether || fromQueue || resuming) return false;
  return true;
}

bool _isTrailer(MediaItem item) => item is PlexMediaItem && item.subtype?.toLowerCase() == 'trailer';

/// The extras the server prefixed ahead of [movieId] in [queueItems], trimmed
/// to [preference].
///
/// Plex always appends the configured pre-roll after the requested trailers,
/// so with pre-rolls turned off the trailing non-trailer item is dropped.
/// Trailers beyond the requested count are dropped too. A queue that does
/// not contain the movie yields nothing rather than guessing.
List<MediaItem> selectCinemaExtras(
  List<MediaItem> queueItems, {
  required String movieId,
  required CinemaExtrasPreference preference,
}) {
  final movieIndex = queueItems.indexWhere((item) => item.id == movieId);
  if (movieIndex <= 0) return const [];
  final prefix = queueItems.sublist(0, movieIndex);
  final selected = <MediaItem>[];
  var trailers = 0;
  for (var i = 0; i < prefix.length; i++) {
    final item = prefix[i];
    final isLast = i == prefix.length - 1;
    final trailer = _isTrailer(item) || (!isLast && trailers < preference.trailerCount);
    if (trailer) {
      if (trailers >= preference.trailerCount) continue;
      trailers++;
      selected.add(item);
    } else if (preference.playPreroll) {
      selected.add(item);
    }
  }
  return selected;
}

/// Fetch the cinema extras the Plex server has for [movie]. Never throws:
/// any failure means "no extras" and the movie simply starts.
Future<List<CinemaExtraClip>> fetchPlexCinemaExtras(
  PlexClient client,
  MediaItem movie,
  CinemaExtrasPreference preference,
) async {
  try {
    final queue = await client.createCinemaExtrasPlayQueue(
      movieId: movie.id,
      trailerCount: preference.trailerCount,
      librarySectionID: movie.libraryId,
      librarySectionTitle: movie.libraryTitle,
    );
    final extras = selectCinemaExtras(queue.items ?? const [], movieId: movie.id, preference: preference);
    final clips = <CinemaExtraClip>[];
    for (final extra in extras) {
      final url = client.cinemaExtraStreamUrl(extra);
      if (url == null) continue;
      clips.add(CinemaExtraClip(title: extra.displayTitle, url: url, isTrailer: _isTrailer(extra)));
    }
    appLogger.i(
      'Prerolls: server prefixed ${(queue.items?.length ?? 1) - 1} item(s); playing ${clips.length} '
      '(preroll=${preference.playPreroll}, trailers=${preference.trailerCount})',
    );
    return clips;
  } catch (e) {
    appLogger.w('Prerolls: could not fetch cinema extras, starting the movie: $e');
    return const [];
  }
}
