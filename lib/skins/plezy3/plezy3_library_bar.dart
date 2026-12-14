import 'package:flutter/material.dart';

import 'plezy3_theme.dart';
import 'widgets/plezy3_controls.dart';

/// The Plezy 3 library top bar's dropdown chips: the library ("Movies ▾")
/// and the view ("Browse ▾"). The screen's own icon actions follow it in the
/// app bar, and the Browse view's Filters and Sort chips sit directly below.
///
/// Each chip reports its on-screen rect so the caller can anchor its menu.
class Plezy3LibraryBar extends StatelessWidget {
  const Plezy3LibraryBar({
    super.key,
    required this.libraryLabel,
    required this.libraryIcon,
    required this.viewLabel,
    required this.onPickLibrary,
    required this.onPickView,
    this.viewFocusNode,
    this.onNavigateDown,
    this.onNavigateLeft,
    this.onNavigateUp,
  });

  final String libraryLabel;
  final IconData libraryIcon;
  final String? viewLabel;
  final void Function(Rect anchor) onPickLibrary;
  final void Function(Rect anchor) onPickView;

  /// The screen's tab-chip node, so "focus the tab bar" lands here.
  final FocusNode? viewFocusNode;
  final VoidCallback? onNavigateDown;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;

  static Rect _rectOf(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return Rect.zero;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    const height = 52.0;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Builder(
            builder: (context) => Plezy3Pill(
              label: libraryLabel,
              icon: libraryIcon,
              dropdown: true,
              height: height,
              onSelect: () => onPickLibrary(_rectOf(context)),
              onLeftEdge: onNavigateLeft,
              onDownEdge: onNavigateDown,
              onUpEdge: onNavigateUp,
              edgeFirst: const {TraversalDirection.down, TraversalDirection.up},
            ),
          ),
          if (viewLabel != null) ...[
            const SizedBox(width: 14),
            Builder(
              builder: (context) => Plezy3Pill(
                label: viewLabel!,
                dropdown: true,
                height: height,
                focusNode: viewFocusNode,
                onSelect: () => onPickView(_rectOf(context)),
                onDownEdge: onNavigateDown,
                onUpEdge: onNavigateUp,
                edgeFirst: const {TraversalDirection.down, TraversalDirection.up},
              ),
            ),
          ],
          const SizedBox(width: Plezy3Metrics.contentInset / 2),
        ],
      ),
    );
  }
}
