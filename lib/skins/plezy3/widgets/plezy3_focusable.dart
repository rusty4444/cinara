import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';

/// Builds a control from its focus state.
typedef Plezy3FocusBuilder = Widget Function(BuildContext context, bool focused);

/// The skin's one focus primitive: a D-pad/keyboard/pointer target that owns
/// arrow traversal (geometric, so rows and grids need no wiring), Select /
/// Enter activation and edge callbacks for leaving a screen region (for
/// example Left from the first card into the sidebar).
///
/// Arrow keys move with [FocusNode.focusInDirection]; when nothing lies in
/// that direction the matching edge callback runs, otherwise the key is left
/// to the ancestors (Back, media keys and unknown keys always are).
class Plezy3Focusable extends StatefulWidget {
  const Plezy3Focusable({
    super.key,
    required this.builder,
    this.onSelect,
    this.onLongSelect,
    this.focusNode,
    this.autofocus = false,
    this.onFocusChange,
    this.onLeftEdge,
    this.onRightEdge,
    this.onUpEdge,
    this.onDownEdge,
    this.semanticLabel,
    this.edgeFirst = const {},
    this.scrollAlignment = 0.12,
  });

  /// Where a newly focused control is scrolled to inside every scrollable
  /// around it (0 = leading edge): near the start, as the 3.0 rows keep the
  /// focused card at the left. Null leaves scrolling to the traversal policy.
  final double? scrollAlignment;

  final Plezy3FocusBuilder builder;

  /// Directions whose edge callback runs straight away instead of after a
  /// failed geometric move (a bar whose Down must go through its screen's
  /// own focus hand-off).
  final Set<TraversalDirection> edgeFirst;
  final VoidCallback? onSelect;

  /// Context-menu key (or long press) on the focused control.
  final VoidCallback? onLongSelect;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<bool>? onFocusChange;
  final VoidCallback? onLeftEdge;
  final VoidCallback? onRightEdge;
  final VoidCallback? onUpEdge;
  final VoidCallback? onDownEdge;
  final String? semanticLabel;

  /// Focus nodes whose [Plezy3Focusable] glides itself into view.
  static final Expando<bool> _selfScrolling = Expando<bool>('plezy3SelfScrolling');

  /// Traversal callback for the skin's scrolling groups: a control that
  /// scrolls itself into view on focus ([scrollAlignment]) only takes focus,
  /// so arrow moves glide once instead of the default traversal snapping the
  /// list (a zero-length ensureVisible) and the control then gliding from
  /// there. Other nodes keep the default behaviour.
  static void requestFocusCallback(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    if (_selfScrolling[node] == true) {
      node.requestFocus();
      return;
    }
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
      node,
      alignmentPolicy: alignmentPolicy,
      alignment: alignment,
      duration: duration,
      curve: curve,
    );
  }

  /// Reading-order traversal using [requestFocusCallback].
  static FocusTraversalPolicy traversalPolicy() =>
      ReadingOrderTraversalPolicy(requestFocusCallback: requestFocusCallback);

  @override
  State<Plezy3Focusable> createState() => _Plezy3FocusableState();
}

class _Plezy3FocusableState extends State<Plezy3Focusable> {
  FocusNode? _ownNode;
  bool _focused = false;

  FocusNode get _node => widget.focusNode ?? (_ownNode ??= FocusNode(debugLabel: 'plezy3_focusable'));

  @override
  void dispose() {
    _ownNode?.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!event.isActionable) {
      // Swallow the matching key-up of an activation so no ancestor sees a
      // stray release.
      if (event is KeyUpEvent && event.logicalKey.isSelectKey && widget.onSelect != null) return KeyEventResult.handled;
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key.isSelectKey) {
      if (event is KeyRepeatEvent) return KeyEventResult.handled;
      final onSelect = widget.onSelect;
      if (onSelect == null) return KeyEventResult.ignored;
      onSelect();
      return KeyEventResult.handled;
    }
    if (key.isContextMenuKey && widget.onLongSelect != null) {
      widget.onLongSelect!();
      return KeyEventResult.handled;
    }
    final (TraversalDirection? direction, VoidCallback? edge) = switch (key) {
      LogicalKeyboardKey.arrowLeft => (TraversalDirection.left, widget.onLeftEdge),
      LogicalKeyboardKey.arrowRight => (TraversalDirection.right, widget.onRightEdge),
      LogicalKeyboardKey.arrowUp => (TraversalDirection.up, widget.onUpEdge),
      LogicalKeyboardKey.arrowDown => (TraversalDirection.down, widget.onDownEdge),
      _ => (null, null),
    };
    if (direction == null) return KeyEventResult.ignored;
    if (edge != null && widget.edgeFirst.contains(direction)) {
      edge();
      return KeyEventResult.handled;
    }
    if (node.focusInDirection(direction)) return KeyEventResult.handled;
    if (edge != null) {
      edge();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    Plezy3Focusable._selfScrolling[_node] = widget.scrollAlignment != null ? true : null;
    return Semantics(
      button: widget.onSelect != null,
      label: widget.semanticLabel,
      onTap: widget.onSelect,
      child: Focus(
        focusNode: _node,
        autofocus: widget.autofocus,
        onKeyEvent: _onKey,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
          final alignment = widget.scrollAlignment;
          if (focused && alignment != null && Scrollable.maybeOf(context) != null) {
            Scrollable.ensureVisible(
              context,
              alignment: alignment,
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
            );
          }
          widget.onFocusChange?.call(focused);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect,
          onLongPress: widget.onLongSelect,
          child: widget.builder(context, _focused),
        ),
      ),
    );
  }
}
