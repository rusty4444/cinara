import '../../widgets/cinara_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_hub.dart';
import '../../media/media_item.dart';
import '../../media/media_library.dart';
import '../../utils/content_utils.dart';
import 'plezy3_theme.dart';
import 'widgets/plezy3_cards.dart';
import 'widgets/plezy3_focusable.dart';
import 'widgets/plezy3_controls.dart';

/// One shortcut pill on the home screen (Watch Together, a library, Refresh).
class Plezy3HomeShortcut {
  const Plezy3HomeShortcut({required this.label, required this.icon, required this.onSelect});

  final String label;
  final IconData icon;
  final VoidCallback onSelect;

  /// Pills for [libraries], in their sidebar order.
  static List<Plezy3HomeShortcut> forLibraries(List<MediaLibrary> libraries, ValueChanged<MediaLibrary> onOpen) => [
    for (final library in libraries)
      Plezy3HomeShortcut(
        label: library.title,
        icon: ContentTypeHelper.getLibraryIcon(library.kind.id),
        onSelect: () => onOpen(library),
      ),
  ];
}

/// The Plezy 3 home: Continue Watching as large wide cards leading the page,
/// a row of shortcut pills under it, then the poster rows. Pure presentation:
/// [DiscoverScreen] feeds it its provider data and navigation callbacks.
class Plezy3HomeView extends StatefulWidget {
  const Plezy3HomeView({
    super.key,
    required this.continueWatching,
    required this.hubs,
    required this.shortcuts,
    required this.onOpenItem,
    this.onItemMenu,
    this.onLeftEdge,
    this.isLoading = false,
    this.errorMessage,
    this.emptyMessage,
    this.onRetry,
  });

  final List<MediaItem> continueWatching;
  final List<MediaHub> hubs;
  final List<Plezy3HomeShortcut> shortcuts;

  /// [fromContinueWatching] lets the caller apply the Continue Watching
  /// action setting (play or open details).
  final void Function(MediaItem item, {required bool fromContinueWatching}) onOpenItem;
  final void Function(MediaItem item)? onItemMenu;

  /// Left from the first column: into the sidebar.
  final VoidCallback? onLeftEdge;
  final bool isLoading;
  final String? errorMessage;
  final String? emptyMessage;
  final VoidCallback? onRetry;

  @override
  State<Plezy3HomeView> createState() => Plezy3HomeViewState();
}

class Plezy3HomeViewState extends State<Plezy3HomeView> {
  final _firstCardNode = FocusNode(debugLabel: 'plezy3_home_first_card');
  final _firstPillNode = FocusNode(debugLabel: 'plezy3_home_first_pill');
  final _firstPosterNode = FocusNode(debugLabel: 'plezy3_home_first_poster');
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _firstCardNode.dispose();
    _firstPillNode.dispose();
    _firstPosterNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Focus the first thing on the page: the first Continue Watching card,
  /// else the first shortcut, else the first poster. Returns whether a target
  /// was mounted.
  bool focusInitial() {
    for (final node in [_firstCardNode, _firstPillNode, _firstPosterNode]) {
      if (node.context != null && node.canRequestFocus) {
        node.requestFocus();
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final hubs = widget.hubs.where((hub) => hub.items.isNotEmpty).toList();
    final hasContent = widget.continueWatching.isNotEmpty || hubs.isNotEmpty;
    final children = <Widget>[];

    if (widget.continueWatching.isNotEmpty) {
      children.addAll([
        _header(t.discover.continueWatching),
        const SizedBox(height: 18),
        plezy3HomeRow(
          height: Plezy3Metrics.wideCardHeight + 80,
          itemCount: widget.continueWatching.length,
          gap: 26,
          itemBuilder: (context, index) {
            final item = widget.continueWatching[index];
            return Plezy3WideCard(
              item: item,
              focusNode: index == 0 ? _firstCardNode : null,
              onLeftEdge: index == 0 ? widget.onLeftEdge : null,
              onSelect: () => widget.onOpenItem(item, fromContinueWatching: true),
              onLongSelect: widget.onItemMenu == null ? null : () => widget.onItemMenu!(item),
            );
          },
        ),
        const SizedBox(height: 22),
      ]);
    }

    if (widget.shortcuts.isNotEmpty) {
      children.addAll([
        plezy3HomeRow(
          height: Plezy3Metrics.pillHeight + 16,
          itemCount: widget.shortcuts.length,
          gap: 20,
          itemBuilder: (context, index) {
            final shortcut = widget.shortcuts[index];
            return Center(
              child: Plezy3Pill(
                label: shortcut.label,
                icon: shortcut.icon,
                focusNode: index == 0 ? _firstPillNode : null,
                onLeftEdge: index == 0 ? widget.onLeftEdge : null,
                onSelect: shortcut.onSelect,
              ),
            );
          },
        ),
        const SizedBox(height: 30),
      ]);
    }

    for (var h = 0; h < hubs.length; h++) {
      final hub = hubs[h];
      children.addAll([
        _header(hub.title),
        const SizedBox(height: 18),
        plezy3HomeRow(
          height: Plezy3Metrics.posterHeight + 76,
          itemCount: hub.items.length,
          gap: 24,
          itemBuilder: (context, index) {
            final item = hub.items[index];
            return Plezy3PosterCard(
              item: item,
              focusNode: h == 0 && index == 0 ? _firstPosterNode : null,
              onLeftEdge: index == 0 ? widget.onLeftEdge : null,
              onSelect: () => widget.onOpenItem(item, fromContinueWatching: false),
              onLongSelect: widget.onItemMenu == null ? null : () => widget.onItemMenu!(item),
            );
          },
        ),
        const SizedBox(height: 28),
      ]);
    }

    return ColoredBox(
      color: Plezy3Colors.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasContent)
            FocusTraversalGroup(
              policy: Plezy3Focusable.traversalPolicy(),
              child: ListView(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(Plezy3Metrics.contentInset - 8, 44, 0, 48),
                scrollCacheExtent: const ScrollCacheExtent.pixels(1200),
                children: children,
              ),
            )
          else if (widget.isLoading)
            const Center(child: CinaraLoadingLogo(size: 140))
          else
            Center(child: _emptyOrError()),
        ],
      ),
    );
  }

  Widget _emptyOrError() {
    final message = widget.errorMessage ?? widget.emptyMessage ?? t.discover.noContentAvailable;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, style: const TextStyle(color: Plezy3Colors.textSecondary, fontSize: 22)),
        if (widget.onRetry != null) ...[
          const SizedBox(height: 24),
          Plezy3Pill(
            label: t.common.retry,
            icon: Symbols.refresh_rounded,
            focusNode: _firstPillNode,
            onLeftEdge: widget.onLeftEdge,
            onSelect: widget.onRetry,
          ),
        ],
      ],
    );
  }

  Widget _header(String title) => Padding(padding: const EdgeInsets.only(left: 8), child: Plezy3SectionHeader(title));
}

Widget plezy3HomeRow({
  required double height,
  required int itemCount,
  required double gap,
  required IndexedWidgetBuilder itemBuilder,
}) {
  return SizedBox(
    height: height,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      scrollCacheExtent: const ScrollCacheExtent.pixels(900),
      // Room for the focus ring, which the row's clip would otherwise cut.
      padding: const EdgeInsets.only(left: 8, right: Plezy3Metrics.contentInset, top: 8),
      itemCount: itemCount,
      separatorBuilder: (_, _) => SizedBox(width: gap),
      itemBuilder: itemBuilder,
    ),
  );
}
