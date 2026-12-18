import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../navigation/content_navigation_scope.dart';
import '../providers/multi_server_provider.dart';
import '../screens/preroll_player_screen.dart';
import '../services/plex_cinema_extras.dart';
import '../services/settings_service.dart';
import 'app_logger.dart';
import 'platform_detector.dart';

bool _inFlight = false;

/// Before a Plex movie starts, play the server's pre-roll and any cinema
/// trailers the viewer asked for (#970), then return so the caller starts the
/// movie. Returns immediately when the launch doesn't qualify (see
/// [launchGetsCinemaExtras]) or the server has nothing to prefix; never
/// throws, so a failure only ever means the movie starts without extras.
Future<void> playCinemaExtrasBeforeMovie(
  BuildContext context,
  MediaItem movie, {
  required bool isOffline,
  required bool inWatchTogether,
}) async {
  if (_inFlight || movie is! PlexMediaItem || movie.kind != MediaKind.movie) return;
  // Settings are initialised long before any playback; without them there is
  // no opt-in to honour.
  final settings = SettingsService.instanceOrNull;
  if (settings == null) return;
  final preference = CinemaExtrasPreference.fromSettings(settings);
  final qualifies = launchGetsCinemaExtras(
    item: movie,
    preference: preference,
    isOffline: isOffline,
    inWatchTogether: inWatchTogether,
    fromQueue: false,
    resuming: (movie.viewOffsetMs ?? 0) > 0,
  );
  if (!qualifies) return;
  // An external player plays the movie elsewhere; extras would only delay it.
  if (PlatformDetector.supportsExternalPlayers() && settings.read(SettingsService.useExternalPlayer)) return;
  if (!context.mounted) return;
  final serverId = serverIdOrNull(movie.serverId);
  final client = serverId == null ? null : context.read<MultiServerProvider>().getPlexClientForServer(serverId);
  if (client == null) return;

  _inFlight = true;
  try {
    final clips = await fetchPlexCinemaExtras(client, movie, preference);
    if (clips.isEmpty || !context.mounted) return;
    // A player: full window, side rail included.
    await fullScreenNavigatorOf(context).push<void>(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: '/preroll_player'),
        pageBuilder: (_, _, _) => PrerollPlayerScreen(clips: clips),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
    );
  } catch (e) {
    appLogger.w('Prerolls: skipped after an error: $e');
  } finally {
    _inFlight = false;
  }
}
