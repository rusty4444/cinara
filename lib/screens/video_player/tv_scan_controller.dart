import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../focus/dpad_navigator.dart';
import '../../utils/app_logger.dart';

/// Which way a TV scan moves.
enum TvScanDirection { forward, backward }

/// Remote-style fast scan for TV (Plezy 3.0's Apple TV behaviour on the
/// Samsung remote), implemented as preview-then-commit.
///
/// - A single left/right press is left to the existing skip paths (hidden
///   chrome: the badged skip; seek bar: the timeline's own step).
/// - Holding left/right (the first key repeat) or pressing FF/RW starts a
///   scan at 2×; each further press in the same direction steps to 3× and
///   4×, a press the other way steps down and then reverses at 2×.
/// - While scanning, playback is paused and only [target] moves (on a
///   timer, never by changing the playback rate); OK or Play commits a single
///   seek to it and resumes, Pause commits without resuming, Back cancels and
///   leaves the playhead where it was.
/// - Down with the chrome hidden opens chapters/info.
///
/// The widget layer owns the side effects through callbacks, so this class
/// holds no player reference and is unit-testable under `fake_async`.
///
/// Hook points (see the lane report): `_handleControlsKeyEvent` in
/// `lib/widgets/video_controls/parts/key_events.dart` calls [handleKey] first
/// with `chromeHidden: !_showControls`, and `_handleTimelineKeyEvent` in
/// `lib/widgets/video_controls/desktop_video_controls.dart` calls it first with
/// `chromeHidden: false` through `DesktopVideoControls.onTvScanKey`. A seek-bar
/// thumbnail preview can follow [target] while [scanning].
class TvScanController extends ChangeNotifier {
  TvScanController({
    required this._position,
    required this._duration,
    required this._skipSeconds,
    required this._onScanStarted,
    required this._onCommit,
    required this._onOpenChaptersOrInfo,
    this.tick = const Duration(milliseconds: 200),
  });

  /// Scan speeds shown on screen, slowest first.
  static const List<int> speeds = [2, 3, 4];

  final Duration Function() _position;
  final Duration Function() _duration;

  /// The configured skip amount, in seconds. One second of scanning at
  /// speed N moves the target by N skips.
  final int Function() _skipSeconds;

  /// A scan began: pause playback and abandon any pending skip/scrub.
  final VoidCallback _onScanStarted;

  /// Seek to the target; [resume] asks for playback to continue.
  final void Function(Duration target, {required bool resume}) _onCommit;

  /// Down with the chrome hidden.
  final VoidCallback _onOpenChaptersOrInfo;

  final Duration tick;

  Timer? _timer;
  TvScanDirection? _direction;
  int _speedIndex = 0;
  Duration? _target;

  /// The key that started the scan is still held: its repeats and release
  /// belong to the scan, not to a new press.
  LogicalKeyboardKey? _heldKey;

  bool get scanning => _direction != null;
  TvScanDirection? get direction => _direction;
  int get speed => speeds[_speedIndex];
  Duration? get target => _target;

  /// Start scanning, or step the running scan, in [direction].
  void press(TvScanDirection direction) {
    if (!scanning) {
      _start(direction);
      return;
    }
    if (direction == _direction) {
      if (_speedIndex < speeds.length - 1) _speedIndex++;
    } else if (_speedIndex > 0) {
      _speedIndex--;
    } else {
      _direction = direction;
    }
    appLogger.i('TvScan: ${_direction!.name} ${speed}x');
    notifyListeners();
  }

  void _start(TvScanDirection direction) {
    final duration = _duration();
    if (duration <= Duration.zero) return;
    _direction = direction;
    _speedIndex = 0;
    _target = _clamp(_position(), duration);
    _onScanStarted();
    _timer?.cancel();
    _timer = Timer.periodic(tick, (_) => _advance());
    appLogger.i('TvScan: start ${direction.name} at ${_target!.inSeconds}s');
    notifyListeners();
  }

  void _advance() {
    final direction = _direction;
    final target = _target;
    if (direction == null || target == null) return;
    final perSecondMs = speed * _skipSeconds().clamp(1, 120) * 1000;
    final stepMs = perSecondMs * tick.inMilliseconds ~/ 1000;
    final next = _clamp(
      target + Duration(milliseconds: direction == TvScanDirection.forward ? stepMs : -stepMs),
      _duration(),
    );
    if (next == target) return;
    _target = next;
    notifyListeners();
  }

  static Duration _clamp(Duration value, Duration duration) {
    if (value < Duration.zero) return Duration.zero;
    if (duration > Duration.zero && value > duration) return duration;
    return value;
  }

  /// Seek to the target and stop scanning. Returns the committed target.
  Duration? commit({bool resume = true}) {
    final target = _target;
    if (!scanning || target == null) return null;
    _stop();
    appLogger.i('TvScan: commit at ${target.inSeconds}s resume=$resume');
    _onCommit(target, resume: resume);
    return target;
  }

  /// Stop scanning without seeking.
  void cancel() {
    if (!scanning) return;
    appLogger.i('TvScan: cancelled');
    _stop();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _direction = null;
    _speedIndex = 0;
    _target = null;
    notifyListeners();
  }

  static TvScanDirection? _arrowDirection(LogicalKeyboardKey key) {
    if (key.isRightKey) return TvScanDirection.forward;
    if (key.isLeftKey) return TvScanDirection.backward;
    return null;
  }

  static TvScanDirection? _transportScanDirection(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.mediaFastForward) return TvScanDirection.forward;
    if (key == LogicalKeyboardKey.mediaRewind) return TvScanDirection.backward;
    return null;
  }

  /// Route one key event. Returns true when the scan owns it, in which case
  /// the caller must return [KeyEventResult.handled] and do nothing else.
  ///
  /// [chromeHidden] is true on the bare player surface and false on the
  /// focused seek bar. Back is not handled here: callers cancel through
  /// their own Back staging (see [cancel]) so the coordinator sees the key.
  bool handleKey(KeyEvent event, {required bool chromeHidden}) {
    final key = event.logicalKey;
    final arrow = _arrowDirection(key);
    final transport = _transportScanDirection(key);

    // The press that started the scan: its repeats and release are spent.
    if (_heldKey != null && key == _heldKey) {
      if (event is KeyUpEvent) {
        _heldKey = null;
        return true;
      }
      if (event is KeyRepeatEvent) return true;
      // A fresh press of the same key: its release was lost; start over.
      _heldKey = null;
    }

    if (scanning) {
      if (arrow != null || transport != null) {
        if (event is KeyDownEvent) {
          press((arrow ?? transport)!);
          _heldKey = key;
        }
        return true;
      }
      if (key.isSelectKey ||
          key == LogicalKeyboardKey.mediaPlay ||
          key == LogicalKeyboardKey.play ||
          key == LogicalKeyboardKey.mediaPlayPause) {
        if (event is KeyDownEvent) {
          commit();
          _heldKey = key;
        }
        return true;
      }
      if (key == LogicalKeyboardKey.mediaPause || key == LogicalKeyboardKey.pause) {
        if (event is KeyDownEvent) {
          commit(resume: false);
          _heldKey = key;
        }
        return true;
      }
      if (key.isDownKey && chromeHidden) {
        if (event is KeyDownEvent) {
          cancel();
          _heldKey = key;
          _onOpenChaptersOrInfo();
        }
        return true;
      }
      return false;
    }

    if (transport != null) {
      if (event is KeyDownEvent) {
        press(transport);
        _heldKey = key;
      }
      return true;
    }
    // A held arrow: the first repeat turns the press into a scan. The press
    // itself already skipped through the caller's normal path.
    if (arrow != null && event is KeyRepeatEvent) {
      press(arrow);
      if (!scanning) return false;
      _heldKey = key;
      return true;
    }
    if (key.isDownKey && chromeHidden && event is KeyDownEvent) {
      _heldKey = key;
      _onOpenChaptersOrInfo();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
