# Modern skin — review screenshots

Settings › Appearance › Interface Style › Modern (default Classic). The skin is based on Plezy 3.0's TV design.

1920×1080 captures of the skin's widgets with placeholder artwork, made by
`test/skins/plezy3_skin_screenshots_test.dart`:

    PLEZY_SKIN_SHOTS=1 flutter test test/skins/plezy3_skin_screenshots_test.dart

| File | Shows |
| --- | --- |
| home.png | Rail (collapsed) + home: Continue Watching wide cards (first focused), shortcut pills, poster rows |
| home-shortcuts.png | Focus on the shortcut pill row |
| home-posters.png | Focus in the first poster row |
| rail-expanded.png | Rail focused: labels shown, profile avatar at the bottom |
| detail.png | Show detail: title, year · rating · genre, score, synopsis, white Play "S9 E2", round actions, file info |
| detail-episodes.png | Detail scrolled to the season chips and episode list |
| library.png | Library top bar (library and view chips, icon actions) over a poster grid |
| player.png | Player overlay: title/back, thin seek bar with "-remaining · total", transport around the white play disc, track buttons right |

Notes: the library grid and the Filters/Sort/grouping chips in `library.png`
are drawn with skin widgets for the mock-up; in the app they are the existing
browse grid and chip bar, restyled by the skin's theme (white focus ring,
12 px corners). The player buttons other than play/pause are the app's own
`VideoControlButton`s.
