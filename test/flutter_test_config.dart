import 'dart:async';

import 'package:plezy/services/cinara_build_config.dart';

/// Runs before every test file. A default Cinara build hides the services that
/// need its own keys or server (see [CinaraBuildConfig]); the suite exercises
/// them as if a build had supplied those, apart from tests that reset this.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  CinaraBuildConfig.debugEnableAll = true;
  await testMain();
}
