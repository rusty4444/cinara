import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/locked_hub_controller.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/season_watch_progress.dart';
import 'package:plezy/widgets/tv_browse_rail.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    LocaleSettings.setLocaleSync(AppLocale.en);
    await SettingsService.getInstance();
  });

  testWidgets('season hub headers show their watch progress', (tester) async {
    final serverManager = MultiServerManager();
    final episode = testMediaItem(id: 'episode_1', backend: MediaBackend.plex, kind: MediaKind.episode);
    final hubs = [
      MediaHub(id: 'detail_season_0', title: 'Season 1', type: 'episode', items: [episode], size: 1),
      MediaHub(id: 'cast', title: 'Cast', type: 'episode', items: [episode], size: 1),
    ];
    final calls = <String>[];

    await tester.pumpWidget(
      ChangeNotifierProvider<MultiServerProvider>(
        create: (_) => testMultiServerProvider(serverManager),
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(
            body: SizedBox(
              width: 1280,
              height: 720,
              child: TvBrowseRail(
                focusMemory: HubFocusMemory(),
                hubs: hubs,
                iconForHub: (_, _) => Icons.tv_rounded,
                headerAccessoryForHub: (context, hub, isActive, scale) {
                  calls.add(hub.id);
                  if (hub.id != 'detail_season_0') return null;
                  return SeasonProgressSummary(
                    progress: const SeasonWatchProgress(watched: 3, total: 10),
                    color: Colors.white,
                    scale: scale,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(calls, containsAll(['detail_season_0', 'cast']));
    expect(find.text('3/10'), findsOneWidget);
    expect(find.byKey(const ValueKey('season_progress_bar')), findsOneWidget);
  });
}
