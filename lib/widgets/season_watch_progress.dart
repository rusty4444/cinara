import 'package:flutter/material.dart';

import '../i18n/strings.g.dart';
import '../media/media_item.dart';

/// Watched/total episode counts for a season chip or season hub header.
@immutable
class SeasonWatchProgress {
  final int watched;
  final int total;

  const SeasonWatchProgress({required this.watched, required this.total});

  double get fraction => total <= 0 ? 0 : (watched / total).clamp(0.0, 1.0).toDouble();
  bool get isComplete => total > 0 && watched >= total;
  bool get isStarted => watched > 0;

  /// "3 of 10 watched", for semantics.
  String get semanticLabel => t.discover.seasonWatchProgress(watched: watched, total: total);

  /// Progress for [season], or null when its episode total is unknown.
  ///
  /// [season] should already be resolved against the watch-state store, so a
  /// season marked watched reads as complete straight away. When
  /// [loadedEpisodes] holds every episode of the season (also resolved), the
  /// count comes from them instead: marking one episode then moves the chip
  /// immediately, before the server's season counts are refetched.
  static SeasonWatchProgress? of(MediaItem season, {List<MediaItem>? loadedEpisodes}) {
    final total = season.leafWatchTotal;
    if (total == null) return null;
    final episodes = loadedEpisodes;
    if (episodes != null && episodes.isNotEmpty && episodes.length >= total) {
      final watched = episodes.where((episode) => episode.isWatched).length;
      return SeasonWatchProgress(watched: watched.clamp(0, total), total: total);
    }
    final viewed = season.viewedLeafCount;
    if (viewed == null) return null;
    return SeasonWatchProgress(watched: viewed.clamp(0, total), total: total);
  }

  @override
  bool operator ==(Object other) => other is SeasonWatchProgress && other.watched == watched && other.total == total;

  @override
  int get hashCode => Object.hash(watched, total);
}

/// A thin progress bar for a season chip: the watched share of its episodes.
class SeasonProgressBar extends StatelessWidget {
  final SeasonWatchProgress progress;
  final Color color;
  final double width;
  final double height;

  const SeasonProgressBar({super.key, required this.progress, required this.color, this.width = 40, this.height = 3});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('season_progress_bar'),
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: LinearProgressIndicator(
          value: progress.fraction,
          minHeight: height,
          color: color,
          backgroundColor: color.withValues(alpha: 0.25),
        ),
      ),
    );
  }
}

/// "3/10" plus a short bar, for the TV detail rail's season headers.
class SeasonProgressSummary extends StatelessWidget {
  final SeasonWatchProgress progress;
  final Color color;
  final double scale;

  const SeasonProgressSummary({super.key, required this.progress, required this.color, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: progress.semanticLabel,
      child: ExcludeSemantics(
        child: Row(
          key: const ValueKey('season_progress_summary'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${progress.watched}/${progress.total}',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: color,
                fontSize: 15 * scale,
                height: 1,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(width: 8 * scale),
            SeasonProgressBar(progress: progress, color: color, width: 56 * scale, height: 4 * scale),
          ],
        ),
      ),
    );
  }
}
