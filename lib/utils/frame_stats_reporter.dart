import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'app_logger.dart';
import 'remote_log_sink.dart';

/// Percentiles and jank count over one window of frames.
@immutable
class FrameStatsSummary {
  const FrameStatsSummary({
    required this.frames,
    required this.buildP50,
    required this.buildP90,
    required this.buildP99,
    required this.rasterP50,
    required this.rasterP90,
    required this.rasterP99,
    required this.worstTotal,
    required this.janky,
  });

  final int frames;
  final double buildP50;
  final double buildP90;
  final double buildP99;
  final double rasterP50;
  final double rasterP90;
  final double rasterP99;

  /// Slowest frame's build plus raster time, ms.
  final double worstTotal;

  /// Frames whose build or raster phase overran [budgetMs].
  final int janky;

  /// Summarises per-frame build and raster times (ms, same length). Null
  /// when there were no frames.
  static FrameStatsSummary? of(List<double> buildMs, List<double> rasterMs, {double budgetMs = 1000 / 60}) {
    assert(buildMs.length == rasterMs.length);
    if (buildMs.isEmpty) return null;
    final build = [...buildMs]..sort();
    final raster = [...rasterMs]..sort();
    var janky = 0;
    var worst = 0.0;
    for (var i = 0; i < buildMs.length; i++) {
      if (buildMs[i] > budgetMs || rasterMs[i] > budgetMs) janky++;
      worst = math.max(worst, buildMs[i] + rasterMs[i]);
    }
    return FrameStatsSummary(
      frames: buildMs.length,
      buildP50: percentile(build, 50),
      buildP90: percentile(build, 90),
      buildP99: percentile(build, 99),
      rasterP50: percentile(raster, 50),
      rasterP90: percentile(raster, 90),
      rasterP99: percentile(raster, 99),
      worstTotal: worst,
      janky: janky,
    );
  }

  /// Nearest-rank percentile of an ascending list.
  @visibleForTesting
  static double percentile(List<double> sorted, int p) {
    if (sorted.isEmpty) return 0;
    final rank = (p / 100 * sorted.length).ceil().clamp(1, sorted.length);
    return sorted[rank - 1];
  }

  String _ms(double v) => v.toStringAsFixed(1);

  @override
  String toString() =>
      'frames=$frames build p50/p90/p99=${_ms(buildP50)}/${_ms(buildP90)}/${_ms(buildP99)}ms '
      'raster p50/p90/p99=${_ms(rasterP50)}/${_ms(rasterP90)}/${_ms(rasterP99)}ms '
      'worst=${_ms(worstTotal)}ms janky=$janky (${(janky * 100 / frames).toStringAsFixed(1)}%)';
}

/// Logs frame timings every [interval] as `FrameStats: ...` so the owner can
/// measure smoothness on a TV through the LAN log sink. Only runs when the
/// build passes REMOTE_LOG_URL; idle windows (no frames drawn) log nothing.
class FrameStatsReporter {
  FrameStatsReporter._(this._interval);

  static FrameStatsReporter? _instance;

  final Duration _interval;
  final List<double> _build = [];
  final List<double> _raster = [];
  Timer? _timer;

  /// Starts the reporter when remote logging is on. Safe to call repeatedly.
  static void maybeStart({bool? enabled, Duration interval = const Duration(seconds: 30)}) {
    if (!(enabled ?? RemoteLogSink.enabled) || _instance != null) return;
    final reporter = _instance = FrameStatsReporter._(interval);
    SchedulerBinding.instance.addTimingsCallback(reporter._onTimings);
    reporter._timer = Timer.periodic(interval, (_) => reporter.flush());
    appLogger.i('FrameStats: reporting every ${interval.inSeconds}s');
  }

  @visibleForTesting
  static FrameStatsReporter? get debugInstance => _instance;

  @visibleForTesting
  static void debugStop() {
    final reporter = _instance;
    if (reporter == null) return;
    SchedulerBinding.instance.removeTimingsCallback(reporter._onTimings);
    reporter._timer?.cancel();
    _instance = null;
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      addFrame(timing.buildDuration.inMicroseconds / 1000, timing.rasterDuration.inMicroseconds / 1000);
    }
  }

  @visibleForTesting
  void addFrame(double buildMs, double rasterMs) {
    _build.add(buildMs);
    _raster.add(rasterMs);
  }

  /// Logs and clears the current window.
  @visibleForTesting
  FrameStatsSummary? flush() {
    final summary = FrameStatsSummary.of(_build, _raster);
    _build.clear();
    _raster.clear();
    if (summary != null) appLogger.i('FrameStats: ${_interval.inSeconds}s $summary');
    return summary;
  }
}
