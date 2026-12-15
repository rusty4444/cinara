import 'package:flutter/foundation.dart';

import 'trackers/tracker_constants.dart';

/// Endpoints and app registrations for the services Cinara can't share with
/// upstream Plezy (see TRADEMARKS.md): its server (tracker sign-in proxy, log
/// uploads, Discord posters), crash reporting, the Discord application and the
/// tracker app registrations.
///
/// Every value is empty by default, which turns the feature off and hides its
/// settings. A build enables one by passing its own value, for example
/// `--dart-define=CINARA_SERVER_URL=https://cinara.example.com`. Run your own
/// copy of `server/` for the server URL.
abstract final class CinaraBuildConfig {
  /// Base URL of a self-hosted `server/` (OAuth proxy `/auth`, `/logs`, `/posters`).
  static const String serverUrl = String.fromEnvironment('CINARA_SERVER_URL');

  /// Sentry DSN for crash reports.
  static const String sentryDsn = String.fromEnvironment('CINARA_SENTRY_DSN');

  /// Discord application ID for Rich Presence.
  static const String discordAppId = String.fromEnvironment('CINARA_DISCORD_APP_ID');

  static const String traktClientId = String.fromEnvironment('CINARA_TRAKT_CLIENT_ID');
  static const String traktClientSecret = String.fromEnvironment('CINARA_TRAKT_CLIENT_SECRET');
  static const String malClientId = String.fromEnvironment('CINARA_MAL_CLIENT_ID');
  static const String mdblistClientId = String.fromEnvironment('CINARA_MDBLIST_CLIENT_ID');
  static const String simklClientId = String.fromEnvironment('CINARA_SIMKL_CLIENT_ID');

  /// Tests flip this to exercise features a default build hides.
  @visibleForTesting
  static bool debugEnableAll = false;

  static bool get hasServer => debugEnableAll || serverUrl.isNotEmpty;
  static bool get hasSentry => sentryDsn.isNotEmpty;
  static bool get hasDiscord => debugEnableAll || discordAppId.isNotEmpty;

  /// Whether this build carries what [service] needs to sign in.
  static bool trackerAvailable(TrackerService service) {
    if (debugEnableAll) return true;
    return switch (service) {
      TrackerService.trakt => traktClientId.isNotEmpty && traktClientSecret.isNotEmpty,
      TrackerService.mal => malClientId.isNotEmpty && serverUrl.isNotEmpty,
      TrackerService.anilist => serverUrl.isNotEmpty,
      TrackerService.mdblist => mdblistClientId.isNotEmpty,
      TrackerService.simkl => simklClientId.isNotEmpty,
    };
  }
}
