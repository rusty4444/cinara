import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/cinara_logo.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../focus/focusable_action_bar.dart';
import '../focus/hub_vertical_navigation.dart';
import '../focus/locked_hub_controller.dart';
import '../focus/smooth_focus.dart';
import '../i18n/strings.g.dart';
import '../media/catalog_item_ref.dart';
import '../media/episode_collection.dart';
import '../media/media_item_merge.dart';
import '../media/ids.dart';
import '../media/media_hub.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../mixins/refreshable.dart';
import '../mixins/tab_navigation_mixin.dart';
import '../models/catalog/catalog_item.dart';
import '../mpv/video.dart';
import '../services/playback_coordinator.dart';
import '../services/settings_service.dart';
import '../widgets/anchored_option_menus.dart';
import '../widgets/focusable_media_card.dart';
import '../widgets/focusable_tab_chip.dart';
import '../widgets/media_grid_delegate.dart';
import '../mixins/tab_visibility_aware.dart';
import '../navigation/main_screen_scope.dart';
import '../providers/explore_provider.dart';
import '../services/catalog/catalog_library_matcher.dart';
import '../services/catalog/catalog_source.dart';
import '../services/catalog/plex_catalog_source.dart';
import 'trailer_player_screen.dart';
import 'watchlist_trailer_preview.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/video_player_navigation.dart';
import '../utils/app_logger.dart';
import '../utils/debouncer.dart';
import '../utils/platform_detector.dart';
import '../utils/provider_extensions.dart';
import '../widgets/hub_section.dart';
import '../widgets/tv_browse_rail.dart';
import '../widgets/tv_spotlight_scaffold.dart';
import '../widgets/watchlist_badge.dart';
import 'libraries/state_messages.dart';

/// One shelf of the watchlist screen.
enum WatchlistShelf { recentMovies, recentShows, recentlyReleased, comingSoon }

/// Splits a watchlist (in the source's order, newest addition first) into
/// the shelves Plex's own watchlist offers. Pure so it can be unit tested.
Map<WatchlistShelf, List<MediaItem>> groupWatchlist(
  List<MediaItem> items, {
  required DateTime now,
  Duration releasedWindow = const Duration(days: 180),
}) {
  final movies = <MediaItem>[];
  final shows = <MediaItem>[];
  final released = <(DateTime, MediaItem)>[];
  final upcoming = <(DateTime, MediaItem)>[];
  for (final item in items) {
    if (item.kind == MediaKind.movie) movies.add(item);
    if (item.kind == MediaKind.show) shows.add(item);
    final catalog = item.catalogItem;
    final release = catalog?.releaseDate;
    final nextAir = catalog?.nextEpisode?.airsAt;
    if (release != null && release.isAfter(now)) {
      upcoming.add((release, item));
    } else if (nextAir != null && nextAir.isAfter(now)) {
      upcoming.add((nextAir, item));
    } else if (release != null && now.difference(release) <= releasedWindow) {
      released.add((release, item));
    }
  }
  released.sort((a, b) => b.$1.compareTo(a.$1));
  upcoming.sort((a, b) => a.$1.compareTo(b.$1));
  return {
    WatchlistShelf.recentMovies: movies,
    WatchlistShelf.recentShows: shows,
    WatchlistShelf.recentlyReleased: [for (final e in released) e.$2],
    WatchlistShelf.comingSoon: [for (final e in upcoming) e.$2],
  };
}

/// Sort orders for the TV Shows and Movies grids.
enum WatchlistSort { dateAdded, title, releaseDate, rating }

/// Natural direction per sort: newest/highest first, titles A–Z.
bool watchlistSortDefaultDescending(WatchlistSort sort) => sort != WatchlistSort.title;

/// Sorts [items] (given in watchlist order, newest addition first). Items
/// missing the sort key go last in either direction; ties keep watchlist order.
List<MediaItem> sortWatchlist(List<MediaItem> items, WatchlistSort sort, {required bool descending}) {
  final indexed = [for (final (i, item) in items.indexed) (i, item)];
  int? releaseKey(MediaItem item) {
    final date = item.catalogItem?.releaseDate;
    if (date != null) return date.millisecondsSinceEpoch;
    final year = item.catalogItem?.year ?? item.year;
    return year == null ? null : DateTime(year).millisecondsSinceEpoch;
  }

  Comparable<Object>? keyOf(int index, MediaItem item) =>
      switch (sort) {
            WatchlistSort.dateAdded => index,
            WatchlistSort.title => (item.title ?? '').toLowerCase(),
            WatchlistSort.releaseDate => releaseKey(item),
            WatchlistSort.rating => item.catalogItem?.rating ?? item.rating,
          }
          as Comparable<Object>?;

  // dateAdded's key is the watchlist index, which runs newest-first.
  final invert = sort == WatchlistSort.dateAdded ? !descending : descending;
  indexed.sort((a, b) {
    final ka = keyOf(a.$1, a.$2);
    final kb = keyOf(b.$1, b.$2);
    if (ka == null || kb == null) {
      if (ka == null && kb == null) return a.$1.compareTo(b.$1);
      return ka == null ? 1 : -1;
    }
    final c = invert ? kb.compareTo(ka) : ka.compareTo(kb);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// Tabs across the top of the watchlist, using the libraries' chip strip.
enum WatchlistTab { watchlist, shows, movies }

/// The active catalog source's watchlist. A sidebar tab with the same chip
/// bar as a library: Watchlist (shelves: recently added, recently released,
/// coming soon), TV Shows and Movies (full grids, newest addition first).
class WatchlistScreen extends StatefulWidget {
  const WatchlistScreen({super.key});

  @override
  State<WatchlistScreen> createState() => WatchlistScreenState();
}

class WatchlistScreenState extends State<WatchlistScreen>
    with
        TickerProviderStateMixin,
        TabNavigationMixin,
        ManualRefreshable,
        FullRefreshable,
        TabVisibilityAware,
        FocusableTab {
  late ExploreProvider _explore;
  List<MediaHub> _hubs = const [];
  Map<WatchlistShelf, List<MediaItem>> _grouped = const {};
  bool _loading = true;
  String? _error;
  DateTime? _loadedAt;
  final _hubFocusMemory = HubFocusMemory();
  final TvSpotlightController _spotlight = TvSpotlightController();
  final _tvBrowseRailKey = GlobalKey<TvBrowseRailState>();
  final Map<String, GlobalKey<HubSectionState>> _hubKeys = {};
  final _chipNodes = [for (final tab in WatchlistTab.values) FocusNode(debugLabel: 'WatchlistTab:${tab.name}')];
  final _firstGridNode = FocusNode(debugLabel: 'WatchlistGridFirst');
  final _actionBarKey = GlobalKey<FocusableActionBarState>();
  final _sortButtonKey = GlobalKey();
  WatchlistSort _sort = WatchlistSort.dateAdded;
  bool _descending = true;

  /// Watchlist rows carry thin metadata (no summary, sometimes only a
  /// poster), so the spotlight item is enriched from the detail endpoint:
  /// summary, logo and full-size background art.
  final Map<String, MediaItem> _enriched = {};
  final Set<String> _hydrating = {};

  /// Smooth Focus Movement: fetch details once focus pauses briefly (still
  /// well before the spotlight swaps) instead of for every card flown past,
  /// whose responses were parsed and rebuilt mid-glide.
  final Debouncer _hydrateDebouncer = Debouncer(const Duration(milliseconds: 100));

  /// Trailer preview in the TV spotlight for the Movie Trailers row (#2680).
  late final WatchlistTrailerPreviewController _preview = WatchlistTrailerPreviewController(
    canStart: _canPreviewTrailer,
    isMuted: () => SettingsService.instanceOrNull?.read(SettingsService.watchlistTrailerPreviewMuted) ?? true,
  );
  final List<VoidCallback> _previewUnbinders = [];
  AppLifecycleListener? _previewLifecycle;
  bool _tabVisible = true;

  @override
  List<FocusNode> get tabChipFocusNodes => _chipNodes;

  WatchlistTab get _tab => WatchlistTab.values[tabController.index];

  @override
  void initState() {
    super.initState();
    initTabNavigation();
    _explore = context.read<ExploreProvider>();
    _bindTrailerPreview();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final unbind in _previewUnbinders) {
      unbind();
    }
    _previewLifecycle?.dispose();
    _preview.dispose();
    disposeTabNavigation();
    for (final node in _chipNodes) {
      node.dispose();
    }
    _firstGridNode.dispose();
    _hydrateDebouncer.dispose();
    _spotlight.dispose();
    super.dispose();
  }

  @override
  void manualRefresh() => unawaited(_load());

  @override
  void fullRefresh() => unawaited(_load());

  @override
  void onTabShown() {
    _tabVisible = true;
    final loadedAt = _loadedAt;
    if (!_loading && (loadedAt == null || DateTime.now().difference(loadedAt) > const Duration(minutes: 5))) {
      unawaited(_load());
    }
  }

  @override
  void onTabHidden() {
    _tabVisible = false;
    unawaited(_preview.stop(reason: 'tab hidden'));
  }

  void _bindTrailerPreview() {
    void bind(Listenable listenable, VoidCallback listener) {
      listenable.addListener(listener);
      _previewUnbinders.add(() => listenable.removeListener(listener));
    }

    // Anything that makes a preview unwelcome stops the running one; the
    // next focus dwell re-checks _canPreviewTrailer before starting again.
    void stopUnlessAllowed(String reason) {
      if (!_canPreviewTrailer()) unawaited(_preview.stop(reason: reason));
    }

    bind(tabController, () => stopUnlessAllowed('sub-tab changed'));
    bind(PlaybackCoordinator.instance.videoSessionActive, () => stopUnlessAllowed('video player open'));
    bind(TrailerPlayerScreen.activePlayers, () => stopUnlessAllowed('trailer player open'));
    final settings = SettingsService.instanceOrNull;
    if (settings != null) {
      bind(settings.listenable(SettingsService.watchlistTrailerPreview), () => stopUnlessAllowed('setting off'));
      bind(settings.listenable(SettingsService.watchlistTrailerPreviewMuted), () => unawaited(_preview.applyMuted()));
    }
    _previewLifecycle = AppLifecycleListener(onStateChange: (_) => stopUnlessAllowed('app in background'));
  }

  bool _canPreviewTrailer() {
    if (!mounted || !PlatformDetector.isTV()) return false;
    if (!(SettingsService.instanceOrNull?.read(SettingsService.watchlistTrailerPreview) ?? false)) return false;
    if (_tab != WatchlistTab.watchlist || !_tabVisible) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return false;
    // Tizen runs one native video player at a time.
    return !PlaybackCoordinator.instance.hasVideoSession && TrailerPlayerScreen.activePlayers.value == 0;
  }

  @override
  void focusActiveTabIfReady() => _focusContent();

  void _focusContent() {
    if (_tab == WatchlistTab.watchlist) {
      if (PlatformDetector.isTV()) {
        _tvBrowseRailKey.currentState?.requestFocus();
      } else {
        _hubKeys[_hubs.firstOrNull?.id]?.currentState?.requestFocusFromMemory();
      }
    } else if (_gridItems.isNotEmpty) {
      _firstGridNode.requestFocus();
    } else {
      focusTabBar();
    }
  }

  void _navigateToSidebar() => MainScreenFocusScope.focusSidebarOf(context);

  String _title(WatchlistShelf shelf) => switch (shelf) {
    WatchlistShelf.recentMovies => t.watchlist.recentMovies,
    WatchlistShelf.recentShows => t.watchlist.recentShows,
    WatchlistShelf.recentlyReleased => t.watchlist.recentlyReleased,
    WatchlistShelf.comingSoon => t.watchlist.comingSoon,
  };

  String _tabLabel(WatchlistTab tab) => switch (tab) {
    WatchlistTab.watchlist => t.explore.rows.watchlist,
    WatchlistTab.shows => t.libraries.groupings.shows,
    WatchlistTab.movies => t.libraries.groupings.movies,
  };

  static IconData _icon(String hubId) => switch (hubId) {
    'watchlist:recentMovies' => Symbols.movie_rounded,
    'watchlist:recentShows' => Symbols.tv_rounded,
    'watchlist:recentlyReleased' => Symbols.new_releases_rounded,
    'watchlist:comingSoon' => Symbols.event_upcoming_rounded,
    _trailersHubId => Symbols.theaters_rounded,
    _ => Symbols.bookmark_rounded,
  };

  List<MediaItem> get _gridItems {
    final items = switch (_tab) {
      WatchlistTab.watchlist => const <MediaItem>[],
      WatchlistTab.shows => _grouped[WatchlistShelf.recentShows] ?? const <MediaItem>[],
      WatchlistTab.movies => _grouped[WatchlistShelf.recentMovies] ?? const <MediaItem>[],
    };
    return sortWatchlist(items, _sort, descending: _descending);
  }

  String _sortLabel(WatchlistSort sort) => switch (sort) {
    WatchlistSort.dateAdded => t.libraries.sortLabels.dateAdded,
    WatchlistSort.title => t.libraries.sortLabels.title,
    WatchlistSort.releaseDate => t.libraries.sortLabels.releaseDate,
    WatchlistSort.rating => t.libraries.sortLabels.rating,
  };

  /// Picking the active sort again flips its direction.
  Future<void> _showSortMenu() async {
    final box = _sortButtonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final picked = await showAnchoredSelectionMenu<WatchlistSort>(
      context,
      anchorRect: rect,
      options: WatchlistSort.values,
      labelOf: (sort) => sort == _sort ? '${_sortLabel(sort)}  ${_descending ? '↓' : '↑'}' : _sortLabel(sort),
      selected: _sort,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (picked == _sort) {
        _descending = !_descending;
      } else {
        _sort = picked;
        _descending = watchlistSortDefaultDescending(picked);
      }
    });
    _actionBarKey.currentState?.requestFocusOnFirst();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _explore.loadAllForRow(CatalogRowId.watchlist);
      final grouped = groupWatchlist(items, now: DateTime.now());
      if (!mounted) return;
      setState(() {
        _grouped = grouped;
        _hubs = [
          for (final shelf in WatchlistShelf.values)
            if (grouped[shelf]!.isNotEmpty)
              MediaHub(
                id: 'watchlist:${shelf.name}',
                identifier: 'watchlist.${shelf.name}',
                title: _title(shelf),
                type: 'mixed',
                items: grouped[shelf]!,
                size: grouped[shelf]!.length,
              ),
        ];
        _loading = false;
        _loadedAt = DateTime.now();
      });
      final first = _spotlight.resolve(_hubs);
      if (first != null) unawaited(_hydrate(first));
      unawaited(_loadTrailers(grouped[WatchlistShelf.recentMovies] ?? const []));
    } catch (e, st) {
      appLogger.w('Watchlist: load failed', error: e, stackTrace: st);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  bool _launching = false;

  static const _trailersHubId = 'watchlist:trailers';
  static const _trailerLookupLimit = 40;

  /// Watchlist movie id -> trailer stream (Plex Discover extras).
  final Map<String, ({String url, String? thumb})> _trailers = {};
  int _trailerGeneration = 0;

  /// Looks up trailers for the watchlist's movies (newest first, capped) a
  /// few at a time, then adds a Movie Trailers row for those that have one.
  Future<void> _loadTrailers(List<MediaItem> movies) async {
    final source = _explore.activeSource;
    if (source is! PlexCatalogSource) return;
    final generation = ++_trailerGeneration;
    final candidates = movies.take(_trailerLookupLimit).toList();
    final found = <String, ({String url, String? thumb})>{};
    var next = 0;
    Future<void> worker() async {
      while (next < candidates.length) {
        final item = candidates[next++];
        final catalog = item.catalogItem;
        if (catalog == null) continue;
        final known = _trailers[item.id];
        if (known != null) {
          found[item.id] = known;
          continue;
        }
        try {
          final trailer = await source.fetchTrailer(catalog);
          if (trailer != null) found[item.id] = trailer;
        } catch (e) {
          appLogger.d('Watchlist: trailer lookup for ${catalog.title} failed: $e');
        }
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    if (!mounted || generation != _trailerGeneration) return;
    appLogger.i('Watchlist: ${found.length}/${candidates.length} movies have trailers');
    _trailers.addAll(found);
    // Clip kind renders wide, like On Deck; the still is the trailer's own
    // frame, else the movie's background art. Same id keeps the spotlight.
    final withTrailers = [
      for (final item in candidates)
        if (found[item.id] case final trailer?)
          item.copyWith(kind: MediaKind.clip, thumbPath: trailer.thumb ?? item.artPath ?? item.thumbPath),
    ];
    setState(() {
      _hubs = [
        for (final hub in _hubs)
          if (hub.id != _trailersHubId) hub,
        if (withTrailers.isNotEmpty)
          MediaHub(
            id: _trailersHubId,
            identifier: 'watchlist.trailers',
            title: t.watchlist.trailers,
            type: 'mixed',
            items: withTrailers,
            size: withTrailers.length,
          ),
      ];
    });
  }

  Future<bool> _playTrailer(MediaItem item) async {
    final url = _trailers[item.id]?.url;
    if (url == null) return false;
    // Release the preview's native player before the full one is built.
    await _preview.stop(reason: 'opening trailer player');
    if (!mounted) return true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TrailerPlayerScreen(url: url, title: '${item.title ?? ''} – ${t.watchlist.trailers}'),
      ),
    );
    return true;
  }

  /// Selecting a watchlist title plays the copy on your server: a movie
  /// resumes, a show plays its On Deck episode (else the first unwatched).
  /// Titles not on any server fall back to the catalog detail page.
  Future<bool> _playFromLibrary(MediaItem item) async {
    final catalog = item.catalogItem;
    if (catalog == null) return false;
    if (_launching) return true;
    _launching = true;
    try {
      await _preview.stop(reason: 'opening video player');
      if (!mounted) return true;
      final List<MediaItem> copies;
      try {
        copies = mergeLibraryCopies(const [], (await context.read<CatalogLibraryMatcher>().match(catalog)).items);
      } catch (e) {
        appLogger.w('Watchlist: library match for ${catalog.title} failed: $e');
        return false;
      }
      if (!mounted) return true;
      if (copies.isEmpty) {
        appLogger.i('Watchlist: ${catalog.title} is not on a server; opening details');
        return false;
      }
      final copy = copies.first;
      final MediaItem? target = copy.kind == MediaKind.show ? await _episodeToPlay(copy) : copy;
      if (!mounted) return true;
      if (target == null) {
        await navigateToMediaItemDetails(context, copy);
        return true;
      }
      appLogger.i('Watchlist: playing ${target.title} from server ${target.serverId}');
      await navigateToVideoPlayer(context, metadata: target, isLaunchCurrent: () => mounted);
      return true;
    } finally {
      _launching = false;
    }
  }

  Future<MediaItem?> _episodeToPlay(MediaItem show) async {
    final serverId = serverIdOrNull(show.serverId);
    final client = context.tryGetMediaClientForServer(serverId);
    if (client == null || serverId == null) return null;
    MediaItem onServer(MediaItem e) => e.serverId == null ? e.copyWith(serverId: serverId) : e;
    try {
      final onDeck = (await client.fetchItemWithOnDeck(show.id)).onDeckEpisode;
      if (onDeck != null) return onServer(onDeck);
      final episodes = (await client.fetchPlayableDescendants(
        show.id,
      )).where((e) => e.kind == MediaKind.episode).toList()..sort(compareEpisodesSpecialsLast);
      final episode = firstUnwatchedEpisode(episodes) ?? episodes.firstOrNull;
      return episode == null ? null : onServer(episode);
    } catch (e) {
      appLogger.w('Watchlist: next episode for ${show.title} failed: $e');
      return null;
    }
  }

  void _onFocusedItemChanged(MediaItem item) {
    _spotlight.select(item);
    if (SmoothFocus.enabled) {
      _hydrateDebouncer.run(() => unawaited(_hydrate(item)));
    } else {
      unawaited(_hydrate(item));
    }
  }

  Future<void> _hydrate(MediaItem item) async {
    if (_enriched.containsKey(item.id) || !_hydrating.add(item.id)) return;
    final catalog = item.catalogItem;
    final source = _explore.activeSource;
    if (catalog == null || source == null) {
      _hydrating.remove(item.id);
      return;
    }
    try {
      final detail = await source.fetchDetail(catalog, castLimit: 0, relatedLimit: 0);
      if (!mounted) return;
      _enriched[item.id] = spotlightItemFor(detail.item);
      // Only the spotlight reads the enriched copies: refresh it alone (and
      // only when it shows this item) instead of rebuilding the screen and
      // rail while the user is still moving.
      if (_spotlight.value?.id == item.id || _spotlight.resolve(_hubs)?.id == item.id) _spotlight.refresh();
    } catch (e) {
      appLogger.w('Watchlist: detail for ${catalog.title} failed: $e');
    } finally {
      _hydrating.remove(item.id);
    }
  }

  MediaItem? _resolveSpotlight() {
    final base = _spotlight.resolve(_hubs);
    if (base == null) return null;
    final enriched = _enriched[base.id];
    if (enriched != null) return enriched;
    final catalog = base.catalogItem;
    return catalog == null ? base : spotlightItemFor(catalog);
  }

  Widget _stateMessage() {
    if (_loading) return const Center(child: CinaraLoadingLogo(size: 140));
    if (_error != null) {
      return Center(
        child: ErrorStateWidget(
          message: _error!,
          icon: Symbols.error_outline_rounded,
          onRetry: () => unawaited(_load()),
        ),
      );
    }
    return Center(
      child: EmptyStateWidget(message: t.watchlist.empty, icon: Symbols.bookmark_rounded),
    );
  }

  Widget _topBar({required bool transparent}) {
    return SafeArea(
      bottom: false,
      child: AppBar(
        primary: false,
        automaticallyImplyLeading: false,
        backgroundColor: transparent ? Colors.transparent : null,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: TabChipStrip(
          children: [
            for (final (index, tab) in WatchlistTab.values.indexed) ...[
              if (index > 0) const SizedBox(width: 8),
              // Left/right only move focus along the bar; Enter switches tab,
              // so Sort is reachable from any tab (the library bar's
              // select-on-focus would land on Movies on the way across).
              FocusableTabChip(
                label: _tabLabel(tab),
                isSelected: tabController.index == index,
                focusNode: getTabChipFocusNode(index),
                onSelect: () {
                  if (tabController.index == index) {
                    _focusContent();
                  } else {
                    setState(() => tabController.index = index);
                  }
                },
                onNavigateLeft: index > 0 ? () => getTabChipFocusNode(index - 1).requestFocus() : onTabBarBack,
                onNavigateRight: index < WatchlistTab.values.length - 1
                    ? () => getTabChipFocusNode(index + 1).requestFocus()
                    : (_tab == WatchlistTab.watchlist ? null : () => _actionBarKey.currentState?.requestFocusOnFirst()),
                onNavigateDown: _focusContent,
                onBack: onTabBarBack,
              ),
            ],
          ],
        ),
        actions: [
          if (_tab != WatchlistTab.watchlist)
            KeyedSubtree(
              key: _sortButtonKey,
              child: FocusableActionBar(
                key: _actionBarKey,
                onNavigateLeft: () => getTabChipFocusNode(WatchlistTab.values.length - 1).requestFocus(),
                onNavigateDown: _focusContent,
                onBack: focusTabBar,
                actions: [
                  FocusableAction(
                    debugLabel: 'watchlist_sort',
                    icon: Symbols.sort_rounded,
                    tooltip: '${t.libraries.sortBy}: ${_sortLabel(_sort)}',
                    onPressed: () => unawaited(_showSortMenu()),
                  ),
                ],
              ),
            ),
          const SizedBox(width: 16),
        ],
      ),
    );
  }

  Widget _buildGrid(List<MediaItem> items) {
    if (items.isEmpty) return _stateMessage();
    return LayoutBuilder(
      builder: (context, constraints) {
        const padding = 16.0;
        final geometry = MediaGridGeometry.resolve(
          context: context,
          crossAxisExtent: constraints.maxWidth - padding * 2,
          density: SettingsService.instance.read(SettingsService.libraryDensity),
        );
        final columns = geometry.columnCount;
        return GridView.builder(
          padding: const EdgeInsets.all(padding),
          gridDelegate: geometry.delegate,
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return FocusableMediaCard(
              key: ValueKey(item.globalKey),
              item: item,
              focusNode: index == 0 ? _firstGridNode : null,
              onTap: () => unawaited(() async {
                if (!await _playFromLibrary(item) && mounted) await navigateToMediaItem(this.context, item);
              }()),
              onNavigateLeft: index % columns == 0 ? _navigateToSidebar : null,
              onNavigateUp: index < columns ? focusTabBar : null,
              onBack: focusTabBar,
            );
          },
        );
      },
    );
  }

  Widget _buildTvWatchlist() {
    return ListenableBuilder(
      listenable: Listenable.merge([_preview, _preview.ready]),
      builder: (context, foreground) {
        final previewPlayer = _preview.player;
        return TvSpotlightScaffold(
          hubs: _hubs,
          spotlightListenable: _spotlight,
          resolveSpotlight: _resolveSpotlight,
          resolveClient: (spotlight) => context.tryGetMediaClientForServer(serverIdOrNull(spotlight?.serverId)),
          previewVideo: previewPlayer == null
              ? null
              : Video(
                  key: ObjectKey(previewPlayer),
                  player: previewPlayer,
                  backgroundColor: Colors.transparent,
                  hasFirstFrame: _preview.ready,
                ),
          previewReady: _preview.ready.value,
          foreground: foreground!,
        );
      },
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          if (_hubs.isEmpty) _stateMessage(),
          if (_hubs.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              // Focus leaving the rail (tab bar, sidebar, a pushed route)
              // ends any trailer preview.
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (hasFocus) {
                  if (!hasFocus) unawaited(_preview.stop(reason: 'focus left the rail'));
                },
                child: TvBrowseRail(
                  key: _tvBrowseRailKey,
                  hubs: _hubs,
                  focusMemory: _hubFocusMemory,
                  iconForHub: (hub, _) => _icon(hub.id),
                  onFocusedItemChanged: _onFocusedItemChanged,
                  onFocusedHubItemChanged: (hub, item) => _preview.focus(
                    hub.id == _trailersHubId ? item.id : null,
                    hub.id == _trailersHubId ? _trailers[item.id]?.url : null,
                  ),
                  onActivateItem: (hub, item) => hub.id == _trailersHubId ? _playTrailer(item) : _playFromLibrary(item),
                  onNavigateUp: focusTabBar,
                  onNavigateToSidebar: _navigateToSidebar,
                  onBack: _navigateToSidebar,
                  tallPosterScale: TvBrowseRailLayout.compactTallPosterScale,
                  widePosterScale: TvBrowseRailLayout.compactEpisodeThumbnailScale,
                ),
              ),
            ),
          Positioned(top: 0, left: 0, right: 0, child: _topBar(transparent: true)),
        ],
      ),
    );
  }

  Widget _buildShelves() {
    if (_hubs.isEmpty) return _stateMessage();
    final keys = [for (final hub in _hubs) _hubKeys.putIfAbsent(hub.id, GlobalKey<HubSectionState>.new)];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        children: [
          for (var i = 0; i < _hubs.length; i++)
            HubSection(
              key: keys[i],
              hub: _hubs[i],
              totalResults: _hubs[i].size,
              focusMemory: _hubFocusMemory,
              icon: _icon(_hubs[i].id),
              onNavigateToSidebar: _navigateToSidebar,
              onNavigateUp: i == 0 ? focusTabBar : null,
              onVerticalNavigation: (isUp) => navigateVerticalHubRows(
                hubCount: keys.length,
                hubIndex: i,
                isUp: isUp,
                onTopBoundary: focusTabBar,
                requestFocus: (target) => keys[target].currentState?.requestFocusFromMemory(),
              ),
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => WatchlistBadgeScope(enabled: false, child: Builder(builder: _buildBody));

  Widget _buildBody(BuildContext context) {
    if (_tab == WatchlistTab.watchlist && PlatformDetector.isTV()) return _buildTvWatchlist();
    return Scaffold(
      body: Column(
        children: [
          _topBar(transparent: false),
          Expanded(child: _tab == WatchlistTab.watchlist ? _buildShelves() : _buildGrid(_gridItems)),
        ],
      ),
    );
  }
}

/// The spotlight's view of a watchlist item: drop Plex's wide banner when a
/// real background exists (banners are small and stretch badly), and drop
/// the poster when there is no background at all so the portrait poster is
/// never blown up full-screen.
MediaItem spotlightItemFor(CatalogItem item) {
  final json = item.toJson();
  final hasBackdrop = (item.backdropUrl?.isNotEmpty ?? false) || (item.backdropVariants?.isNotEmpty ?? false);
  json.remove('bannerUrl');
  if (!hasBackdrop) json.remove('posterUrl');
  return CatalogItem.fromJson(json).toMediaItem();
}
