part of '../video_controls.dart';

/// Remote-style TV seeking (hold to scan, FF/RW scan, Down for chapters or
/// info). The logic is [TvScanController]; this extension only wires it to
/// the player and the chrome.
extension _PlexVideoControlsTvScanMethods on _PlexVideoControlsState {
  TvScanController _createTvScanController() => TvScanController(
    // A press that just skipped through the badged path has not seeked yet;
    // scan from where it was going.
    position: () => _hiddenSeek.pendingPosition ?? widget.player.state.position,
    duration: () => widget.player.state.duration,
    skipSeconds: () => _seekTimeSmall,
    onScanStarted: _onTvScanStarted,
    onCommit: _commitTvScan,
    onOpenChaptersOrInfo: _openChaptersOrInfoFromRemote,
  );

  /// Whether remote-style scanning applies right now: TV, setting on, an
  /// on-demand item the viewer may control. Plex-style lightweight seeking
  /// supersedes it — its fixed-step bursts own held arrows and FF/RW instead.
  bool get _tvScanEnabled =>
      PlatformDetector.isTV() &&
      !widget.isLive &&
      widget.canControl &&
      !_plexStyleSeekEnabled &&
      (SettingsService.instanceOrNull?.read(SettingsService.tvHoldToScan) ?? false);

  /// Hook at the top of [_handleControlsKeyEvent] (and, through
  /// `DesktopVideoControls.onTvScanKey`, the seek bar). Null means the scan
  /// does not want the event and normal handling continues.
  KeyEventResult? _handleTvScanKey(KeyEvent event, {required bool chromeHidden}) {
    final scan = _tvScan;
    if (!scan.scanning && !_tvScanEnabled) return null;
    // Back cancels a running scan through the usual Back staging, so the
    // key-up does not also leave the player.
    if (scan.scanning) {
      final navigationKey = classifyPlayerNavigationKey(event, isAppleTV: PlatformDetector.isAppleTV());
      if (navigationKey == PlayerNavigationKey.back || navigationKey == PlayerNavigationKey.physicalEscape) {
        return handlePlayerNavigationKeyAction(event, navigationKey, scan.cancel);
      }
    }
    if (!scan.handleKey(event, chromeHidden: chromeHidden)) return null;
    if (_showControls && event.isActionable) _restartHideTimerForCurrentPlaybackState();
    return KeyEventResult.handled;
  }

  void _onTvScanStarted() {
    _hiddenSeek.cancel();
    _dismissSkipFeedback();
    _desktopControlsKey.currentState?.abandonPendingSeek();
    if (widget.player.state.playing) unawaited(_tvScanTransport(TransportCommand.pause));
  }

  void _commitTvScan(Duration target, {required bool resume}) {
    unawaited(() async {
      await _seekToPosition(target);
      if (resume && mounted) await _tvScanTransport(TransportCommand.play);
    }());
  }

  /// Play/pause without the rewind-on-resume step [_playOrPause] applies: the
  /// viewer just chose this exact point.
  Future<void> _tvScanTransport(TransportCommand command) async {
    final requested = widget.onPlayPauseRequested;
    if (requested != null) {
      await requested(command);
      return;
    }
    await (command == TransportCommand.play ? widget.player.play() : widget.player.pause());
  }

  /// Down with the chrome hidden: the chapter strip when the item has one,
  /// otherwise the Now Playing info card.
  void _openChaptersOrInfoFromRemote() {
    if (_chapters.isNotEmpty) {
      appLogger.i('TvScan: Down opens chapters');
      _showControlsWithFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _desktopControlsKey.currentState?.openContentStrip();
      });
      return;
    }
    appLogger.i('TvScan: Down opens info');
    widget.chromeController.showInfoOverlay();
  }
}
