# Cinara on Samsung Tizen TVs

Cinara is an independent fork of [Plezy](https://github.com/edde746/plezy) for Samsung Smart TVs running
Tizen 6.0 or later, built with [flutter-tizen](https://github.com/flutter-tizen/flutter-tizen). It is not affiliated
with or endorsed by the Plezy project. Plezy's code is GPL-3.0, and this fork is too. See [TRADEMARKS.md](TRADEMARKS.md)
before distributing a build. This page covers the platform port; the [README](README.md) lists Cinara's features.

## What changed from upstream

| Area | Upstream | Tizen port |
| --- | --- | --- |
| Video and audio playback | libmpv / ExoPlayer | Tizen native media player through `video_player_videohole` (`lib/mpv/player/platform/player_tizen.dart`) |
| Video output | Native texture or plane | Hardware overlay plane behind a hole in the Flutter surface (`lib/mpv/tizen_video_surface.dart`) |
| Platform detection | `Platform.isLinux` means Linux desktop | `--dart-define=TIZEN_BUILD=true` switches on TV mode and gates every Linux desktop path (`lib/utils/tizen_build.dart`) |
| Plugins | Android/Apple/desktop implementations | Tizen implementations of path_provider, shared_preferences, url_launcher, package_info_plus, device_info_plus, connectivity_plus and wakelock_plus |
| OS media controls, gamepad service | Enabled | Disabled (the remote's keys arrive as normal key events) |

## Known limitations

- **Why not AVPlay.** Samsung's AVPlay/PlusPlayer (`video_player_avplay`) never finishes preparing media on a retail
  TV signed with a public Samsung certificate, even a plain H.264 MP4
  ([flutter-tizen/plugins#1206](https://github.com/flutter-tizen/plugins/issues/1206)). The native player has no such
  restriction and plays direct-play MKV and MP4, including HEVC and AC3.
- **Audio conversion.** Samsung TVs cannot decode DTS, TrueHD or FLAC in video files. Cinara automatically chooses a compatible same-language audio track when one exists; otherwise it asks the server to copy the video untouched and convert only the audio, preferring Dolby Digital so surround sound survives ARC/eARC. A track explicitly chosen by the viewer is converted rather than swapped.
- **Transcoded streams are HLS.** The native player uses these for automatic audio-only conversion as well as quality-capped playback.
- **Subtitles.** Embedded text tracks render as plain captions. Image subtitles (PGS, VobSub), ASS styling and
  external sidecar files are not supported yet. Ask the server to burn them in instead.
- **mpv-only features**, such as shaders, audio passthrough settings, the mpv config screen, secondary subtitles and
  display-mode matching, do nothing on this backend.
- **Tested on** a 2024 Samsung UA98DU9000 (Tizen 9.0) with the `api6.5` build: direct play of an HEVC + AC3 MKV.

## Debug logging

A retail TV does not expose its system log. For development, build with
`REMOTE_LOG_URL=http://<your-computer>:<port>/log scripts/tizen/build.sh 6.5 <profile>` and the app POSTs its
(already redacted) log lines to that URL. It is off unless that variable is set.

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
   Or re-sign a `…-generic` artefact locally: `tizen package -t tpk -s <your-profile> -- cinara-…tpk`.
4. Install it: `sdb connect <tv-ip>` and then `sdb install cinara-…tpk`. Alternatively, run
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
