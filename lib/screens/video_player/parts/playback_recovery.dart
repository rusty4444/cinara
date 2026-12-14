part of '../../video_player_screen.dart';

/// Per-screen state for player error recovery (Try transcoding, reconnect
/// after a dropped stream). Kept in one holder so the screen gains a single
/// field; the logic lives in [_VideoPlayerRecoveryMethods].
class _PlaybackRecoveryState {
  /// Try transcoding was already used for the item on screen.
  bool tryTranscodeUsed = false;

  /// The failure view's Try transcoding action, when offered.
  VoidCallback? tryTranscode;

  /// Label override for the failure view's primary button (Retry now while
  /// reconnecting).
  String? retryLabel;

  StreamReconnectController? reconnect;

  void clearFailureActions() {
    tryTranscode = null;
    retryLabel = null;
  }
}

extension _VideoPlayerRecoveryMethods on VideoPlayerScreenState {
  StreamReconnectController get _streamReconnect => _recovery.reconnect ??= StreamReconnectController(
    attempt: _attemptStreamReconnect,
    onWaiting: _onStreamReconnectWaiting,
    onGaveUp: _onStreamReconnectGaveUp,
  );

  /// The selected version's codecs and container, for naming the reason.
  ({String? videoCodec, String? audioCodec, String? container}) _currentFormatForFailure() {
    final info = _currentMediaInfo;
    final versions = _availableVersions;
    final index = info?.mediaIndex ?? _currentOpenRequest?.mediaIndex ?? 0;
    final version = index >= 0 && index < versions.length ? versions[index] : versions.firstOrNull;
    final audioTracks = info?.audioTracks ?? const <MediaAudioTrack>[];
    final audio = audioTracks.where((a) => a.selected).firstOrNull ?? audioTracks.firstOrNull;
    return (videoCodec: version?.videoCodec, audioCodec: audio?.codec, container: version?.container);
  }

  /// Hook from [_onPlayerError]'s on-demand fatal branch, before the latch.
  /// Returns true when recovery took the error over (a reconnect is running),
  /// so the caller skips its own failure view; false leaves the caller to
  /// present [message], with [_recovery] already holding any Try transcoding
  /// action and a better headline returned through [headlineOut].
  bool _handleRecoverablePlaybackError(PlayerError err, {required void Function(String headline) headlineOut}) {
    final settings = SettingsService.instanceOrNull;
    final midStream = _firstFrame.rendered || _streamReconnect.active;
    final kind = classifyPlayerFailureKind(
      message: err.message,
      lastLogError: _lastLogError,
      cause: err.cause,
      midStream: midStream,
      transportFaultSeen: _transportFaultSeen,
    );
    appLogger.i('PlayerRecovery: error kind=${kind.name} midStream=$midStream cause=${err.cause}');

    // A reconnect already running owns errors from its reopened streams.
    if (_streamReconnect.active) {
      final position = player?.state.position ?? Duration.zero;
      _latchFatalPlaybackError(PlaybackFailureAction.fatal, cause: err.cause);
      _streamReconnect.onStreamFailed(position);
      return true;
    }

    if (kind == PlaybackFailureKind.connectionLost &&
        (settings?.read(SettingsService.reconnectAfterStreamDrop) ?? true) &&
        !_effectiveIsOffline) {
      // Read before the latch stops the player and resets its position.
      final position = player?.state.position ?? Duration.zero;
      appLogger.i('PlayerRecovery: stream dropped at ${position.inSeconds}s, reconnecting');
      _latchFatalPlaybackError(PlaybackFailureAction.fatal, cause: err.cause);
      _streamReconnect.onStreamFailed(position);
      return true;
    }

    final format = _currentFormatForFailure();
    final headline = playbackFailureHeadline(
      kind,
      videoCodec: format.videoCodec,
      audioCodec: format.audioCodec,
      container: format.container,
    );
    if (headline != null) headlineOut(headline);

    final offer = offersTryTranscoding(
      enabled: settings?.read(SettingsService.offerTranscodeOnPlaybackFailure) ?? true,
      isLive: widget.isLive,
      isOffline: _effectiveIsOffline,
      serverSupportsTranscoding: _serverSupportsTranscoding,
      alreadyTranscoding: _isTranscoding || (_currentOpenRequest?.forceTranscode ?? false),
      alreadyTried: _recovery.tryTranscodeUsed,
      kind: kind,
      cause: err.cause,
    );
    appLogger.i('PlayerRecovery: offer try-transcoding=$offer (transcoding=$_isTranscoding)');
    _recovery.tryTranscode = offer ? () => unawaited(_tryTranscodingAfterFailure()) : null;
    return false;
  }

  /// Reload the failed item at the same position as a server transcode.
  Future<void> _tryTranscodingAfterFailure() async {
    final request = _retryRequestForFailure();
    if (request == null || player == null) return;
    _recovery.tryTranscodeUsed = true;
    _fatalHttpStatuses.clear();
    final target = tryTranscodeRequest(
      current: request.qualityPreset,
      isPlex: request.metadata.backend == MediaBackend.plex,
    );
    appLogger.i('PlayerRecovery: try transcoding preset=${target.preset.name} force=${target.forceTranscode}');
    final outcome = await _reloadMediaInPlace(
      metadata: request.metadata,
      selectedMediaIndex: request.mediaIndex,
      selectedMediaSourceId: request.mediaSourceId,
      qualityPreset: target.preset,
      forceTranscode: target.forceTranscode,
      selectedAudioStreamId: request.audioStreamId,
      useCurrentAudioStreamSelection: false,
      resumePosition: request.resumePosition,
      preserveCurrentTrackSelection: true,
      preservedAudioTrack: _sessionAudioPreference ?? _preferredAudioTrack,
      preservedSubtitleTrack: _sessionSubtitlePreference ?? _preferredSubtitleTrack,
      preservedSecondarySubtitleTrack: _sessionSecondarySubtitlePreference ?? _preferredSecondarySubtitleTrack,
      showErrorUi: false,
      reason: 'try transcoding after playback failure',
    );
    appLogger.i('PlayerRecovery: try transcoding outcome=${outcome.name}');
    if (outcome == MediaReloadOutcome.failed && mounted && _playbackFailureMessage == null) {
      _presentPlaybackFailure(t.messages.playbackFailed);
    }
  }

  Future<StreamReconnectAttemptResult> _attemptStreamReconnect(Duration resumePosition, int attempt) async {
    if (!mounted || _shuttingDown || _isExiting.value) return StreamReconnectAttemptResult.abandoned;
    final current = _currentOpenRequest;
    if (current == null || player == null) return StreamReconnectAttemptResult.abandoned;
    appLogger.i('PlayerRecovery: reconnect attempt $attempt at ${resumePosition.inSeconds}s');
    _fatalHttpStatuses.clear();
    final outcome = await _reloadMediaInPlace(
      metadata: current.metadata,
      selectedMediaIndex: current.mediaIndex,
      selectedMediaSourceId: current.mediaSourceId,
      qualityPreset: current.qualityPreset,
      forceTranscode: current.forceTranscode,
      selectedAudioStreamId: current.audioStreamId,
      useCurrentAudioStreamSelection: false,
      resumePosition: resumePosition,
      preserveCurrentTrackSelection: true,
      preservedAudioTrack: _sessionAudioPreference ?? _preferredAudioTrack,
      preservedSubtitleTrack: _sessionSubtitlePreference ?? _preferredSubtitleTrack,
      preservedSecondarySubtitleTrack: _sessionSecondarySubtitlePreference ?? _preferredSecondarySubtitleTrack,
      showErrorUi: false,
      reason: 'reconnect after dropped stream',
    );
    appLogger.i('PlayerRecovery: reconnect attempt $attempt outcome=${outcome.name}');
    return switch (outcome) {
      MediaReloadOutcome.opened => StreamReconnectAttemptResult.reopened,
      MediaReloadOutcome.failed => StreamReconnectAttemptResult.failed,
      MediaReloadOutcome.superseded || MediaReloadOutcome.rejected => StreamReconnectAttemptResult.abandoned,
    };
  }

  void _onStreamReconnectWaiting(int attempt) {
    if (!mounted || _shuttingDown) return;
    final message = attempt <= 1
        ? t.playerRecovery.connectionLost
        : t.playerRecovery.connectionLostAttempt(attempt: attempt.toString());
    _presentPlaybackFailure(message, retry: _streamReconnect.retryNow, retryLabel: t.playerRecovery.retryNow);
  }

  void _onStreamReconnectGaveUp() {
    appLogger.w('PlayerRecovery: reconnect gave up');
    if (!mounted || _shuttingDown) return;
    _presentPlaybackFailure(t.playerRecovery.reconnectFailed);
  }

  /// The reopened stream rendered (hooked from [_markFirstFrameReady]).
  void _onPlaybackRecoveredFirstFrame() {
    final reconnect = _recovery.reconnect;
    if (reconnect == null || !reconnect.active) return;
    appLogger.i('PlayerRecovery: stream resumed after ${reconnect.attempts} attempt(s)');
    reconnect.onPlaybackResumed();
  }

  /// Back or route exit while reconnecting: stop retrying.
  void _cancelPlaybackRecovery() {
    _recovery.reconnect?.cancel();
  }
}
