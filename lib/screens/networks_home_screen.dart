import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/hub_vertical_navigation.dart';
import '../focus/key_event_utils.dart';
import '../focus/locked_hub_controller.dart';
import '../i18n/strings.g.dart';
import '../media/media_hub.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../networks/network_brand.dart';
import '../networks/network_sections.dart';
import '../networks/network_shows.dart';
import '../skins/interface_style.dart';
import '../skins/plezy3/plezy3_home_view.dart';
import '../skins/plezy3/plezy3_scale.dart';
import '../skins/plezy3/plezy3_theme.dart';
import '../skins/plezy3/widgets/plezy3_cards.dart';
import '../skins/plezy3/widgets/plezy3_focusable.dart';
import '../theme/mono_tokens.dart';
import '../utils/app_logger.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/media_server_http_client.dart';
import '../utils/platform_detector.dart';
import '../utils/provider_extensions.dart';
import '../widgets/focusable_tab_chip.dart';
import '../widgets/hub_section.dart';
import '../widgets/network_tile.dart';
import 'network_detail_screen.dart';
import 'networks_screen.dart';

class NetworksHomeScreen extends NetworkListScreen {
  const NetworksHomeScreen({super.key, required super.cache, super.loadNetworks, this.loadRow});
  final Future<List<MediaItem>> Function(MergedNetwork)? loadRow;

  @override
  State<NetworksHomeScreen> createState() => _NetworksHomeScreenState();
}

class _NetworksHomeScreenState extends NetworkListState<NetworksHomeScreen> {
  final _all = FocusNode(debugLabel: 'all_networks');
  final _content = FocusNode(skipTraversal: true);
  final _scroll = ScrollController();
  final _hubs = <String, GlobalKey<HubSectionState>>{};
  final _modernNodes = <String, FocusNode>{};
  final _memory = HubFocusMemory(shareColumn: false);
  // Holds each row's scroll offset while the lazy list disposes it, so coming
  // back does not slide the row from its start. Lives as long as [_memory].
  final _rowOffsets = PageStorageBucket();
  final _queue = Queue<MergedNetwork>();
  final _requested = <String>{};
  final _failed = <String>{};
  var _abort = AbortController();
  int _active = 0;
  bool _ready = false;
  bool _modern = false;
  String? _last;
  ({String from, bool up})? _pendingMove;
  List<MergedNetwork> _featured = [];

  Map<String, NetworkRow> get _rows => widget.cache.titles;

  @override
  void sourcesChanged() {
    _ready = false;
    _pendingMove = null;
    _abort.abort();
    _abort = AbortController();
    _queue.clear();
    _requested.clear();
    _failed.clear();
  }

  @override
  void sectionsLoaded() {
    // A previous pass may still have work in flight when the tab reopens.
    if (_active > 0) {
      _abort.abort();
      _abort = AbortController();
    }
    _ready = true;
    _requested.clear();
    _failed.clear();
    _queue.clear();
  }

  @override
  void refresh() {
    _ready = false;
    super.refresh();
  }

  // Called only from the lazy item builder. Defer work until layout finishes,
  // including synchronous loader failures and empty results.
  void _enqueue(MergedNetwork network) {
    if (!_ready || !_requested.add(network.name)) return;
    _queue.add(network);
    scheduleMicrotask(_drain);
  }

  void _drain() {
    while (mounted && _active < 3 && _queue.isNotEmpty) {
      _active++;
      unawaited(_fetch(_queue.removeFirst(), _abort));
    }
  }

  Future<void> _fetch(MergedNetwork network, AbortController abort) async {
    final timer = Stopwatch()..start();
    final name = network.name;
    try {
      final loader = widget.loadRow;
      final row = loader == null
          ? await loadNetworkRow(network, context.getMediaClientForServer, abort, movies: widget.cache.movies)
          : selectNetworkRow(await loader(network));
      if (!mounted || abort.isAborted) return;
      final shows = row.items.where((item) => item.kind == MediaKind.show).length;
      setState(() {
        _failed.remove(name);
        _rows[name] = row;
      });
      appLogger.i(
        'Networks row $name: $shows shows, ${row.items.length - shows} movies in ${timer.elapsedMilliseconds} ms',
      );
    } catch (error) {
      if (!mounted || abort.isAborted) return;
      setState(() => _failed.add(name));
      appLogger.w('Networks row $name: failed in ${timer.elapsedMilliseconds} ms', error: error);
    } finally {
      _active--;
      _drain();
      if (mounted && !abort.isAborted) {
        retryPendingFocus();
        if (_pendingMove != null) WidgetsBinding.instance.addPostFrameCallback((_) => _resumeMove());
      }
    }
  }

  @override
  void dispose() {
    _abort.abort();
    _scroll.dispose();
    _all.dispose();
    _content.dispose();
    for (final node in _modernNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  bool get hasContentFocus => _all.hasFocus || _content.hasFocus;

  bool _focus(String name) {
    if (_modern) {
      final node = _modernNodes[name];
      if (node?.context == null) return false;
      node!.requestFocus();
    } else {
      final hub = _hubs[name]?.currentState;
      if (hub == null || hub.itemCount == 0) return false;
      hub.requestFocusFromMemory();
    }
    return true;
  }

  @override
  bool focusContent(List<NetworkSection> sections) {
    if (sections.isEmpty) {
      _all.requestFocus();
      return true;
    }
    if (_last != null && _focus(_last!)) return true;
    for (final network in _featured) {
      final items = _rows[network.name]?.items;
      if (items == null && !_failed.contains(network.name)) {
        if (_ready && !_requested.contains(network.name)) _revealNext(false, retryPendingFocus);
        return false;
      }
      if (items != null && items.isNotEmpty) {
        if (_focus(network.name)) return true;
        if (_scroll.hasClients && _scroll.offset > 0) {
          _scroll.jumpTo(0);
          retryPendingFocus();
        }
        return false;
      }
    }
    _all.requestFocus();
    return true;
  }

  bool _vertical(String name, bool up) {
    _pendingMove = null;
    final rows = _featured.where((n) => _rows[n.name]?.items.isNotEmpty ?? !_failed.contains(n.name)).toList();
    return navigateVerticalHubRows(
      hubCount: rows.length,
      hubIndex: rows.indexWhere((n) => n.name == name),
      isUp: up,
      onTopBoundary: _all.requestFocus,
      onBottomBoundary: () {
        // The remaining rows may have all failed while we were moving.
        if (_content.hasPrimaryFocus && !_focus(name)) {
          _revealNext(true, () => _restoreOrigin(name));
        }
      },
      requestFocus: (i) {
        final target = rows[i].name;
        if (_focus(target)) return;
        _pendingMove = (from: name, up: up);
        if (!_requested.contains(target) || _rows[target] != null) _revealNext(up, _resumeMove);
      },
    );
  }

  void _restoreOrigin(String name) {
    if (_content.hasPrimaryFocus && !_focus(name)) _revealNext(true, () => _restoreOrigin(name));
  }

  // Consecutive unavailable rows can put the next card outside the lazy
  // viewport. Reveal another screenful rather than fetching unbuilt rows.
  void _revealNext(bool up, VoidCallback resume) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final target = (position.pixels + (up ? -.7 : .7) * position.viewportDimension).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return;
    if (_pendingMove != null) _content.requestFocus();
    _scroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) resume();
    });
  }

  void _resumeMove() {
    final move = _pendingMove;
    if (!mounted || move == null || ModalRoute.isCurrentOf(context) == false) return;
    if (!_content.hasFocus) {
      _pendingMove = null;
      return;
    }
    _vertical(move.from, move.up);
  }

  @override
  void onTabHidden() {
    _pendingMove = null;
    super.onTabHidden();
  }

  Future<void> _wall() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => NetworksScreen(cache: widget.cache, fromHome: true)));
    if (mounted && TickerMode.valuesOf(context).enabled) _all.requestFocus();
  }

  @override
  List<Widget> get actions => [
    Padding(
      padding: const EdgeInsets.only(right: 16),
      child: FocusableTabChip(
        label: t.networks.allNetworks,
        icon: Symbols.grid_view_rounded,
        isSelected: false,
        focusNode: _all,
        onSelect: _wall,
        onNavigateDown: () {
          _last = null;
          focusActiveTabIfReady();
        },
        onNavigateLeft: sidebar,
        onBack: sidebar,
      ),
    ),
  ];

  void _open(MergedNetwork network) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NetworkDetailScreen(network: network, movies: widget.cache.movies),
      ),
    );
  }

  void _refreshRow(MergedNetwork network) {
    if (!mounted) return;
    _requested.remove(network.name);
    _enqueue(network);
  }

  @override
  Widget buildNetworks(BuildContext context, List<NetworkSection> sections) {
    _modern = InterfaceStyle.of(context).isPlezy3 && PlatformDetector.shouldUseSideNavigation(context);
    _featured = featuredNetworks(sections);
    final empty = _featured.every((n) => _rows[n.name]?.items.isEmpty == true);
    final list = ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(vertical: 16),
      itemCount: _featured.length,
      itemBuilder: (context, index) {
        final network = _featured[index];
        _enqueue(network);
        final name = network.name;
        final items = _rows[name]?.items;
        if (items != null && items.isEmpty) return const SizedBox.shrink();
        final more = _rows[name]?.more ?? false;
        if (_modern) return _modernRow(network, items ?? const [], more);
        final row = HubSection(
          key: _hubs.putIfAbsent(name, GlobalKey<HubSectionState>.new),
          hub: MediaHub(id: 'network:$name', title: name, type: 'show', items: items ?? const [], more: more),
          heading: _NetworkHeading(network),
          icon: Symbols.cell_tower_rounded,
          focusMemory: _memory,
          moreCard: more ? _SeeAll(network) : null,
          onMore: () => _open(network),
          onRefresh: (_) => _refreshRow(network),
          onFocusedItemChanged: (_) => _last = name,
          onVerticalNavigation: (up) => _vertical(name, up),
          onNavigateToSidebar: sidebar,
          onBack: sidebar,
        );
        return PageStorage(key: PageStorageKey('network:$name'), bucket: _rowOffsets, child: row);
      },
    );
    if (empty) return Stack(children: [list, emptyNetworks()]);
    final content = Focus(
      focusNode: _content,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyAction(event, sidebar),
      child: list,
    );
    if (!_modern) return content;
    return Plezy3Scale(
      child: FocusTraversalGroup(policy: Plezy3Focusable.traversalPolicy(), child: content),
    );
  }

  Widget _modernRow(MergedNetwork network, List<MediaItem> items, bool more) {
    final name = network.name;
    return Padding(
      key: ValueKey(name),
      padding: const EdgeInsets.only(left: Plezy3Metrics.contentInset - 8, bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(left: 8, bottom: 18), child: _NetworkHeading(network)),
          plezy3HomeRow(
            height: Plezy3Metrics.posterHeight + 76,
            itemCount: items.length + (more ? 1 : 0),
            gap: 24,
            itemBuilder: (context, index) {
              if (index == items.length) {
                return Plezy3Focusable(
                  onSelect: () => _open(network),
                  semanticLabel: t.networks.seeAll,
                  builder: (_, focused) => Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: Plezy3Metrics.posterWidth,
                      height: Plezy3Metrics.posterHeight,
                      child: Plezy3FocusFrame(
                        focused: focused,
                        radius: Plezy3Metrics.posterRadius,
                        child: _SeeAll(network),
                      ),
                    ),
                  ),
                );
              }
              return Plezy3PosterCard(
                item: items[index],
                focusNode: index == 0
                    ? _modernNodes.putIfAbsent(name, () => FocusNode(debugLabel: 'poster:$name'))
                    : null,
                onFocusChange: (focused) {
                  if (focused) _last = name;
                },
                onLeftEdge: index == 0 ? sidebar : null,
                onUpEdge: _all.requestFocus,
                onSelect: () => navigateToMediaItem(context, items[index], onRefresh: (_) => _refreshRow(network)),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _NetworkHeading extends StatelessWidget {
  const _NetworkHeading(this.network);
  final MergedNetwork network;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tv = PlatformDetector.isTV();
    final brand = network.brand;
    final streaming = brand?.group == NetworkGroup.streaming;
    final height = tv ? 28.0 : 22.0;
    final style = theme.textTheme.titleLarge?.copyWith(
      fontSize: tv ? 26 : null,
      fontWeight: tv ? FontWeight.w700 : null,
    );
    final fallback = Text(network.name, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    return Semantics(
      header: true,
      excludeSemantics: true,
      label: streaming ? '${network.name} ${t.networks.originals}' : network.name,
      child: SizedBox(
        height: height + 8,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: brand == null || brand.logoPath == null
                  ? fallback
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Image(
                        image: NetworkLogo.providerFor(brand),
                        height: height,
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.contain,
                        color: theme.brightness == Brightness.light ? theme.colorScheme.onSurface : null,
                        colorBlendMode: BlendMode.srcIn,
                        errorBuilder: (_, _, _) => fallback,
                      ),
                    ),
            ),
            if (streaming) ...[const SizedBox(width: 10), Text(t.networks.originals, style: style)],
          ],
        ),
      ),
    );
  }
}

class _SeeAll extends StatelessWidget {
  const _SeeAll(this.network);
  final MergedNetwork network;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: networkGradient(context, network.brand),
      borderRadius: BorderRadius.circular(tokens(context).radiusSm),
    ),
    child: Center(
      child: Text(t.networks.seeAll, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.white)),
    ),
  );
}
