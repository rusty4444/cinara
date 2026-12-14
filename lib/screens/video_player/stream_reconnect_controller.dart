import 'dart:async';

/// Result of one reconnect attempt.
enum StreamReconnectAttemptResult {
  /// The stream was reopened; the controller waits for [StreamReconnectController.onPlaybackResumed].
  reopened,

  /// The server did not answer (or refused): back off and try again.
  failed,

  /// Something else took over the player (Back, an item change, a source
  /// switch): stop without reporting a give-up.
  abandoned,
}

/// Reconnects an on-demand stream that dropped mid-playback.
///
/// Holds the position the stream died at and retries on a backoff schedule
/// until a reopened stream renders again ([onPlaybackResumed]), the schedule
/// runs out ([onGaveUp]), or the owner cancels. An error raised by a
/// reopened stream before it renders goes back through [onStreamFailed] and
/// counts as a failed attempt rather than a fresh drop, so the backoff keeps
/// growing and the resume position stays the one the viewer was at.
///
/// Timer-driven (no awaits on wall-clock) so tests can run it under
/// `fake_async`.
class StreamReconnectController {
  StreamReconnectController({
    required this._attempt,
    required this._onWaiting,
    required this._onGaveUp,
    this._schedule = defaultSchedule,
  });

  /// About two and a half minutes of retries: quick at first for a blip,
  /// then every 30 s for a server restart.
  static const List<Duration> defaultSchedule = [
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 30),
    Duration(seconds: 30),
    Duration(seconds: 30),
  ];

  final Future<StreamReconnectAttemptResult> Function(Duration resumePosition, int attempt) _attempt;
  final void Function(int attempt) _onWaiting;
  final void Function() _onGaveUp;
  final List<Duration> _schedule;

  Timer? _timer;
  int _attempts = 0;
  Duration? _resumePosition;
  bool _attemptInFlight = false;
  bool _failedDuringAttempt = false;
  int _generation = 0;

  /// A reconnect sequence is running (waiting, attempting, or waiting for
  /// the reopened stream's first frame).
  bool get active => _resumePosition != null;

  /// Attempts made so far in the current sequence.
  int get attempts => _attempts;

  /// Where playback resumes once the server answers.
  Duration? get resumePosition => _resumePosition;

  /// The stream dropped at [position]. Starts a sequence, or — while one is
  /// running — counts as the current attempt failing.
  void onStreamFailed(Duration position) {
    if (!active) {
      _resumePosition = position;
      _attempts = 0;
      _scheduleNext();
      return;
    }
    // A reopened stream died before it rendered: keep the original resume
    // point unless the new stream got further.
    if (position > _resumePosition!) _resumePosition = position;
    // An error raised while the attempt's reload is still running tears that
    // reload down (it then reports superseded); the attempt failed.
    if (_attemptInFlight) {
      _failedDuringAttempt = true;
      return;
    }
    _scheduleNext();
  }

  /// Skip the wait and try now (the failure view's Retry now button).
  void retryNow() {
    if (!active || _attemptInFlight) return;
    _timer?.cancel();
    _timer = null;
    unawaited(_run());
  }

  /// The reopened stream rendered: the sequence succeeded.
  void onPlaybackResumed() {
    if (!active) return;
    _reset();
  }

  /// Back, an item change, or disposal: stop silently.
  void cancel() => _reset();

  void dispose() => _reset();

  void _reset() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _resumePosition = null;
    _attempts = 0;
    _attemptInFlight = false;
    _failedDuringAttempt = false;
  }

  void _scheduleNext() {
    if (_attempts >= _schedule.length) {
      _reset();
      _onGaveUp();
      return;
    }
    final delay = _schedule[_attempts];
    _onWaiting(_attempts + 1);
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(_run());
    });
  }

  Future<void> _run() async {
    final position = _resumePosition;
    if (position == null || _attemptInFlight) return;
    final generation = _generation;
    _attemptInFlight = true;
    _failedDuringAttempt = false;
    _attempts++;
    StreamReconnectAttemptResult result;
    try {
      result = await _attempt(position, _attempts);
    } catch (_) {
      result = StreamReconnectAttemptResult.failed;
    }
    if (generation != _generation) return;
    _attemptInFlight = false;
    if (_failedDuringAttempt) {
      _failedDuringAttempt = false;
      result = StreamReconnectAttemptResult.failed;
    }
    switch (result) {
      case StreamReconnectAttemptResult.reopened:
        // Wait for onPlaybackResumed, or for the reopened stream to fail.
        return;
      case StreamReconnectAttemptResult.failed:
        _scheduleNext();
      case StreamReconnectAttemptResult.abandoned:
        _reset();
    }
  }
}
