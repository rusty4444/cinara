import 'dart:async';

import 'package:flutter/material.dart';

import '../focus/focusable_wrapper.dart';
import '../utils/app_logger.dart';
import 'bottom_sheet_page_scaffold.dart';
import 'overlay_sheet.dart';

/// Width of the TV side panel: a reading column on the right, wide enough for
/// comfortable line lengths at 10 feet without covering the whole hero.
BoxConstraints tvSidePanelConstraints(Size size) {
  final width = (size.width * 0.4).clamp(360.0, 760.0).toDouble();
  return BoxConstraints.tightFor(width: width > size.width ? size.width : width, height: size.height);
}

/// Shows [builder] in a full-height panel on the right of the screen.
///
/// Uses the nearest [OverlaySheetHost] when there is one, so Back closes the
/// panel through the host's key path and focus returns to whatever opened it.
/// Without a host it falls back to the adaptive modal sheet, which Back pops
/// like any other route.
Future<T?> showTvSidePanel<T>(BuildContext context, {required WidgetBuilder builder}) {
  final size = MediaQuery.sizeOf(context);
  final previousFocus = FocusManager.instance.primaryFocus;
  final future = OverlaySheetController.showAdaptive<T>(
    context,
    builder: builder,
    alignment: Alignment.centerRight,
    constraints: tvSidePanelConstraints(size),
    isScrollControlled: true,
  );
  // The host restores focus itself; the modal fallback restores the route's
  // focus. This only covers a node that lost focus to the panel without its
  // route or host bringing it back (for example a non-traversable text block).
  unawaited(
    future.whenComplete(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final node = previousFocus;
        if (node == null || node.context == null || !node.canRequestFocus) return;
        final current = FocusManager.instance.primaryFocus;
        if (current == null || current == node || current is FocusScopeNode) node.requestFocus();
      });
    }),
  );
  return future;
}

/// Opens [text] in full in the TV side panel. Up/Down scroll it, Back closes.
Future<void> showFullTextSidePanel(BuildContext context, {required String title, required String text}) {
  appLogger.i('Overview side panel: opening ${text.length} characters');
  return showTvSidePanel<void>(
    context,
    builder: (_) => FullTextPanel(title: title, text: text),
  );
}

/// Scrollable full text with a header. The body is a single focus stop whose
/// Up/Down keys page the text instead of moving focus.
class FullTextPanel extends StatefulWidget {
  final String title;
  final String text;

  const FullTextPanel({super.key, required this.title, required this.text});

  @override
  State<FullTextPanel> createState() => _FullTextPanelState();
}

class _FullTextPanelState extends State<FullTextPanel> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollBy(double direction) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final target = (position.pixels + direction * position.viewportDimension * 0.4).clamp(
      0.0,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return;
    _scrollController.animateTo(target, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BottomSheetPageScaffold(
      title: widget.title,
      showHeaderBorder: false,
      child: FocusableWrapper(
        autofocus: true,
        onNavigateUp: () => _scrollBy(-1),
        onNavigateDown: () => _scrollBy(1),
        delegateFocusBorder: true,
        disableScale: true,
        autoScroll: false,
        child: SingleChildScrollView(
          key: const ValueKey('full_text_panel_scroll'),
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          child: Text(widget.text, style: theme.textTheme.bodyLarge?.copyWith(height: 1.5)),
        ),
      ),
    );
  }
}
