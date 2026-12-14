import 'dart:async';

import 'package:flutter/foundation.dart';

import '../utils/app_logger.dart';

/// Holds background endpoint optimization (the latency sweep and the HTTPS
/// upgrade of a server's first working endpoint) until Home has drawn its
/// first content on a cold start.
///
/// On Samsung TVs the sweep fired dozens of concurrent probes the moment a
/// server connected, and the HTTPS upgrade switched the live client to a
/// `plex.direct` endpoint mid-startup. Home's own requests stalled behind both
/// until the sweep timed out, so Home appeared 7–12 s after the main screen
/// (startup log, 2026-12-15). Nothing here is needed to show Home: the first
/// working endpoint already serves it.
///
/// The gate is closed only between [arm] (cold start, before the profile
/// binder runs) and [open] (Home's first load settled) or [maxHold],
/// whichever comes first. Unarmed — tests, reconnects, later binds — it never
/// waits.
class StartupNetworkGate {
  StartupNetworkGate._();

  static final StartupNetworkGate instance = StartupNetworkGate._();

  /// Upper bound on the hold when no Home load ever settles (another start
  /// tab, an offline launch).
  static const defaultMaxHold = Duration(seconds: 15);

  Completer<void>? _completer;
  Timer? _maxHoldTimer;
  Stopwatch? _heldFor;
  bool _armed = false;

  /// Whether the gate is currently holding background work.
  bool get isHolding => _completer != null && !_completer!.isCompleted;

  /// Close the gate for the cold start. Only the first call per process
  /// arms it; later calls (profile switches) are ignored so they never delay
  /// endpoint optimization again.
  void arm({Duration maxHold = defaultMaxHold}) {
    if (_armed) return;
    _armed = true;
    _completer = Completer<void>();
    _heldFor = Stopwatch()..start();
    _maxHoldTimer = Timer(maxHold, () => open('max_hold'));
    appLogger.i('Startup network gate: holding endpoint optimization until Home shows content');
  }

  /// Release everything waiting in [whenOpen]. Idempotent.
  void open(String reason) {
    final completer = _completer;
    if (completer == null || completer.isCompleted) return;
    _maxHoldTimer?.cancel();
    _maxHoldTimer = null;
    appLogger.i('Startup network gate: opened', error: {'reason': reason, 'heldMs': _heldFor?.elapsedMilliseconds});
    completer.complete();
  }

  /// Completes immediately unless the gate is armed and still closed.
  Future<void> whenOpen() {
    final completer = _completer;
    if (completer == null || completer.isCompleted) return Future<void>.value();
    return completer.future;
  }

  @visibleForTesting
  void resetForTest() {
    _maxHoldTimer?.cancel();
    _maxHoldTimer = null;
    final completer = _completer;
    if (completer != null && !completer.isCompleted) completer.complete();
    _completer = null;
    _heldFor = null;
    _armed = false;
  }
}
