# LG webOS TV port

Status: **in development, not buildable yet.** The player, build flag and plugin wiring are done. LG's
[flutter-webos](https://github.com/lg-flutter-webos/flutter-webos) SDK is Flutter 3.38.10 (Dart 3.10), and Cinara needs
Flutter 3.47 and Dart 3.12, so the app itself cannot be compiled for webOS until LG updates the SDK. LG has said
Flutter version upgrades are planned. A hello-world app does build and package with the toolchain below.

## What the port does

- **Target:** LG TVs on webOS 26 Re:New or later (LG's requirement for Flutter apps). Developer Mode must be on to
  install a test build.
- **Playback:** `lib/mpv/player/platform/player_webos.dart` (`PlayerWebos`) maps Cinara's player contract onto LG's
  `video_player_webos`, which plays through the TV's own media pipeline on a hardware video plane under a transparent
  Flutter surface (`transparent: true` in `webos/meta/appinfo.json`). It is modelled on the Samsung player.
- **Limits of LG's plugin today:** no HTTP headers (so the server token goes in the URL query: `X-Plex-Token` for Plex,
  `api_key` for Jellyfin and Emby), no audio or subtitle track list (the server's default audio track plays, and
  subtitles need a server burn-in or transcode), and no app volume (the TV's volume is used).
- **Build flag:** `--dart-define=WEBOS_BUILD=true` (`lib/utils/webos_build.dart`). It marks the device as a TV and
  switches off the Linux desktop integrations, as the Tizen build does.
- **Plugins:** the webOS implementations of `video_player`, `path_provider`, `shared_preferences`, `url_launcher`,
  `device_info_plus` and `connectivity_plus` come from `lg-flutter-webos/plugins` at a pinned commit.
  `package_info_plus_webos` is left out because it needs an older platform interface than Cinara uses.

## Toolchain

LG supports building on Ubuntu (x86_64) only. On a Mac or Windows machine use LG's
[devcontainer](https://github.com/lg-flutter-webos/devcontainer) image, which runs under x86_64 emulation on Apple
silicon (slow but works):

1. Build LG's image. It installs the webOS NDK, which is under LG's SDK licence: you accept it by setting
   `WEBOS_NDK_ACCEPT_EULA=1`.
   ```sh
   git clone https://github.com/lg-flutter-webos/devcontainer && cd devcontainer/.devcontainer
   docker build --platform linux/amd64 --build-arg WEBOS_NDK_VERSION=11.2.0 \
     --build-arg WEBOS_NDK_ACCEPT_EULA=1 -t flutter_webos:ndk-11.2.0 .
   ```
2. Add Node 20 on top (`scripts/webos/Dockerfile`). LG's image ships Node 16, but the webOS CLI it installs needs
   Node 20, so without this step `flutter-webos build webos` compiles and then fails to package the `.ipk`.
   ```sh
   docker build --platform linux/amd64 -t cinara-webos-toolchain:11.2.0 scripts/webos
   ```
3. Build: `scripts/webos/build.sh --release` (writes `build/webos-ipk/*.ipk`).

## Installing on a TV

Turn on Developer Mode and its Key Server on the TV, then in the container:

```sh
flutter-webos config --enable-custom-devices
flutter-webos custom-devices add        # id, TV IP address, port 9922
ares-install -d <id> build/webos-ipk/<package>.ipk
```
