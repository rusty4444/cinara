import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../exceptions/media_server_exceptions.dart';
import '../services/settings_service.dart';
import '../services/storage_service.dart';
import '../utils/app_logger.dart';

/// Resilient Plex sign-in state ("Keep known Plex servers" setting).
///
/// Two halves, both at the plex.tv account/resources layer (the per-server
/// connection race is untouched):
/// - a plex.tv outage (5xx, unparseable answer, network failure) keeps the
///   account's known servers and their last connections instead of hiding
///   them, and
/// - a server that rejects the token while browsing reads "Needs sign-in"
///   and raises the sign-in-again banner, instead of "Unable to load".

@visibleForTesting
bool? debugKeepKnownPlexServersOverride;

/// The "Keep known Plex servers" setting. Before settings load (tests, very
/// early startup) this keeps the legacy behaviour.
bool keepKnownPlexServersEnabled() {
  final override = debugKeepKnownPlexServersOverride;
  if (override != null) return override;
  return SettingsService.instanceOrNull?.read(SettingsService.keepKnownPlexServers) ?? false;
}

/// How a failed plex.tv `/resources` fetch is treated.
enum PlexResourceFetchFailure {
  /// Aborted client-side; says nothing about plex.tv.
  cancelled,

  /// plex.tv refused the token (401/403): re-sign-in territory.
  authRejected,

  /// plex.tv could not be reached or answered with an outage: keep using the
  /// known servers.
  unavailable,

  /// Anything else: the legacy path (no servers from this pass).
  failure,
}

/// Classifies a `/resources` failure. Network-level failures were always
/// [PlexResourceFetchFailure.unavailable]; with [keepKnownServers] every
/// other non-auth failure (plex.tv 5xx/429/408, an HTML outage page that
/// does not parse) is too, because hiding servers that were reachable a
/// minute ago is never the better outcome.
PlexResourceFetchFailure classifyPlexResourceFetchError(Object error, {required bool keepKnownServers}) {
  if (error is MediaServerHttpException) {
    if (error.isCancellation) return PlexResourceFetchFailure.cancelled;
    final status = error.statusCode;
    if (status == 401 || status == 403) return PlexResourceFetchFailure.authRejected;
    if (error.isTransient) return PlexResourceFetchFailure.unavailable;
  }
  return keepKnownServers ? PlexResourceFetchFailure.unavailable : PlexResourceFetchFailure.failure;
}

/// Fingerprint of the plex.tv user token a server list was fetched with.
/// Stored instead of the token; only ever compared for equality.
String plexResourceOwnerFingerprint(String userToken) =>
    sha256.convert(utf8.encode('plezy.plex-resource-owner:$userToken')).toString().substring(0, 32);

/// Whether a cached server list recorded under [storedFingerprint] was
/// fetched with [userToken]. Only then are the cached per-server (PMS)
/// tokens this user's own, and safe to reuse while plex.tv is down: a list
/// fetched by another Plex Home user would carry that user's access.
bool plexResourceListOwnedBy({required String? storedFingerprint, required String userToken}) {
  if (storedFingerprint == null || storedFingerprint.isEmpty || userToken.isEmpty) return false;
  return storedFingerprint == plexResourceOwnerFingerprint(userToken);
}

/// Remembers which user token each Plex account's cached server list was
/// fetched with (as a fingerprint), in the app's preferences.
class PlexResourceOwnerStore {
  PlexResourceOwnerStore._();

  static const _keyPrefix = 'plex_resource_owner_';

  static Future<String?> read(String accountId) async {
    try {
      final storage = await StorageService.getInstance();
      return storage.readNullableString('$_keyPrefix$accountId');
    } catch (e) {
      appLogger.d('Plex sign-in: could not read the resource owner for an account', error: e);
      return null;
    }
  }

  static Future<void> record(String accountId, String userToken) async {
    try {
      final storage = await StorageService.getInstance();
      await storage.prefs.setString('$_keyPrefix$accountId', plexResourceOwnerFingerprint(userToken));
    } catch (e) {
      appLogger.d('Plex sign-in: could not record the resource owner for an account', error: e);
    }
  }

  static Future<void> clear(String accountId) async {
    try {
      final storage = await StorageService.getInstance();
      await storage.prefs.remove('$_keyPrefix$accountId');
    } catch (_) {
      // Best-effort; a stale fingerprint only ever matches its own token.
    }
  }
}

/// Whether [error] is a media server refusing this sign-in (HTTP 401 or an
/// auth exception), as opposed to a 403 account refusal or an outage.
bool isSignInRejection(Object error) =>
    error is MediaServerAuthException || (error is MediaServerHttpException && error.statusCode == 401);

/// Hook the server manager installs so a browse request rejected with 401
/// re-checks server health, which marks the server "Needs sign-in" and shows
/// the sign-in-again banner. Debounced: a screen can fail several requests
/// at once.
class SignInRejectionReporter {
  SignInRejectionReporter._();

  static void Function()? _handler;
  static Timer? _debounce;

  static void install(void Function() handler) => _handler = handler;

  static void uninstall(void Function() handler) {
    if (_handler == handler) _handler = null;
  }

  static void report() {
    final handler = _handler;
    if (handler == null) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      appLogger.i('Plex sign-in: a server rejected the sign-in while browsing; re-checking server health');
      _handler?.call();
    });
  }

  @visibleForTesting
  static void debugReset() {
    _debounce?.cancel();
    _debounce = null;
    _handler = null;
  }
}
