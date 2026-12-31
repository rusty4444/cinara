# LG webOS TV port

Status: **in development.** The player, build flag and plugin wiring are done. LG's
[flutter-webos](https://github.com/lg-flutter-webos/flutter-webos) SDK is now Flutter 3.47.9 (Dart 3.13.7), which
meets Cinara's Flutter 3.47 and Dart 3.12 minimums. The `webos26` build uses NDK 11.4.0. A release build installs
and starts on a retail LG 55NANO80ASA (webOS 11.2.0, sold as webOS 26). Text size, posters, audio
switching and subtitles inside a file were checked there.

## What the port does

- **Target:** LG TVs on webOS 26 Re:New or later (LG's requirement for Flutter apps). Developer Mode must be on to
  install a test build.
- **Playback:** `lib/mpv/player/platform/player_webos.dart` (`PlayerWebos`) maps Cinara's player contract onto LG's
  `video_player_webos`, which plays through the TV's own media pipeline on a hardware video plane under a transparent
  Flutter surface (`transparent: true` in `webos/meta/appinfo.json`). It is modelled on the Samsung player.
- **Tracks:** `packages/video_player_webos` is LG's plugin (commit 1ed3e58) with track and subtitle calls added. The
  track list comes from the TV and leaves out audio it cannot decode. Text subtitles inside the file are drawn by the
  TV, which offers five sizes. Separate subtitle files are drawn by Cinara in the user's subtitle style.
- **Audio formats:** a 55NANO80ASA drops DTS and TrueHD tracks and plays FLAC, so the server converts only the first two
  (`TvAudioSupport`).
- **Limits:** LG's plugin sends no HTTP headers, so the server token goes in the URL query (`X-Plex-Token` for Plex,
  `api_key` for Jellyfin and Emby). There is no app volume, so theme songs play at the TV's volume.
- **Scale:** LG's engine reports a pixel ratio of 1, so `FormFactorScale` lays the UI out 960 wide and scales it up, as
  Samsung's engine does. LG's video plugin ignores that scale, so `WebosUnscaledPlane` undoes it around the video.
- **Back button:** needs `disableBackHistoryAPI` in `webos/meta/appinfo.json`; without it webOS keeps the key.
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
   docker build --platform linux/amd64 --build-arg FLUTTER_WEBOS_VERSION=3.47.9 \
     --build-arg WEBOS_PLATFORM=webos26 --build-arg WEBOS_NDK_ACCEPT_EULA=1 \
     -t flutter_webos:3.47.9-webos26 .
   ```
2. Add Node 20 on top (`scripts/webos/Dockerfile`). LG's image ships Node 16 and ares 3.2.5. Newer versions of
   the webOS CLI need Node 20, so this layer updates both before packaging the `.ipk`.
   ```sh
   docker build --platform linux/amd64 -t cinara-webos-toolchain:3.47.9-webos26 scripts/webos
   ```
3. Build: `scripts/webos/build.sh --release` (writes `build/webos-ipk/*.ipk`). Give the Docker VM 8 GB of memory
   (`colima start --cpu 4 --memory 8`). With 2 GB the Dart compiler is killed and the build reports only `Exception`.

## Installing on a TV

Turn on Developer Mode and its Key Server on the TV, then in the container:

```sh
flutter-webos config --enable-custom-devices
flutter-webos custom-devices add        # id, TV IP address, port 9922
flutter-webos custom-devices get-key -d <id>  # enter the TV's current passphrase
flutter-webos devices
ares-install -d <id> build/webos-ipk/<package>.ipk
```

`scripts/webos/install.sh build/webos-ipk/<package>.ipk` does the same over plain SSH and then launches the app.
