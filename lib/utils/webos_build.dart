/// LG webOS TV build flag.
///
/// flutter-webos runs the Dart VM on webOS's Linux userland, so `dart:io`
/// reports Linux. Desktop-Linux code must be gated off for webOS, and TV
/// behaviour switched on. The webOS build passes
/// `--dart-define=WEBOS_BUILD=true` (see `scripts/webos/build.sh`).
const bool kWebosBuild = bool.fromEnvironment('WEBOS_BUILD');
