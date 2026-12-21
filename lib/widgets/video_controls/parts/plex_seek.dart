part of '../video_controls.dart';

/// Plex-style lightweight seeking on TV — the official Samsung app's model,
/// reverse-engineered from its shipped tv-lightning-tizen bundle (5.94.3):
///
/// - Left/right and FF/RW add a fixed step (forward = the large skip amount,
///   backward = the small one; defaults +30 s / −10 s) to a pending target.
///   Repeats add the same step again — no acceleration tiers.
/// - Playback keeps running; only the target moves. A minimal overlay (bar +
///   target/remaining time) shows where the burst is going.
/// - One coalesced seek commits 300 ms after the last press (the official
///   app's seekDebounceDurationMs), not on key-up, so rapid discrete presses
///   merge into a single backend seek instead of a stutter per press.
/// - The target is bounded 5 s short of the end so a skip never lands on the
///   post-play screen ("Bound seek to not seek past last 5s", 5.11.1).
/// - The overlay hides 2 s after the last press (the lightweight OSD timeout);
///   OK commits and raises the full controls, Back cancels an uncommitted
///   burst, and anything else that claims the playhead abandons it.
extension _PlexVideoControlsPlexSeekMethods on _PlexVideoControlsState {
  /// Whether the lightweight model applies right now. Falls back to the legacy
  /// behaviour when no SettingsService is loaded (most widget tests), so the
  /// classic paths keep their coverage without writing the pref.
  bool get _plexStyleSeekEnabled =>
      PlatformDetector.isTV() &&
      !widget.isLive &&
      widget.canControl &&
      (SettingsService.instanceOrNull?.read(SettingsService.tvPlexStyleSeek) ?? false);

  /// Whether the overlay is up or a burst is still armed — the condition for
  /// Back/OK to treat the lightweight seek as the active local layer.
  bool get _plexSeekOverlayActive => _plexSeekOverlayVisible || _plexSeek.pendingPosition != null;

  /// One fixed step of a lightweight burst. The accumulator pins the target
  /// across presses so a slow backend cannot rebase the burst mid-flight, and
  /// reports the clamped travel; the overlay goes up even when the clamp
  /// swallowed the step, so a press at the edge still reads as acknowledged.
  void _plexStyleSeekStep({required bool forward}) {
    final seconds = forward ? _seekTimeLarge : _seekTimeSmall;
    _plexSeek.seekBy(Duration(seconds: forward ? seconds : -seconds));
    _showPlexSeekOverlay();
  }

  void _showPlexSeekOverlay() {
    _plexSeekHideTimer?.cancel();
    _plexSeekFadeTimer?.cancel();
    _setControlsState(() {
      _plexSeekOverlayVisible = true;
      _plexSeekOverlayOpacity = 1.0;
    });
    // While visible, keep the time readout live even when no target is armed
    // (the 2 s window after a commit). Position ticks alone do not rebuild
    // this surface — they only drive marker sync. The notifier scopes the
    // repaint to the overlay subtree.
    _plexSeekTickTimer ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) _plexSeekTick.value++;
    });
    _plexSeekHideTimer = Timer(const Duration(seconds: 2), _fadePlexSeekOverlay);
  }

  void _fadePlexSeekOverlay() {
    if (!mounted) return;
    final fade = tokens(context).slow;
    _setControlsState(() => _plexSeekOverlayOpacity = 0.0);
    _plexSeekFadeTimer = Timer(fade, () {
      if (!mounted) return;
      _setControlsState(() => _plexSeekOverlayVisible = false);
      _plexSeekTickTimer?.cancel();
      _plexSeekTickTimer = null;
    });
  }

  /// Take the overlay down at once — the chrome took over, the item changed,
  /// or the burst was abandoned. A fade would keep describing a seek that is
  /// no longer going anywhere.
  void _dismissPlexSeekOverlay() {
    _plexSeekHideTimer?.cancel();
    _plexSeekHideTimer = null;
    _plexSeekFadeTimer?.cancel();
    _plexSeekFadeTimer = null;
    _plexSeekTickTimer?.cancel();
    _plexSeekTickTimer = null;
    if (!mounted || (!_plexSeekOverlayVisible && _plexSeekOverlayOpacity == 0.0)) return;
    _setControlsState(() {
      _plexSeekOverlayVisible = false;
      _plexSeekOverlayOpacity = 0.0;
    });
  }

  /// Commit the pending target now (OK, or the chrome taking over). A no-op
  /// when nothing is pending.
  void _flushPlexSeek() => _plexSeek.flush();

  /// Back on the lightweight layer: cancel an uncommitted burst outright; a
  /// committed readout only needs dismissing. Either way the press must not
  /// reach the screen's exit chain.
  void _cancelPlexSeekFromBack() {
    if (_plexSeek.hasUncommittedSeek) {
      _plexSeek.cancel(); // onBurstAbandoned takes the overlay down
    } else {
      _dismissPlexSeekOverlay();
    }
  }
}

/// Back-stage predicate for the lightweight seek layer, mirroring
/// [shouldDismissSkipMarkerOnBack]: a local layer takes the dismiss key ahead
/// of the screen's fullscreen and exit stages. Phones are excluded (Back is
/// unconditionally "leave the player" there), as is an open playback prompt
/// whose own Back stage lives on the screen.
bool shouldDismissPlexSeekOnBack({
  required PlayerNavigationKey navigationKey,
  required bool controlsVisible,
  required bool plexSeekActive,
  required bool canControl,
  required bool isMobile,
  required bool playbackPromptOpen,
}) {
  if (isMobile || playbackPromptOpen) return false;
  if (navigationKey != PlayerNavigationKey.back && navigationKey != PlayerNavigationKey.physicalEscape) {
    return false;
  }
  return canControl && !controlsVisible && plexSeekActive;
}