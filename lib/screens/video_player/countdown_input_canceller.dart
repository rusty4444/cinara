import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

/// Watches for any viewer input while a countdown runs and reports the first
/// one through [onInput], once per [arm].
///
/// Used by the Up Next prompt: a key or remote press, a tap, or the press
/// that opens a menu stops the auto-play countdown. It never consumes the
/// event — the press still moves focus, activates Play Next, opens the menu.
///
/// Listens at the binding level ([HardwareKeyboard] handler and a global
/// pointer route) so it sees input wherever focus sits, including inside a
/// sheet or the controls, without touching the focus tree.
class CountdownInputCanceller {
  CountdownInputCanceller({required this._onInput, this._keyboard, this._pointerRouter});

  final void Function() _onInput;
  final HardwareKeyboard? _keyboard;
  final PointerRouter? _pointerRouter;
  bool _armed = false;

  bool get armed => _armed;

  HardwareKeyboard get _resolvedKeyboard => _keyboard ?? HardwareKeyboard.instance;
  PointerRouter get _resolvedRouter => _pointerRouter ?? GestureBinding.instance.pointerRouter;

  /// Start listening. Idempotent.
  void arm() {
    if (_armed) return;
    _armed = true;
    _resolvedKeyboard.addHandler(_handleKey);
    _resolvedRouter.addGlobalRoute(_handlePointer);
  }

  /// Stop listening without reporting. Idempotent.
  void disarm() {
    if (!_armed) return;
    _armed = false;
    _resolvedKeyboard.removeHandler(_handleKey);
    _resolvedRouter.removeGlobalRoute(_handlePointer);
  }

  void dispose() => disarm();

  void _fire() {
    if (!_armed) return;
    disarm();
    _onInput();
  }

  bool _handleKey(KeyEvent event) {
    // Only a fresh press: the release of the key that finished the previous
    // action, or an auto-repeat already in flight, is not a new decision.
    if (event is KeyDownEvent) _fire();
    return false;
  }

  void _handlePointer(PointerEvent event) {
    if (event is PointerDownEvent) _fire();
  }
}
