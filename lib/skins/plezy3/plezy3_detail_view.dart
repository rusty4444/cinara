import '../../widgets/cinara_logo.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../widgets/app_icon.dart';
import 'plezy3_theme.dart';
import 'widgets/plezy3_cards.dart';
import 'widgets/plezy3_controls.dart';
import 'widgets/plezy3_focusable.dart';

/// A round action under the Play button (Shuffle, Download, Watched, More).
class Plezy3DetailAction {
  const Plezy3DetailAction({required this.icon, required this.tooltip, this.onSelect, this.filled = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onSelect;
  final bool filled;
}

/// The Plezy 3 detail page: logo or title over full-bleed art, the
/// "year · rating · genre" line with the score, synopsis, a large white Play
/// button naming the next episode, round actions, the file info line, then
/// season chips and the episode list. Pure presentation; [MediaDetailScreen]
/// supplies the data and callbacks.
class Plezy3DetailView extends StatefulWidget {
  const Plezy3DetailView({
    super.key,
    required this.title,
    required this.background,
    required this.metadataParts,
    required this.playLabel,
    required this.playIcon,
    required this.playSemanticLabel,
    required this.onPlay,
    required this.actions,
    this.logo,
    this.score,
    this.synopsis,
    this.fileInfo,
    this.fileInfoTrailing,
    this.seasonLabels = const [],
    this.selectedSeason = 0,
    this.onSeasonSelected,
    this.episodes = const [],
    this.onEpisodeSelected,
    this.onBack,
    this.playFocusNode,
    this.isLoadingEpisodes = false,
  });

  final String title;
  final Widget background;
  final Widget? logo;
  final List<String> metadataParts;
  final String? score;
  final String? synopsis;
  final String playLabel;
  final IconData playIcon;
  final String playSemanticLabel;
  final VoidCallback onPlay;
  final List<Plezy3DetailAction> actions;
  final String? fileInfo;
  final Widget? fileInfoTrailing;
  final List<String> seasonLabels;
  final int selectedSeason;
  final ValueChanged<int>? onSeasonSelected;
  final List<MediaItem> episodes;
  final ValueChanged<MediaItem>? onEpisodeSelected;
  final VoidCallback? onBack;
  final FocusNode? playFocusNode;
  final bool isLoadingEpisodes;

  @override
  State<Plezy3DetailView> createState() => _Plezy3DetailViewState();
}

class _Plezy3DetailViewState extends State<Plezy3DetailView> {
  final _scrollController = ScrollController();
  FocusNode? _ownPlayNode;

  FocusNode get _playNode => widget.playFocusNode ?? (_ownPlayNode ??= FocusNode(debugLabel: 'plezy3_detail_play'));

  @override
  void dispose() {
    _scrollController.dispose();
    _ownPlayNode?.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    const inset = Plezy3Metrics.contentInset + 48;
    final heroHeight = size.height * 0.92;
    return ColoredBox(
      color: Plezy3Colors.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(left: 0, right: 0, top: 0, height: size.height, child: widget.background),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Color(0xF00A0A0A), Color(0xB30A0A0A), Color(0x330A0A0A)],
                  stops: [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: size.height * 0.55,
            height: size.height * 0.45 + 1,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x000A0A0A), Plezy3Colors.background],
                ),
              ),
            ),
          ),
          FocusTraversalGroup(
            policy: Plezy3Focusable.traversalPolicy(),
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(inset, 0, inset, 64),
              children: [
                SizedBox(
                  height: heroHeight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: _hero(context, size),
                  ),
                ),
                if (widget.seasonLabels.length > 1) ...[const SizedBox(height: 8), _seasonChips()],
                const SizedBox(height: 28),
                ..._episodes(),
              ],
            ),
          ),
          if (widget.onBack != null)
            Positioned(
              left: 32,
              top: 32,
              child: Plezy3RoundIconButton(
                icon: Symbols.arrow_back_rounded,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                size: 52,
                onSelect: widget.onBack,
                onDownEdge: _playNode.requestFocus,
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _hero(BuildContext context, Size size) {
    final maxTextWidth = size.width * 0.58;
    return [
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxTextWidth, maxHeight: 240),
        child:
            widget.logo ??
            Text(
              widget.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Plezy3Colors.text,
                fontSize: 76,
                fontWeight: FontWeight.w800,
                height: 1.05,
                letterSpacing: -1.5,
              ),
            ),
      ),
      const SizedBox(height: 26),
      if (widget.metadataParts.isNotEmpty)
        Text(
          widget.metadataParts.join('  ·  '),
          style: const TextStyle(color: Plezy3Colors.textSecondary, fontSize: 24, fontWeight: FontWeight.w500),
        ),
      if (widget.score != null) ...[
        const SizedBox(height: 14),
        Row(
          children: [
            const AppIcon(Symbols.thumb_up_rounded, fill: 1, size: 26, color: Plezy3Colors.text),
            const SizedBox(width: 10),
            Text(
              widget.score!,
              style: const TextStyle(color: Plezy3Colors.text, fontSize: 26, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ],
      if (widget.synopsis != null && widget.synopsis!.isNotEmpty) ...[
        const SizedBox(height: 18),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxTextWidth),
          child: Text(
            widget.synopsis!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Plezy3Colors.textSecondary, fontSize: 22, height: 1.4),
          ),
        ),
      ],
      const SizedBox(height: 34),
      // Any hero control taking focus brings the whole hero back into view.
      Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) {
          if (focused) _scrollToTop();
        },
        child: Row(
          children: [
            Plezy3PrimaryButton(
              focusNode: _playNode,
              autofocus: true,
              icon: widget.playIcon,
              label: widget.playLabel,
              semanticLabel: widget.playSemanticLabel,
              onSelect: widget.onPlay,
              onUpEdge: () {},
            ),
            for (final action in widget.actions) ...[
              const SizedBox(width: 18),
              Plezy3RoundIconButton(
                icon: action.icon,
                tooltip: action.tooltip,
                onSelect: action.onSelect,
                fill: action.filled ? 1 : 0,
                onUpEdge: () {},
              ),
            ],
          ],
        ),
      ),
      if (widget.fileInfo != null || widget.fileInfoTrailing != null) ...[
        const SizedBox(height: 22),
        Row(
          children: [
            if (widget.fileInfo != null)
              Text(
                widget.fileInfo!,
                style: const TextStyle(color: Plezy3Colors.textSecondary, fontSize: 21, fontWeight: FontWeight.w500),
              ),
            if (widget.fileInfo != null && widget.fileInfoTrailing != null) const SizedBox(width: 18),
            if (widget.fileInfoTrailing != null) Flexible(child: widget.fileInfoTrailing!),
          ],
        ),
      ],
      const SizedBox(height: 36),
    ];
  }

  Widget _seasonChips() {
    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(4),
        itemCount: widget.seasonLabels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) => Center(
          child: Plezy3Pill(
            label: widget.seasonLabels[index],
            height: 58,
            selected: index == widget.selectedSeason,
            onSelect: widget.onSeasonSelected == null ? null : () => widget.onSeasonSelected!(index),
            onUpEdge: () {
              _scrollToTop();
              _playNode.requestFocus();
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _episodes() {
    if (widget.episodes.isEmpty) {
      if (widget.isLoadingEpisodes) {
        return const [Center(child: CinaraLoadingLogo(size: 96))];
      }
      return const [];
    }
    return [
      for (final episode in widget.episodes)
        Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Plezy3EpisodeRow(
            episode: episode,
            onSelect: widget.onEpisodeSelected == null ? null : () => widget.onEpisodeSelected!(episode),
          ),
        ),
    ];
  }
}

/// One row of the detail page's episode list: still with progress, then
/// "2. The Pickle Gambit", the runtime and the synopsis.
class Plezy3EpisodeRow extends StatelessWidget {
  const Plezy3EpisodeRow({super.key, required this.episode, this.onSelect});

  final MediaItem episode;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final progress = plezy3Progress(episode);
    final minutes = episode.durationMs == null ? null : (episode.durationMs! / 60000).round();
    final title = t.plezy3.episodeNumberTitle(number: '${episode.index ?? ''}', title: episode.title ?? '');
    return Plezy3Focusable(
      onSelect: onSelect,
      semanticLabel: title,
      scrollAlignment: 0.3,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: focused ? const Color(0x1FFFFFFF) : Colors.transparent,
          borderRadius: BorderRadius.circular(Plezy3Metrics.cardRadius + 4),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 300,
              height: 169,
              child: Plezy3FocusFrame(
                focused: focused,
                radius: Plezy3Metrics.posterRadius,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Plezy3Artwork.build(context, episode, Plezy3ArtworkKind.wide),
                    if (episode.isWatched && progress == null)
                      const Positioned(top: 10, right: 10, child: Plezy3WatchedBadge(size: 26)),
                    if (progress != null)
                      Positioned(left: 12, right: 12, bottom: 12, child: Plezy3ProgressBar(value: progress, height: 4)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 28),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 6),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Plezy3Colors.text, fontSize: 30, fontWeight: FontWeight.w700),
                  ),
                  if (minutes != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      t.plezy3.minutes(count: minutes),
                      style: const TextStyle(color: Plezy3Colors.textMuted, fontSize: 19),
                    ),
                  ],
                  if (episode.summary != null && episode.summary!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      episode.summary!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Plezy3Colors.textSecondary, fontSize: 19, height: 1.35),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
