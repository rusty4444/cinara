import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:plezy/utils/app_logger.dart' show appLogger;
import 'package:plezy/utils/frame_stats_reporter.dart';

class _All extends LogFilter {
  @override
  bool shouldLog(LogEvent event) => true;
}

class _Recorder extends LogOutput {
  final lines = <String>[];
  @override
  void output(OutputEvent event) => lines.addAll(event.lines);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('percentile uses nearest rank', () {
    final sorted = [for (var i = 1; i <= 100; i++) i.toDouble()];
    expect(FrameStatsSummary.percentile(sorted, 50), 50);
    expect(FrameStatsSummary.percentile(sorted, 90), 90);
    expect(FrameStatsSummary.percentile(sorted, 99), 99);
    expect(FrameStatsSummary.percentile(const [7], 99), 7);
    expect(FrameStatsSummary.percentile(const [], 50), 0);
  });

  test('summary counts janky frames from either phase and the worst total', () {
    final summary = FrameStatsSummary.of([2, 3, 20, 4], [5, 30, 1, 6])!;
    expect(summary.frames, 4);
    expect(summary.janky, 2);
    expect(summary.worstTotal, 33);
    expect(summary.buildP50, 3);
    expect(summary.rasterP99, 30);
    expect(summary.toString(), contains('janky=2 (50.0%)'));
    expect(FrameStatsSummary.of(const [], const []), isNull);
  });

  group('reporter', () {
    late Logger previous;
    late _Recorder recorder;

    setUp(() {
      previous = appLogger;
      recorder = _Recorder();
      appLogger = Logger(output: recorder, printer: SimplePrinter(), filter: _All());
    });

    tearDown(() {
      FrameStatsReporter.debugStop();
      appLogger = previous;
    });

    test('does not start without remote logging', () {
      FrameStatsReporter.maybeStart(enabled: false);
      expect(FrameStatsReporter.debugInstance, isNull);
      expect(recorder.lines, isEmpty);
    });

    test('logs a FrameStats line per window and nothing when idle', () {
      FrameStatsReporter.maybeStart(enabled: true, interval: const Duration(hours: 1));
      final reporter = FrameStatsReporter.debugInstance!;
      reporter
        ..addFrame(4, 6)
        ..addFrame(5, 25);
      final summary = reporter.flush()!;
      expect(summary.frames, 2);
      expect(summary.janky, 1);
      expect(recorder.lines.where((l) => l.contains('FrameStats: 3600s frames=2')), hasLength(1));

      recorder.lines.clear();
      expect(reporter.flush(), isNull);
      expect(recorder.lines, isEmpty);
    });
  });
}
