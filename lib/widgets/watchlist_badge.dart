import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../media/catalog_item_ref.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../models/catalog/catalog_item.dart';
import '../providers/catalog_sources_provider.dart';
import '../services/catalog/catalog_source.dart';
import '../services/settings_service.dart';
import 'app_icon.dart';

/// Bright accent for the "on your watchlist" marker beside a title's year, so
/// it reads at a glance on dark artwork from across the room.
const Color kWatchlistBadgeColor = Color(0xFFFFC400);

/// The marker's glyph: a filled bookmark, matching the Watchlist tab icon.
const IconData kWatchlistBadgeIcon = Symbols.bookmark_rounded;

/// Turns the watchlist marker off for a subtree (the Watchlist tab itself,
/// where every item is on the watchlist).
class WatchlistBadgeScope extends InheritedWidget {
  const WatchlistBadgeScope({super.key, required this.enabled, required super.child});

  final bool enabled;

  static bool enabledOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WatchlistBadgeScope>()?.enabled ?? true;

  @override
  bool updateShouldNotify(WatchlistBadgeScope oldWidget) => oldWidget.enabled != enabled;
}

/// The Plex Discover rating key in a library item's `plex://movie/<key>` or
/// `plex://show/<key>` guid, which is the id the Plex watchlist keys on.
String? plexDiscoverKeyFromGuid(String? guid) {
  if (guid == null) return null;
  final match = RegExp(r'^plex://(?:movie|show)/([0-9a-fA-F]+)$').firstMatch(guid);
  return match?.group(1);
}

/// Whether [item] is on one of the connected watchlists. Cheap and
/// synchronous: catalog items ask their own source, Plex library items match
/// their guid against the Plex watchlist snapshot, and any other library item
/// uses ids already resolved for it this session. Null-safe: an unloaded
/// snapshot reads as "not on the watchlist".
bool isItemOnWatchlist(CatalogSourcesProvider sources, MediaItem item) {
  if (item.kind != MediaKind.movie && item.kind != MediaKind.show) return false;

  final catalog = item.catalogItem;
  if (catalog != null) {
    return sources.watchlistSourceFor(catalog)?.isOnWatchlist(catalog.kind, catalog.ids) ?? false;
  }

  if (item case PlexMediaItem(:final guid)) {
    final key = plexDiscoverKeyFromGuid(guid);
    if (key != null) {
      final plex = sources.connectedSources.where((s) => s.id == CatalogSourceId.plex && s.supportsWatchlist);
      for (final source in plex) {
        if (source.isOnWatchlist(item.kind, CatalogItemIds(plex: key)) == true) return true;
      }
    }
  }

  final candidates = sources.cachedWatchlistCandidatesFor(item);
  if (candidates != null) {
    for (final candidate in candidates) {
      if (candidate.source.isOnWatchlist(item.kind, candidate.ids) == true) return true;
    }
  }
  return false;
}

/// Rebuilds [builder] when watchlist membership or the badge setting changes,
/// and asks each watchlist source to load its snapshot (coalesced, once per
/// session) so the first build of a screen can light the markers up.
class WatchlistAwareBuilder extends StatelessWidget {
  const WatchlistAwareBuilder({super.key, required this.builder});

  /// [showBadgeFor] answers whether to draw the marker for an item here.
  final Widget Function(BuildContext context, bool Function(MediaItem item) showBadgeFor) builder;

  @override
  Widget build(BuildContext context) {
    final scopeEnabled = WatchlistBadgeScope.enabledOf(context);
    final sources = context.watch<CatalogSourcesProvider?>();
    final settings = SettingsService.instanceOrNull;
    if (!scopeEnabled || sources == null || settings == null) {
      return builder(context, (_) => false);
    }
    final watchlistSources = <CatalogSource>[...sources.watchlistCapableSources];
    for (final source in watchlistSources) {
      // Fire-and-forget; the source coalesces repeat calls.
      // ignore: discarded_futures
      source.ensureWatchlistLoaded();
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        settings.listenable(SettingsService.showWatchlistBadge),
        for (final source in watchlistSources) source.watchlistChanges,
      ]),
      builder: (context, _) {
        final enabled = settings.read(SettingsService.showWatchlistBadge);
        return builder(context, (item) => enabled && isItemOnWatchlist(sources, item));
      },
    );
  }
}

/// The marker itself, sized to sit beside a line of metadata text.
class WatchlistBadgeIcon extends StatelessWidget {
  const WatchlistBadgeIcon({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => AppIcon(kWatchlistBadgeIcon, size: size, fill: 1, color: kWatchlistBadgeColor);
}

/// A year/subtitle [text] followed by the watchlist marker when [item] is on
/// a watchlist, for single-line card captions.
class WatchlistAwareCaption extends StatelessWidget {
  const WatchlistAwareCaption({super.key, required this.item, required this.text, this.style});

  final MediaItem item;
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return WatchlistAwareBuilder(
      builder: (context, showBadgeFor) {
        final caption = Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
        if (!showBadgeFor(item)) return caption;
        final size = (style?.fontSize ?? 12) * 1.15;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: caption),
            const SizedBox(width: 5),
            WatchlistBadgeIcon(size: size),
          ],
        );
      },
    );
  }
}
