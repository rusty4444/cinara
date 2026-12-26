<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/cinara-title.png" />
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/cinara-title-panel.png" />
    <img src="docs/brand/cinara-title-panel.png" alt="Cinara" width="560" />
  </picture>
</p>

<p align="center">
  <strong>A Plex, Jellyfin and Emby client for Samsung Tizen TVs.</strong><br />
  An independent fork of <a href="https://github.com/edde746/plezy">Plezy</a>, rebuilt for the TV and the remote.
</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> ·
  <a href="#whats-new-in-cinara">What's new</a> ·
  <a href="#installing">Installing</a> ·
  <a href="TIZEN.md">Tizen notes</a> ·
  <a href="#building">Building</a> ·
  <a href="#licence">Licence</a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/rusty4" target="_blank">
    <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="50">
  </a>
</p>

> [!NOTE]
> Cinara is an independent fork of [Plezy](https://github.com/edde746/plezy) 2.x for Samsung Smart TVs running Tizen
> 6.0 or later, built with [flutter-tizen](https://github.com/flutter-tizen/flutter-tizen). It is not affiliated with or
> endorsed by the Plezy project. Thanks to Plezy's author and contributors for the app this is built on.

## About

Cinara takes Plezy's Flutter client and makes it a TV app first: playback goes through Samsung's native media player,
everything is driven by the remote, and the interface is tuned for a TV's hardware. It keeps Plezy's support for
Plex, Jellyfin and Emby and adds TV-specific features, performance work and a new look on top.

Upstream Plezy 3.0 is a ground-up rewrite (Kotlin Multiplatform and SwiftUI) with no Flutter code, so Cinara stays on
the 2.x codebase. Useful 2.x pull requests from upstream are brought across, and selected ideas from 3.0 have been
rebuilt here, including an optional Modern skin based on Plezy 3.0's TV design.

## Screenshots

The app shots were captured from Cinara 2.30 signed in to Jellyfin's public demo server, whose library is old public-domain films and
open movies from the Blender Foundation.

<p>
  <img src="docs/screenshots/tv-home.jpg" width="49%" alt="TV interface: Discover with a featured film and the focused Continue Watching card" />
  <img src="docs/screenshots/mac-home.jpg" width="49%" alt="Mac: Discover with a featured film and Continue Watching" />
</p>
<p>
  <img src="docs/screenshots/mac-library.jpg" width="49%" alt="Mac: the Movies library as a poster grid" />
  <img src="docs/screenshots/mac-detail.jpg" width="49%" alt="Mac: a film's details, with genres, studio, director and formats" />
</p>
<p>
  <img src="docs/screenshots/iphone-home.jpg" width="24%" alt="iPhone: Discover" />
  <img src="docs/screenshots/iphone-detail.jpg" width="24%" alt="iPhone: a film's details" />
  <img src="docs/screenshots/iphone-library.jpg" width="24%" alt="iPhone: the Movies library" />
  <img src="docs/screenshots/ipad-library.jpg" width="24%" alt="iPad: the Movies library in the light theme" />
</p>

The Networks section, drawn by the app's own screens with invented sample titles:

<p>
  <img src="docs/screenshots/networks-home.jpg" width="49%" alt="Networks: a row of titles for each network, starting with Netflix and Disney+" />
  <img src="docs/screenshots/networks-wall.jpg" width="49%" alt="All networks: a wall of logo tiles grouped into sections, starting with Streaming" />
</p>

<p align="center">
  <img src="docs/screenshots/screensaver.gif" width="560" alt="The bouncing Cinara logo screensaver" /><br />
  <sub>The DVD-style screensaver (Settings → Appearance → Screensaver shows → Bouncing Cinara logo), at three times its
  real speed.</sub>
</p>

## Brand

<table>
  <tr>
    <td align="center"><img src="assets/cinara_icon.png" width="140" alt="Cinara app icon" /><br /><sub>App icon</sub></td>
    <td align="center"><img src="assets/cinara_logo.png" width="140" alt="Cinara logo" /><br /><sub>In-app logo</sub></td>
    <td align="center"><img src="docs/brand/cinara-loading.gif" width="140" alt="Animated Cinara loading logo" /><br /><sub>Loading animation</sub></td>
  </tr>
</table>

- **Name.** The app is called Cinara everywhere: the TV launcher, every screen and all 23 translations, the name Plex
  and Jellyfin show for this device, the app ID (`net.samrusselltech.cinara`), the `cinara://` link scheme and the
  release files.
- **App icon.** The neon glitch ring with a play button, on a black rounded tile with cleaned, anti-aliased edges.
- **In-app logo.** A transparent version of the mark on the sign-in and About screens.
- **Loading animation.** The logo breathes, a scanline sweeps down it and it glitches into green and magenta every
  few seconds. It replaces the spinner on the startup screen and on full-screen loading states (Home, Watchlist and
  other pages). It holds still when the TV's reduce-motion option is on.

## What's new in Cinara

Changes on top of Plezy 2.x. Anything that changes the app's behaviour has a setting, so it can be switched off.

### Built for Samsung TVs

- **Native playback.** Video and audio play through Samsung's native media player on a hardware overlay plane, with
  direct play of MKV and MP4 including HEVC and AC3. Samsung's AVPlay doesn't work on retail TVs with a public
  certificate, so it isn't used. See [TIZEN.md](TIZEN.md) for details and limitations.
- **Reliable start.** The buffering spinner clears on the first frame, subtitle cues are held correctly, and the
  player handles open/seek races, seeks requested before it's ready, and repeated errors without leaking the server
  token into error messages.
- **TV-ready plugins.** Tizen implementations of storage, preferences, links, device info, connectivity and keep-awake.
- **Debug logging.** Development builds can send their log, with sensitive values removed, to a computer on the
  local network.

### Faster and smoother

- **Faster cold start.** Continue Watching now appears about **1.2 seconds** after launch, down from around 11
  seconds. Background connection checks wait until Home has loaded, losing connection probes are cancelled as soon as
  one answers, the connection speed test is smaller, and switching to a secure address needs two good checks in a
  row. *Setting: General → Startup → Prefer Secure Local Connections.*
- **Smoother tile movement.** Moving between tiles no longer redraws blur effects: the blurred backdrop behind the rows
  is blurred once per image. The spotlight changes art once you pause on a tile instead of on every press, and
  dimming the other rows and scrolling library grids are cheaper and use the same easing.
  *Setting: Appearance → Smooth Focus Movement.*

### Remote and player

- **Remote keys.** Dedicated Play/Pause, Info overlay and Menu keys, and the remote's Play key starts the focused card.
- **Seek preview thumbnails.** Pressing left or right on the timeline shows a preview first and seeks after a short
  pause or on OK; Back cancels. *Setting under Video Playback.*
- **Fast scanning.** Hold a direction, or use the fast-forward and rewind keys, to scan at 2×, 3× and 4×.
- **Recovery.** When playback fails, the player offers to try transcoding or to reconnect.
- **Up Next.** Any key press cancels the Up Next countdown, and a setting controls the Play Next prompt.
- **Screensaver.** Appears when playback is paused or the app is idle.
- **Subtitle appearance.** Size (50–200 %), position and background opacity, in the player and on the TV's captions.
- **Clear delay labels.** Audio and subtitle delays read as "0.3 s later" or "In sync" instead of signed numbers.
- **Prerolls and cinema trailers.** Plays your Plex server's preroll and cinema trailers before movies.
- **Theme songs.** Plays Plex, Jellyfin and Emby theme songs on detail pages, with a volume setting.
- **Standby.** An optional setting closes the player when the TV goes into standby, and a setting controls the pause
  on-screen display.

### Home, browsing and Watchlist

- **Watchlist tab.** Your Plex watchlist in shelves with a chip bar, direct play of titles you already have (movies
  resume, shows go to On Deck) and a trailers row with trailer previews.
- **Watchlist badge.** A bright bookmark beside the year marks watchlisted titles on cards, the spotlight and detail
  pages. *Setting: Appearance → Mark Watchlist Titles.*
- **Blurred backdrop and compact rows.** Home shows a blurred backdrop behind the rows, and compact rows with View All.
- **Recently Added.** Merged across libraries and sorted newest first, with one sort control shared by libraries and
  View All.
- **Sidebar libraries.** Libraries can sit directly in the sidebar, spaced and aligned like the other items.
- **Full synopsis.** The spotlight and the TV detail page show the whole synopsis when it fits, and only shorten it
  when space runs out. On the detail page the title logo shrinks first.
- **Overview side panel.** A long overview opens in a side panel that scrolls with Up and Down; Back closes it.
- **Season progress.** Season chips and TV season headers show how much has been watched.
- **Quicker watched state.** Mark as Watched and Remove from Continue Watching can update instantly and undo themselves
  if the server refuses. *Setting, off by default.*
- **Context menu.** Add to Watchlist sits directly below Mark as Watched, and Plex items gain Refresh Metadata.
- **Spoiler protection.** Hides unwatched episode titles, including in playlists and downloads.
- **Collections.** Episodes started from a collection play through the collection's queue.

### Networks

- **Networks section.** A sidebar section that opens on a row of titles for each network or streaming service in your
  library, such as Netflix, Disney+, HBO Max, the ABC and the BBC. Each row holds up to 20 shows and movies, highest
  rated first. *Setting: Appearance → Show Networks in Sidebar.*
- **All networks.** A button at the top opens a wall of logo tiles for every network on your servers, grouped into
  Streaming, Australia, United States, United Kingdom, Kids, Japan and International. Each tile opens that network's
  page, with its shows and movies in one grid.
- **Shows and movies together.** Shows come from the network your server records for them (Plex networks, or studios
  on Jellyfin and Emby). Movies are matched by film studio, so Pixar and Marvel films sit under Disney+.
- **Logos.** 240 white logos ship with the app. They come from Wikimedia Commons and are credited in
  [assets/networks/CREDITS.md](assets/networks/CREDITS.md). They are trademarks of their owners and are used only to
  identify each network. A network without a logo shows its name.

### Live TV

- **Colour-coded guide.** Programmes are coloured by category, with a legend.
- **Header controls.** The guide's time controls sit in the header, with one "now" line across all channels.
- **Time-shift fix.** Skipping in time-shifted Live TV now goes the right way.

### Plex connections and sign-in

- **Manual server address.** Set a private IP or a trusted URL for a server, from sign-in or later from the profile
  editor.
- **Sign-in choice.** Choose automatic or manual setup when signing in.
- **Resilient connections.** The app retries server connections with backoff, keeps known servers during plex.tv
  outages, and shows "Needs sign-in" on a rejected token.
- **Subtitle fix.** A stale subtitle selection on the server no longer forces a burned-in subtitle the app can render
  itself.

### Optional Modern skin

A full alternative look based on Plezy 3.0's TV design: its own dark theme, navigation rail, Home, detail page, library
bar and player controls. Switch under **Appearance → Interface Style → Modern**; Classic stays the default. The skin
scales to the screen size each TV reports.

<p>
  <img src="docs/skin-modern/home.png" width="49%" alt="Modern skin: Home" />
  <img src="docs/skin-modern/detail.png" width="49%" alt="Modern skin: detail page" />
</p>

More screenshots are in [docs/skin-modern](docs/skin-modern/README.md). They're test captures with placeholder
artwork.

### Inherited from Plezy

Everything else comes from Plezy 2.x: Plex, Jellyfin and Emby servers, profiles and Plex Home users, libraries and
collections, music, Live TV and DVR, Explore and requests, Watch Together, tracker integrations (Trakt, Simkl,
MyAnimeList, AniList, MDBList) and extensive customisation. See [upstream Plezy](https://github.com/edde746/plezy) for
the full list.

### Services that need your own keys

Plezy runs a server and registers apps with Discord and the trackers for its own builds; a fork may not use them (see
[TRADEMARKS.md](TRADEMARKS.md)). Cinara ships none of those keys, so these features are off and their settings hidden
until a build supplies its own:

| Feature | Build setting |
| --- | --- |
| Trakt sign-in | `CINARA_TRAKT_CLIENT_ID`, `CINARA_TRAKT_CLIENT_SECRET` |
| Simkl sign-in | `CINARA_SIMKL_CLIENT_ID` |
| MDBList sign-in | `CINARA_MDBLIST_CLIENT_ID` |
| AniList sign-in | `CINARA_SERVER_URL` |
| MyAnimeList sign-in | `CINARA_SERVER_URL`, `CINARA_MAL_CLIENT_ID` |
| Log upload, Discord posters | `CINARA_SERVER_URL` |
| Discord Rich Presence | `CINARA_DISCORD_APP_ID` |
| Crash reports | `ENABLE_SENTRY=true`, `CINARA_SENTRY_DSN` |
| Desktop in-app updates | `ENABLE_UPDATE_CHECK=true`, `CINARA_APPCAST_URL` |
| Donation link | `ENABLE_DONATIONS=true`, `CINARA_DONATION_URL` |

Pass each with `--dart-define=NAME=value`. For `CINARA_SERVER_URL`, run your own copy of [`server/`](server/), which
is the tracker sign-in proxy, log store and poster host. Watch Together uses the public
[Open Watch Party](https://openwatch.party) relays, or your own.

## Installing

A retail Samsung TV only installs packages signed with a Samsung certificate that includes the TV's DUID, so builds
are not one-click installs. [TIZEN.md](TIZEN.md) explains how to enable Developer Mode, create a certificate and
install with `sdb`.

Pick the package that matches your TV:

| Package | TVs |
| --- | --- |
| `api6.0` | 2021 models (Tizen 6.0) |
| `api6.5` | 2022 to 2025 models (Tizen 6.5 to 9.0) |
| `api10.0` | 2026 models (Tizen 10.0) |

Release files are named `cinara-<version>-api<version>.tpk`. Tested on a 2024 Samsung UA98DU9000 (Tizen 9.0) and a
2025 Samsung QA77S85F, using the `api6.5` build.

> [!NOTE]
> Builds before 2.30.0 used the app ID `com.rusty4444.plezytizen`. Cinara 2.30.0 and later use
> `net.samrusselltech.cinara`, so they install as a separate app: sign in again, then remove the old one.

> [!TIP]
> Samsung's launcher caches an app's icon by version. If you install a build with a new icon over an older one at the
> same version, restart the TV to refresh it.

## Building

```bash
git clone https://github.com/flutter-tizen/flutter-tizen.git ~/flutter-tizen
export PATH="$HOME/flutter-tizen/bin:$PATH"
# Also needed: the Tizen SDK with NativeToolchain-Gcc-9.2 and the rootstrap for your API version,
# the .NET SDK, and a certificate profile.
scripts/tizen/build.sh 6.5 <security-profile>
```

After changing translations, run `dart run slang`. After changing model classes, run `scripts/codegen.sh`. Run the
tests with `flutter test`. `scripts/codegen/generate_cinara_icons.py` regenerates every platform's icon from
`assets/cinara_icon.png`, `assets/cinara_logo.png` and `docs/brand/cinara-title.png`.

## Other platforms

The Android, Android TV, iOS, tvOS, macOS, Windows and Linux projects from Plezy are still here and carry Cinara's
name, app ID, link scheme and icons, but only the Samsung Tizen build is tested. Ports are welcome: start with the
platform's own build steps in [CONTRIBUTING.md](CONTRIBUTING.md), and register your own store listings and signing
identities. The Windows MSIX publisher in `windows/build-msix.ps1` is a placeholder until a Store reservation exists.

## Keeping up with upstream

```bash
git remote add upstream https://github.com/edde746/plezy.git   # once
git fetch upstream
```

Upstream 2.x pull requests are cherry-picked onto an integration branch and tested before they're merged. Upstream
3.0 can't be merged, because it isn't Flutter.

## Licence

Cinara is licensed under [GPL-3.0](LICENSE), the same licence as Plezy. The licence covers the code, not the Plezy name
or logo; see [TRADEMARKS.md](TRADEMARKS.md).

As TRADEMARKS.md asks of a fork, Cinara has its own name, icons, app IDs, `cinara://` link scheme and release file
names, and uses none of the Plezy project's services or app registrations. Internal identifiers users never see stay
as they are, which TRADEMARKS.md allows and which keeps upstream changes easy to merge: the Dart package name `plezy`,
the `com.edde746.plezy` Kotlin package, native channel names and some source file names.

## Acknowledgements

- [Plezy](https://github.com/edde746/plezy) by edde746 and its contributors, which Cinara is forked from
- [Flutter](https://flutter.dev) and [flutter-tizen](https://github.com/flutter-tizen/flutter-tizen)
- [Plex Media Server](https://www.plex.tv), [Jellyfin](https://jellyfin.org) and [Emby](https://emby.media)
