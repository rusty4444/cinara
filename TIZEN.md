# Plezy for Samsung Tizen TVs

A personal-use port of [Plezy](https://github.com/edde746/plezy) to Samsung Smart TVs running Tizen 6.0 or later, built
with [flutter-tizen](https://github.com/flutter-tizen/flutter-tizen). It is not affiliated with or endorsed by the Plezy
project. Plezy's code is GPL-3.0, and this port is too. See [TRADEMARKS.md](TRADEMARKS.md) before distributing a
build: a public build must be renamed and rebranded.

## What changed from upstream

| Area | Upstream | Tizen port |
| --- | --- | --- |
| Video and audio playback | libmpv / ExoPlayer | Samsung AVPlay through `video_player_avplay` (`lib/mpv/player/platform/player_tizen.dart`) |
| Video output | Native texture or plane | AVPlay hardware plane behind a hole in the Flutter surface (`lib/mpv/tizen_video_surface.dart`) |
| Platform detection | `Platform.isLinux` means Linux desktop | `--dart-define=TIZEN_BUILD=true` switches on TV mode and gates every Linux desktop path (`lib/utils/tizen_build.dart`) |
| Plugins | Android/Apple/desktop implementations | Tizen implementations of path_provider, shared_preferences, url_launcher, package_info_plus, device_info_plus, connectivity_plus and wakelock_plus |
| OS media controls, gamepad service | Enabled | Disabled (the remote's keys arrive as normal key events) |

## Known limitations

- **Codecs.** AVPlay plays what the TV's hardware decoders support. Direct play of DTS, TrueHD or unusual containers
  may fail. Plezy decides direct play versus transcode as if mpv were playing, so if a file will not start, use the
  quality menu to force a transcode.
- **Transcoded streams are HLS.** Samsung's plugin notes that HLS on some firmware needs a partner-level certificate.
  Direct play does not.
- **Subtitles.** Embedded text tracks render as plain captions. Image subtitles (PGS, VobSub), ASS styling and
  external sidecar files are not supported yet. Ask the server to burn them in instead.
- **mpv-only features**, such as shaders, audio passthrough settings, the mpv config screen, secondary subtitles and
  display-mode matching, do nothing on this backend.
- **Not yet tested on a physical TV.** CI only proves that the app compiles, links and packages.

## Downloads

Each CI run on `main` uploads three TPKs as workflow artefacts. Pick the one that matches your TV:

| TPK | TVs |
| --- | --- |
| `api6.0` | 2021 models (Tizen 6.0) |
| `api6.5` | 2022 to 2025 models (Tizen 6.5 to 9.0) |
| `api10.0` | 2026 models (Tizen 10.0) |

Pushing a `v*` tag publishes all three as a GitHub pre-release.

## Installing on your TV

A retail Samsung TV only installs packages signed with a **Samsung certificate** that includes the TV's DUID.

1. Enable Developer Mode on the TV: open Apps, enter `12345` on the remote, switch Developer Mode on, and enter your
   computer's IP address. Restart the TV.
2. Create a Samsung certificate in Tizen Studio or the VS Code Tizen extension (Certificate Manager → Samsung → TV),
   adding the TV's DUID.
3. Either sign the build in CI by adding these repository secrets:
   `SAMSUNG_AUTHOR_P12` and `SAMSUNG_DISTRIBUTOR_P12` (base64-encoded `.p12` files), plus `SAMSUNG_AUTHOR_PASSWORD` and
   `SAMSUNG_DISTRIBUTOR_PASSWORD`. Artefacts are then named `…-samsung`.
   Or re-sign a `…-generic` artefact locally: `tizen package -t tpk -s <your-profile> -- plezy-tizen-…tpk`.
4. Install it: `sdb connect <tv-ip>` and then `sdb install plezy-tizen-…tpk`. Alternatively, run
   `flutter-tizen install -d <tv-ip>` from a local build.

## Building locally

```bash
git clone https://github.com/flutter-tizen/flutter-tizen.git ~/flutter-tizen
export PATH="$HOME/flutter-tizen/bin:$PATH"
# Tizen SDK (CLI or VS Code extension) with NativeToolchain-Gcc-9.2 and the rootstrap for your
# api-version (IOT-Headed-6.0 / IOT-Headed-6.5 / TIZEN-10.0 NativeAppDevelopment-CLI), the .NET SDK,
# and a certificate profile.
scripts/tizen/build.sh 6.5 <security-profile>
```

To run it on a TV during development, use `flutter-tizen run -d <tv-ip> --dart-define=TIZEN_BUILD=true`.

## Keeping up with upstream

```bash
git remote add upstream https://github.com/edde746/plezy.git   # once
git fetch upstream && git merge upstream/main
```

The port keeps its changes small and additive so that merges stay cheap. Most conflicts will be in
`lib/mpv/player/player.dart` (the backend factory) and `pubspec.yaml`.
