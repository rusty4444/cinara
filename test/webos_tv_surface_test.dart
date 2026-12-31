import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/main.dart' as app;
import 'package:plezy/mpv/webos_video_surface.dart';
import 'package:plezy/utils/app_cache_directory.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Implements what path_provider_webos does: no application cache path.
class _LgPaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _LgPaths(this.temp);
  final String temp;
  @override
  Future<String?> getTemporaryPath() async => temp;
}

void main() {
  test('cache directory falls back to temp when the platform has none', () async {
    final previous = PathProviderPlatform.instance;
    addTearDown(() => PathProviderPlatform.instance = previous);
    PathProviderPlatform.instance = _LgPaths(Directory.systemTemp.path);
    expect((await appCacheDirectory()).path, Directory.systemTemp.path);
  });

  for (final width in [1920.0, 3840.0]) {
    testWidgets('a $width-wide LG surface lays out at 960x540 and the video plane covers it', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, width * 9 / 16);
      addTearDown(tester.view.reset);
      final plane = GlobalKey();
      var logical = Size.zero;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => app.FormFactorScale(fitTvWidth: true, child: child),
          home: Builder(
            builder: (context) {
              logical = MediaQuery.sizeOf(context);
              return WebosUnscaledPlane(child: SizedBox.expand(key: plane));
            },
          ),
        ),
      );
      expect(logical, const Size(960, 540));
      // The plugin reads exactly these two values.
      final box = plane.currentContext!.findRenderObject()! as RenderBox;
      expect(box.size, Size(width, width * 9 / 16));
      expect(box.localToGlobal(Offset.zero), Offset.zero);
    });
  }
}
