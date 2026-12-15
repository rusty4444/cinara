import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/cinara_build_config.dart';
import 'package:plezy/services/trackers/tracker_constants.dart';

void main() {
  tearDown(() => CinaraBuildConfig.debugEnableAll = true);

  test('a default build hides every service that needs its own keys or server', () {
    CinaraBuildConfig.debugEnableAll = false;

    expect(CinaraBuildConfig.hasServer, isFalse);
    expect(CinaraBuildConfig.hasDiscord, isFalse);
    expect(CinaraBuildConfig.hasSentry, isFalse);
    for (final service in TrackerService.values) {
      expect(CinaraBuildConfig.trackerAvailable(service), isFalse, reason: service.name);
    }
  });

  test('no upstream Plezy endpoint or app registration is compiled in', () {
    expect(CinaraBuildConfig.serverUrl, isEmpty);
    expect(CinaraBuildConfig.sentryDsn, isEmpty);
    expect(CinaraBuildConfig.discordAppId, isEmpty);
    expect(CinaraBuildConfig.traktClientId, isEmpty);
    expect(CinaraBuildConfig.traktClientSecret, isEmpty);
    expect(CinaraBuildConfig.malClientId, isEmpty);
    expect(CinaraBuildConfig.mdblistClientId, isEmpty);
    expect(CinaraBuildConfig.simklClientId, isEmpty);
  });
}
