import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/settings_service.dart';

import '../test_helpers/prefs.dart';

void main() {
  late SettingsService svc;

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    svc = await SettingsService.getInstance();
  });

  test('off by default: every row follows the episode poster setting', () async {
    await svc.write(SettingsService.episodePosterMode, EpisodePosterMode.seasonPoster);
    expect(svc.read(SettingsService.continueWatchingThumbnails), isFalse);
    expect(svc.cardEpisodePosterMode(), EpisodePosterMode.seasonPoster);
    expect(svc.cardEpisodePosterMode(continueWatching: true), EpisodePosterMode.seasonPoster);
  });

  test('on: Continue Watching gets thumbnails, other rows keep a poster choice', () async {
    await svc.write(SettingsService.continueWatchingThumbnails, true);
    await svc.write(SettingsService.episodePosterMode, EpisodePosterMode.seasonPoster);
    expect(svc.cardEpisodePosterMode(continueWatching: true), EpisodePosterMode.episodeThumbnail);
    expect(svc.cardEpisodePosterMode(), EpisodePosterMode.seasonPoster);
  });

  test('on with thumbnails chosen globally: other rows fall back to the series poster', () async {
    await svc.write(SettingsService.continueWatchingThumbnails, true);
    await svc.write(SettingsService.episodePosterMode, EpisodePosterMode.episodeThumbnail);
    expect(svc.cardEpisodePosterMode(continueWatching: true), EpisodePosterMode.episodeThumbnail);
    expect(svc.cardEpisodePosterMode(), EpisodePosterMode.seriesPoster);
  });
}
