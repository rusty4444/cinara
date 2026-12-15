import 'webos_build.dart';

/// Samsung Tizen TV build flag.
///
/// flutter-tizen runs the Dart VM on Tizen's Linux userland, so `dart:io`
/// reports `Platform.isLinux` there. Every Linux desktop path (libmpv on a
/// Wayland plane, window_manager, the auto-updater, Discord RPC, Steam Input)
/// must be gated off for Tizen, and TV behaviour switched on. The Tizen build
/// passes `--dart-define=TIZEN_BUILD=true` (see `scripts/tizen/build.sh`).
const bool kTizenBuild = bool.fromEnvironment('TIZEN_BUILD');

/// An embedded-Linux TV build (Samsung Tizen or LG webOS): `dart:io` reports
/// Linux, but none of the Linux desktop integrations exist.
const bool kLinuxTvBuild = kTizenBuild || kWebosBuild;

/// `Platform.isLinux` reports true on Tizen; use this for Linux *desktop*.
bool isLinuxDesktop(bool platformIsLinux) => platformIsLinux && !kLinuxTvBuild;
