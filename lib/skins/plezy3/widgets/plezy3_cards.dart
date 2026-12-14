import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../plezy3_theme.dart';
import 'plezy3_controls.dart';
import 'plezy3_focusable.dart';

/// Which artwork a skin slot shows.
enum Plezy3ArtworkKind { poster, wide, backdrop }

typedef Plezy3ArtworkBuilder = Widget Function(BuildContext context, MediaItem item, Plezy3ArtworkKind kind);

/// Supplies artwork to the skin. The default loads server artwork through
/// [OptimizedMediaImage]; tests and review screenshots inject placeholders so
/// no network or server client is needed.
class Plezy3Artwork extends InheritedWidget {
  const Plezy3Artwork({super.key, required this.builder, required super.child});

  final Plezy3ArtworkBuilder builder;

  static Widget build(BuildContext context, MediaItem item, Plezy3ArtworkKind kind) {
    final scope = context.dependOnInheritedWidgetOfExactType<Plezy3Artwork>();
    return (scope?.builder ?? defaultBuilder)(context, item, kind);
  }

  /// The image path a slot uses: episode stills or show art for wide cards,
  /// series posters for episodes in poster rows, the item's own art for
  /// backdrops.
  static String? pathFor(MediaItem item, Plezy3ArtworkKind kind) => switch (kind) {
    Plezy3ArtworkKind.poster => item.posterThumb(),
    Plezy3ArtworkKind.wide =>
      item.isEpisode ? (item.thumbPath ?? item.grandparentArtPath ?? item.artPath) : (item.artPath ?? item.thumbPath),
    Plezy3ArtworkKind.backdrop => item.artPath ?? item.grandparentArtPath ?? item.thumbPath,
  };

  static Widget defaultBuilder(BuildContext context, MediaItem item, Plezy3ArtworkKind kind) {
    final client = context.tryGetMediaClientWithFallback(serverIdOrNull(item.serverId));
    final path = pathFor(item, kind);
    return switch (kind) {
      Plezy3ArtworkKind.poster => OptimizedMediaImage.poster(client: client, imagePath: path),
      Plezy3ArtworkKind.wide ||
      Plezy3ArtworkKind.backdrop => OptimizedMediaImage.thumb(client: client, imagePath: path),
    };
  }

  @override
  bool updateShouldNotify(Plezy3Artwork oldWidget) => builder != oldWidget.builder;
}

/// Fraction watched, or null when there is nothing to show.
double? plezy3Progress(MediaItem item) {
  final offset = item.viewOffsetMs;
  final duration = item.durationMs;
  if (offset != null && duration != null && duration > 0 && offset > 0) return offset / duration;
  final leaf = item.leafWatchFraction;
  if (leaf != null && leaf > 0 && leaf < 1) return leaf;
  return null;
}

/// "S9 E2 · The Pickle Gambit" for episodes, the year otherwise.
String? plezy3Subtitle(MediaItem item) {
  if (item.isEpisode) {
    final code = t.plezy3.episodeCode(season: '${item.parentIndex ?? 0}', episode: '${item.index ?? 0}');
    final title = item.title;
    return title == null || title.isEmpty ? code : t.plezy3.episodeSubtitle(code: code, title: title);
  }
  return item.year?.toString();
}

/// Card title: the show for episodes, the item otherwise.
String plezy3Title(MediaItem item) => item.isEpisode ? (item.grandparentTitle ?? item.title ?? '') : item.title ?? '';

/// Rounded artwork with the skin's white focus outline.
class Plezy3FocusFrame extends StatelessWidget {
  const Plezy3FocusFrame({super.key, required this.focused, required this.radius, required this.child});

  final bool focused;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: focused ? Plezy3Colors.focusRing : Colors.transparent,
          width: Plezy3Metrics.focusRingWidth,
          strokeAlign: BorderSide.strokeAlignOutside,
        ),
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: focused ? const [BoxShadow(color: Color(0x40FFFFFF), blurRadius: 16)] : const [],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(color: Plezy3Colors.surface, child: child),
      ),
    );
  }
}

/// White circle with a dark tick (top-right of watched posters).
class Plezy3WatchedBadge extends StatelessWidget {
  const Plezy3WatchedBadge({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      child: Center(
        child: AppIcon(Symbols.check_rounded, size: size * 0.66, color: Plezy3Colors.onWhite, weight: 700),
      ),
    );
  }
}

/// Large landscape Continue Watching card: artwork with a progress bar along
/// its bottom, title and episode line beneath.
class Plezy3WideCard extends StatelessWidget {
  const Plezy3WideCard({
    super.key,
    required this.item,
    this.onSelect,
    this.onLongSelect,
    this.focusNode,
    this.onLeftEdge,
    this.onFocusChange,
    this.width = Plezy3Metrics.wideCardWidth,
    this.height = Plezy3Metrics.wideCardHeight,
  });

  final MediaItem item;
  final VoidCallback? onSelect;
  final VoidCallback? onLongSelect;
  final FocusNode? focusNode;
  final VoidCallback? onLeftEdge;
  final ValueChanged<bool>? onFocusChange;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final progress = plezy3Progress(item);
    final subtitle = plezy3Subtitle(item);
    final title = plezy3Title(item);
    return SizedBox(
      width: width,
      child: Plezy3Focusable(
        focusNode: focusNode,
        onSelect: onSelect,
        onLongSelect: onLongSelect,
        onLeftEdge: onLeftEdge,
        onFocusChange: onFocusChange,
        semanticLabel: [title, ?subtitle].join(', '),
        builder: (context, focused) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: height,
              width: width,
              child: Plezy3FocusFrame(
                focused: focused,
                radius: Plezy3Metrics.cardRadius,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Plezy3Artwork.build(context, item, Plezy3ArtworkKind.wide),
                    if (progress != null) ...[
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 56,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Color(0x99000000)],
                            ),
                          ),
                        ),
                      ),
                      Positioned(left: 16, right: 16, bottom: 14, child: Plezy3ProgressBar(value: progress)),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Plezy3Colors.text, fontSize: 22, fontWeight: FontWeight.w600),
            ),
            if (subtitle != null)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Plezy3Colors.textMuted, fontSize: 18),
              ),
          ],
        ),
      ),
    );
  }
}

/// Portrait poster with title and year captions under it; watched titles get
/// the tick badge, partly watched ones a progress bar.
class Plezy3PosterCard extends StatelessWidget {
  const Plezy3PosterCard({
    super.key,
    required this.item,
    this.onSelect,
    this.onLongSelect,
    this.focusNode,
    this.onLeftEdge,
    this.onUpEdge,
    this.onFocusChange,
    this.width = Plezy3Metrics.posterWidth,
    this.posterHeight,
    this.autofocus = false,
  });

  final MediaItem item;
  final VoidCallback? onSelect;
  final VoidCallback? onLongSelect;
  final FocusNode? focusNode;
  final VoidCallback? onLeftEdge;
  final VoidCallback? onUpEdge;
  final ValueChanged<bool>? onFocusChange;
  final double width;
  final double? posterHeight;
  final bool autofocus;

  /// Height of the two caption lines plus their gap, for grid layout.
  static double captionHeight(double width) => 14 + width * 0.11 * 1.3 + width * 0.09 * 1.3;

  @override
  Widget build(BuildContext context) {
    final progress = plezy3Progress(item);
    final subtitle = item.isEpisode ? plezy3Subtitle(item) : item.year?.toString();
    final title = plezy3Title(item);
    final height = posterHeight ?? width * 1.5;
    final watched = item.isWatched && progress == null;
    return SizedBox(
      width: width,
      child: Plezy3Focusable(
        focusNode: focusNode,
        autofocus: autofocus,
        onSelect: onSelect,
        onLongSelect: onLongSelect,
        onLeftEdge: onLeftEdge,
        onUpEdge: onUpEdge,
        onFocusChange: onFocusChange,
        semanticLabel: [title, ?subtitle].join(', '),
        builder: (context, focused) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: width,
              height: height,
              child: Plezy3FocusFrame(
                focused: focused,
                radius: Plezy3Metrics.posterRadius,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Plezy3Artwork.build(context, item, Plezy3ArtworkKind.poster),
                    if (watched) const Positioned(top: 10, right: 10, child: Plezy3WatchedBadge()),
                    if (progress != null)
                      Positioned(left: 12, right: 12, bottom: 12, child: Plezy3ProgressBar(value: progress, height: 4)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Plezy3Colors.text, fontSize: width * 0.11, fontWeight: FontWeight.w600),
            ),
            if (subtitle != null)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Plezy3Colors.textMuted, fontSize: width * 0.09),
              ),
          ],
        ),
      ),
    );
  }
}
