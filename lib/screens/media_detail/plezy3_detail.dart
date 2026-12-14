part of '../media_detail_screen.dart';

/// Bridges this screen's state into the Plezy 3 skin's detail page
/// ([Plezy3DetailView]). The skin only changes presentation: Play, Shuffle,
/// Download, Watched and the ⋮ menu call the same handlers as the classic
/// action row, and seasons and episodes come from the same loaders.
extension _MediaDetailPlezy3 on _MediaDetailScreenState {
  /// The skin replaces the side-navigation layouts (TV, desktop, tablets);
  /// offline detail keeps the classic page, which resolves local artwork.
  bool _usesPlezy3Detail(BuildContext context) =>
      !widget.isOffline && InterfaceStyle.of(context).isPlezy3 && PlatformDetector.shouldUseSideNavigation(context);

  Widget _buildPlezy3Detail(BuildContext context, MediaItem metadata) {
    final size = MediaQuery.sizeOf(context);
    final hideSpoilers = SettingsService.instance.read(SettingsService.hideSpoilers);
    final isShowLike = metadata.isShow || metadata.isSeason;
    final playEpisode = metadata.isShow ? _showPlayEpisode() : null;
    final playIcon = _getPlayButtonIcon(metadata);
    final playLabel = playEpisode != null
        ? t.plezy3.episodeCode(season: '${playEpisode.parentIndex ?? 0}', episode: '${playEpisode.index ?? 0}')
        : metadata.isShow
        ? t.plezy3.episodeCode(season: '${defaultPlaybackSeason(_seasons)?.index ?? 1}', episode: '1')
        : '';
    final playAction = playIcon == Symbols.resume_rounded ? t.common.resume : t.common.play;

    final genres = metadata.genres ?? const <String>[];
    final metadataParts = <String>[
      if (metadata.year != null) '${metadata.year}',
      if (metadata.contentRating != null && metadata.contentRating!.isNotEmpty) metadata.contentRating!,
      ...genres.take(2),
    ];
    final rating = metadata.rating;
    final target = _playbackTargetItem(metadata);
    final versions = target?.mediaVersions;
    final fileInfo = versions == null || versions.isEmpty ? null : versions.first.displayLabel;

    final showSeasonChips = metadata.isShow && !_isFlattenEpisodeList && _seasons.length > 1;
    final episodes = isShowLike ? _episodes : const <MediaItem>[];

    Future<void> play() async {
      if (!_canUseDetail) return;
      appLogger.i('Plezy3 skin: detail play (${metadata.kind.name}, resume=${playIcon == Symbols.resume_rounded})');
      if (metadata.isShow) {
        final episode = _showPlayEpisode();
        if (episode != null) {
          await navigateToVideoPlayerWithRefresh(
            context,
            metadata: episode,
            isOffline: widget.isOffline,
            onRefresh: _refreshWatchState,
            isLaunchCurrent: () => _canUseDetail,
          );
        } else {
          await _playFirstEpisode();
        }
      } else if (metadata.isSeason) {
        if (_episodes.isNotEmpty) {
          await navigateToVideoPlayerWithRefresh(
            context,
            metadata: _episodes.first,
            isOffline: widget.isOffline,
            onRefresh: _refreshWatchState,
            isLaunchCurrent: () => _canUseDetail,
          );
        } else {
          await _playFirstEpisode();
        }
      } else {
        await navigateToVideoPlayerWithRefresh(
          context,
          metadata: metadata,
          isOffline: widget.isOffline,
          onRefresh: _refreshWatchState,
          isLaunchCurrent: () => _canUseDetail,
        );
      }
    }

    Future<void> playEpisodeItem(MediaItem episode) async {
      if (!_canUseDetail) return;
      await navigateToVideoPlayerWithRefresh(
        context,
        metadata: episode,
        isOffline: widget.isOffline,
        onRefresh: _refreshWatchState,
        isLaunchCurrent: () => _canUseDetail,
      );
    }

    final view = Plezy3DetailView(
      title: metadata.displayTitle,
      background: Plezy3Artwork.build(context, metadata, Plezy3ArtworkKind.backdrop),
      logo: _buildDetailLogoOrTitle(
        context,
        metadata,
        width: size.width * 0.42,
        height: 220,
        availableWidth: size.width * 0.58,
        titleBuilder: (context, title) => Text(
          title,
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
      metadataParts: metadataParts,
      score: rating == null || rating <= 0 ? null : rating.toStringAsFixed(1),
      synopsis: _tvDetailDescription(metadata, hideSpoilers: hideSpoilers),
      playLabel: playLabel,
      playIcon: playIcon,
      playSemanticLabel: playLabel.isEmpty ? playAction : '$playAction $playLabel',
      playFocusNode: _playButtonFocusNode,
      onPlay: () => unawaited(play()),
      actions: [
        if (isShowLike)
          Plezy3DetailAction(
            icon: Symbols.shuffle_rounded,
            tooltip: t.tooltips.shufflePlay,
            onSelect: () => unawaited(_handleShufflePlayWithQueue(context, metadata)),
          ),
        if (!PlatformDetector.isAppleTV())
          Plezy3DetailAction(
            icon: Symbols.download_rounded,
            tooltip: t.navigation.downloads,
            onSelect: () => unawaited(_handleDownloadButtonPressed(context, metadata)),
          ),
        Plezy3DetailAction(
          icon: metadata.isWatched ? Symbols.visibility_off_rounded : Symbols.visibility_rounded,
          tooltip: metadata.isWatched ? t.tooltips.markAsUnwatched : t.tooltips.markAsWatched,
          onSelect: () => unawaited(_handleWatchedTogglePressed(metadata)),
        ),
        Plezy3DetailAction(
          icon: Symbols.more_vert_rounded,
          tooltip: t.plezy3.more,
          onSelect: () {
            if (_canUseDetail) _contextMenuKey.currentState?.showContextMenu(context);
          },
        ),
      ],
      fileInfo: fileInfo,
      fileInfoTrailing: _buildPlaybackTracksStatus(
        context,
        metadata,
        isTv: PlatformDetector.isTV(),
        tvScale: 1,
        maxWidth: size.width * 0.4,
      ),
      seasonLabels: showSeasonChips
          ? [
              for (final season in _seasons)
                season.title ?? t.plezy3.episodeCode(season: '${season.index}', episode: ''),
            ]
          : const [],
      selectedSeason: _selectedSeasonIndex,
      onSeasonSelected: showSeasonChips ? _selectSeason : null,
      episodes: episodes,
      isLoadingEpisodes: isShowLike && (_isLoadingSeasons || !_hasLoadedEpisodes),
      onEpisodeSelected: (episode) => unawaited(playEpisodeItem(episode)),
      onBack: _popMediaDetail,
    );

    final blockSystemBack = InputModeTracker.shouldBlockSystemBack(context);
    return OverlaySheetHost(
      canPop: !blockSystemBack,
      onSystemBack: _handleMediaDetailSystemBack,
      child: Focus(
        onKeyEvent: _handleMediaDetailBackKey,
        child: Scaffold(
          backgroundColor: Plezy3Colors.background,
          body: MediaContextMenu(
            key: _contextMenuKey,
            item: metadata,
            onRefresh: (source) => unawaited(_refreshItemInPlace(source)),
            child: Plezy3Scale(child: view),
          ),
        ),
      ),
    );
  }
}
