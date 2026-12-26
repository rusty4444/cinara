import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../media/ids.dart';
import '../media/library_network.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../mixins/refreshable.dart';
import '../mixins/tab_visibility_aware.dart';
import '../navigation/main_screen_scope.dart';
import '../networks/network_brand.dart';
import '../networks/network_sections.dart';
import '../networks/network_shows.dart';
import '../providers/libraries_provider.dart';
import '../providers/multi_server_provider.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';
import '../widgets/cinara_logo.dart';
import '../widgets/network_tile.dart';
import 'libraries/state_messages.dart';
import 'network_detail_screen.dart';

typedef _Source = ({MediaServerClient client, String library, Object session});

/// Owned by MainScreen, not shared between profiles or server sessions.
class NetworkSessionCache extends ChangeNotifier {
  NetworkSessionCache({this.lookup = networkBrandFor});
  final NetworkBrand? Function(String) lookup;
  final titles = <String, NetworkRow>{};
  final _movies = <_Source, NetworkMovieLibrary>{};
  List<NetworkMovieLibrary> get movies => _movies.values.toList();
  List<_Source>? _sessions;
  final _rows = <_Source, List<LibraryNetwork>>{};
  List<NetworkSection>? _sections;

  void _retain(List<_Source> sources, List<_Source> films) {
    if (!listEquals(sources, _sessions) || !setEquals(films.toSet(), _movies.keys.toSet())) {
      titles.clear();
      _sessions = sources;
      _movies.removeWhere((source, _) => !films.contains(source));
      for (final source in films) {
        _movies.putIfAbsent(source, () => NetworkMovieLibrary(source.client, source.library));
      }
    }
    // Keep unaffected libraries on screen while another server reconnects.
    // A changed session must never inherit another profile's rows.
    final oldSize = _rows.length;
    _rows.removeWhere((source, _) => !sources.contains(source));
    if (_rows.length != oldSize) {
      _sections = _rows.isEmpty ? null : groupNetworks(_rows.values.expand((rows) => rows), lookup: lookup);
      notifyListeners();
    }
  }

  void _publish(List<NetworkSection> sections) {
    _sections = sections;
    notifyListeners();
  }
}

abstract class NetworkListScreen extends StatefulWidget {
  const NetworkListScreen({super.key, required this.cache, this.loadNetworks, this.fromHome = false});
  final bool fromHome;
  final NetworkSessionCache cache;
  final Future<List<LibraryNetwork>> Function()? loadNetworks;
}

abstract class NetworkListState<T extends NetworkListScreen> extends State<T>
    with FocusableTab, Refreshable, FullRefreshable, TabVisibilityAware {
  final _retry = FocusNode(debugLabel: 'networks_retry');
  List<_Source>? _sources;
  List<_Source>? _films;
  List<NetworkSection>? _sections;
  bool _failed = false;
  bool _loading = false;
  bool _wantsFocus = false;
  bool get hasContentFocus;
  bool focusContent(List<NetworkSection> sections);
  Widget buildNetworks(BuildContext context, List<NetworkSection> sections);
  List<Widget>? get actions => null;
  void sourcesChanged() {}
  void sectionsLoaded() {}
  void retryPendingFocus() {
    if (_wantsFocus) _restoreFocus();
  }

  void _readHome() {
    // A session change can arrive while the underlying tab is building.
    scheduleMicrotask(() {
      if (!mounted) return;
      setState(() => _sections = widget.cache._sections);
      retryPendingFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.fromHome) {
      if (_sources != null) return;
      _sources = [];
      widget.cache.addListener(_readHome);
      _wantsFocus = true;
      _sections = widget.cache._sections;
      _restoreFocus();
      return;
    }
    final sources = <_Source>[];
    final films = <_Source>[];
    if (widget.loadNetworks == null) {
      final servers = context.watch<MultiServerProvider>();
      final libraries = context.watch<LibrariesProvider>().libraries;
      final online = servers.onlineServerIds;
      for (final library in libraries) {
        if ((library.kind != MediaKind.show && library.kind != MediaKind.movie) || !online.contains(library.serverId)) {
          continue;
        }
        final client = servers.getClientForServer(ServerId(library.serverId!));
        if (client == null) continue;
        final target = library.kind == MediaKind.movie ? films : sources;
        target.add((client: client, library: library.id, session: client.authenticationSessionId));
      }
    }
    if (listEquals(_sources, sources) && listEquals(_films, films)) return;
    _films = films;
    _sources = sources;
    sourcesChanged();
    final cache = widget.cache;
    cache._retain(sources, films);
    _sections = cache._sections;
    _wantsFocus = MainScreenFocusScope.of(context, listen: false) == null || hasContentFocus;
    if (_sections != null && _wantsFocus) _restoreFocus();
    unawaited(_load(sources));
  }

  Future<void> _load(List<_Source> sources) async {
    _loading = true;
    _failed = false;
    final timer = Stopwatch()..start();
    var count = 0;
    try {
      final cache = widget.cache;
      final load = widget.loadNetworks;
      final rows = load == null ? null : await load();
      final results = await Future.wait(
        sources.map((source) async {
          try {
            return await source.client.fetchLibraryNetworks(source.library);
          } catch (error, stack) {
            appLogger.w('Networks: library unavailable', error: error, stackTrace: stack);
            return cache._rows[source];
          }
        }),
      );
      if (!mounted || sources != _sources) return;
      for (final (index, result) in results.indexed) {
        if (result != null) cache._rows[sources[index]] = result;
      }
      if (sources.isNotEmpty && cache._rows.isEmpty) {
        setState(() => _failed = true);
        return;
      }
      final sections = groupNetworks(rows ?? results.nonNulls.expand((batch) => batch), lookup: cache.lookup);
      count = sections.fold(0, (n, s) => n + s.networks.length);
      cache._publish(sections);
      setState(() {
        _sections = sections;
        sectionsLoaded();
      });
    } catch (error, stack) {
      if (!mounted || sources != _sources) return;
      appLogger.w('Networks: could not load libraries', error: error, stackTrace: stack);
      setState(() {
        _failed = _sections == null;
        if (!_failed) sectionsLoaded();
      });
    } finally {
      appLogger.i('Networks: $count networks from ${sources.length} libraries in ${timer.elapsedMilliseconds} ms');
      if (mounted && sources == _sources) {
        _loading = false;
        if (_wantsFocus) _restoreFocus();
      }
    }
  }

  @override
  void refresh() {
    if (!_loading && !widget.fromHome) {
      setState(() => _failed = false);
      unawaited(_load(_sources!));
    }
  }

  @override
  void fullRefresh() => refresh();
  @override
  void onTabShown() => refresh();
  @override
  void onTabHidden() => _wantsFocus = false;
  @override
  void focusActiveTabIfReady() {
    _wantsFocus = true;
    _restoreFocus();
  }

  void _restoreFocus() {
    // MainScreen can hand focus to this tab from a post-frame callback.
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_wantsFocus || ModalRoute.isCurrentOf(context) == false) return;
      if (_failed) {
        _retry.requestFocus();
      } else if (_sections == null || !focusContent(_sections!)) {
        return;
      }
      _wantsFocus = false;
    });
  }

  void sidebar() {
    _wantsFocus = false;
    MainScreenFocusScope.focusSidebarOf(context);
  }

  @override
  void dispose() {
    if (widget.fromHome) widget.cache.removeListener(_readHome);
    _retry.dispose();
    super.dispose();
  }

  Widget _body(BuildContext context) {
    final sections = _sections;
    if (_failed) {
      return ErrorStateWidget(
        message: t.networks.error,
        icon: Symbols.error_outline_rounded,
        actionFocusNode: _retry,
        onActionNavigateLeft: sidebar,
        onActionBack: sidebar,
        onRetry: () {
          _wantsFocus = true;
          refresh();
        },
      );
    }
    if (sections == null) return const Center(child: CinaraLoadingLogo(size: 140));
    if (sections.isEmpty) return emptyNetworks();
    return buildNetworks(context, sections);
  }

  Widget emptyNetworks() =>
      EmptyStateWidget(icon: Symbols.cell_tower_rounded, message: t.networks.empty, subtitle: t.networks.hint);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(t.networks.title),
      actions: _sections == null ? null : actions,
      automaticallyImplyLeading: widget.fromHome && !PlatformDetector.isTV(),
      centerTitle: false,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    body: SafeArea(top: false, child: _body(context)),
  );
}

class NetworksScreen extends NetworkListScreen {
  const NetworksScreen({super.key, required super.cache, super.loadNetworks, super.fromHome});
  @override
  State<NetworksScreen> createState() => _NetworksScreenState();
}

class _NetworksScreenState extends NetworkListState<NetworksScreen> {
  final _nodes = <String, FocusNode>{};
  final _scroll = ScrollController();
  String? _last;

  FocusNode _node(MergedNetwork network) =>
      _nodes.putIfAbsent(network.name, () => FocusNode(debugLabel: 'network:${network.name}'));

  @override
  bool get hasContentFocus => _nodes.values.any((n) => n.hasFocus);

  @override
  bool focusContent(List<NetworkSection> sections) {
    if (sections.isEmpty) return false;
    final previous = _nodes[_last];
    if (previous?.context != null) {
      previous!.requestFocus();
    } else {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _node(sections.first.networks.first).requestFocus();
    }
    return true;
  }

  Future<void> _open(MergedNetwork network) async {
    _last = network.name;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NetworkDetailScreen(network: network, movies: widget.cache.movies),
      ),
    );
    if (mounted && TickerMode.valuesOf(context).enabled) focusActiveTabIfReady();
  }

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  String _heading(NetworkGroup? group) => switch (group) {
    NetworkGroup.streaming => t.networks.streaming,
    NetworkGroup.australia => t.networks.australia,
    NetworkGroup.unitedStates => t.networks.unitedStates,
    NetworkGroup.unitedKingdom => t.networks.unitedKingdom,
    NetworkGroup.kids => t.networks.kids,
    NetworkGroup.japan => t.networks.japan,
    NetworkGroup.international => t.networks.international,
    null => t.networks.more,
  };

  Widget _tile(List<NetworkSection> sections, int section, int index, int columns) {
    final list = sections[section].networks;
    final network = list[index];
    final column = index % columns;
    final start = index - column;
    void move(List<MergedNetwork> row, int target) => _node(row[math.min(target, row.length - 1)]).requestFocus();
    return NetworkTile(
      key: ValueKey(network.name),
      network: network,
      focusNode: _node(network),
      onOpen: () => _open(network),
      onBack: widget.fromHome ? () => Navigator.of(context).pop() : sidebar,
      onFocusChange: (focused) {
        if (focused) _last = network.name;
      },
      onNavigateLeft: column == 0 ? sidebar : () => move(list, index - 1),
      onNavigateRight: () {
        if (column + 1 < columns && index + 1 < list.length) move(list, index + 1);
      },
      onNavigateDown: () {
        if (start + columns < list.length) {
          move(list, index + columns);
        } else if (section + 1 < sections.length) {
          move(sections[section + 1].networks, column);
        }
      },
      onNavigateUp: () {
        if (start > 0) {
          move(list, index - columns);
        } else if (section > 0) {
          final previous = sections[section - 1].networks;
          move(previous, ((previous.length - 1) ~/ columns) * columns + column);
        }
      },
    );
  }

  @override
  Widget buildNetworks(BuildContext context, List<NetworkSection> sections) {
    final tv = PlatformDetector.isTV();
    final heading = Theme.of(
      context,
    ).textTheme.titleLarge?.copyWith(fontSize: tv ? 26 : null, fontWeight: tv ? FontWeight.w700 : null);
    return LayoutBuilder(
      builder: (context, bounds) {
        const gap = 16.0;
        // Widest a tile grows before the grid adds a column: five across beside
        // the sidebar on a 1920-wide TV, so logos read from the couch.
        const maxTileWidth = 340.0;
        final columns = math.max(2, ((bounds.maxWidth - 32 + gap) / (maxTileWidth + gap)).ceil());
        return CustomScrollView(
          controller: _scroll,
          slivers: [
            for (final (i, section) in sections.indexed) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 32, 16, 12),
                  child: Text(_heading(section.group), style: heading),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: gap,
                    crossAxisSpacing: gap,
                    childAspectRatio: 16 / 9,
                  ),
                  itemCount: section.networks.length,
                  itemBuilder: (_, index) => _tile(sections, i, index, columns),
                ),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        );
      },
    );
  }
}
