import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/services.dart';

import '../../focus/dpad_navigator.dart';
import '../../focus/key_event_utils.dart';
import '../../focus/transport_keys.dart';
import '../../media/media_item.dart';
import '../../media/stepped_seek.dart';
import '../../mpv/mpv.dart';
import '../../media/media_source_info.dart';
import '../../services/fullscreen_state_manager.dart';
import '../../services/live_seek_accumulator.dart';
import '../../services/scrub_preview_source.dart';
import '../../services/video_volume_controller.dart';
import '../../utils/app_logger.dart';
import '../../utils/desktop_window_padding.dart';
import '../../utils/platform_detector.dart';
import '../../utils/formatters.dart';
import '../../i18n/strings.g.dart';
import '../../models/livetv_capture_buffer.dart';
import 'models/track_controls_state.dart';
import 'player_chrome_controller.dart';
import 'widgets/content_strip.dart';
import 'widgets/content_strip_panel.dart';
import 'widgets/live_timeline_bar.dart';
import 'widgets/first_frame_guard.dart';
import 'widgets/finish_time_builder.dart';
import 'widgets/play_pause_stream_builder.dart';
import 'widgets/video_controls_header.dart';
import 'widgets/video_timeline_bar.dart';
import 'widgets/volume_control.dart';
import 'widgets/track_chapter_controls.dart';
import 'video_control_button.dart';
import 'widgets/timeline_slider.dart';
import '../../skins/interface_style.dart';
import '../../skins/plezy3/plezy3_player_controls.dart';
import '../../skins/plezy3/plezy3_scale.dart';

/// Desktop-specific video controls layout with top bar and bottom controls
class DesktopVideoControls extends StatefulWidget {
  final Player player;
  final VideoVolumeController volumeController;
  final MediaItem metadata;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;
  final VoidCallback onPlayPause;
  final List<MediaChapter> chapters;
  final bool chaptersLoaded;
  final bool showChapterMarkersOnTimeline;
  final int seekTimeSmall;
  final VoidCallback onSeekToPreviousChapter;
  final VoidCallback onSeekToNextChapter;
  final VoidCallback? onSeekBackward;
  final VoidCallback? onSeekForward;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<Duration> onSeekEnd;
  final VoidCallback? onScrubStart;
  final VoidCallback? onScrubEnd;
  final IconData Function(int) getReplayIcon;
  final IconData Function(int) getForwardIcon;

  /// Called when focus activity occurs (to reset hide timer)
  final VoidCallback? onFocusActivity;

  /// Called to request focus on play/pause button (e.g., when controls shown via keyboard)
  final VoidCallback? onRequestPlayPauseFocus;

  /// Called when user navigates up from timeline (to hide controls)
  final VoidCallback? onHideControls;

  final TrackControlsState trackControlsState;
  final VoidCallback? onBack;

  /// Notifier for whether first video frame has rendered (shows loading state when false).
  final ValueNotifier<bool>? hasFirstFrame;

  /// Optional callback that returns thumbnail image bytes for a given timestamp.
  final ScrubFrame? Function(Duration time)? thumbnailDataBuilder;

  final String? liveChannelName;

  // Live TV time-shift
  final CaptureBuffer? captureBuffer;
  final bool isAtLiveEdge;
  final int Function(Duration position)? liveEpochForPosition;
  final ValueChanged<int>? onLiveSeek;

  /// Relative live-TV skip entry point (delta seconds); the parent accumulates
  /// and debounces, and reports back the seconds it actually applied.
  final LiveSeekBy? onLiveSeekBy;
  final VoidCallback? onJumpToLive;

  /// TV remote scan hook (`TvScanController`): consulted first on the seek
  /// bar; true means the scan owns the key.
  final bool Function(KeyEvent event)? onTvScanKey;

  /// Whether to use dpad navigation for content strip (TV or keyboard nav mode)
  final bool useDpadNavigation;

  final String? serverId;

  final bool showQueueTab;

  /// Called when a queue item is selected in the content strip
  final Function(MediaItem)? onQueueItemSelected;

  /// Called to cancel auto-hide timer (e.g., when content strip is shown)
  final VoidCallback? onCancelAutoHide;

  final VoidCallback? onStartAutoHide;

  /// Called when content strip visibility changes
  final ValueChanged<bool>? onContentStripVisibilityChanged;
  final PlayerChromeController? chromeController;

  /// Called when a seek should be executed by the owning screen.
  final Future<void> Function(Duration position)? onSeekRequested;

  /// Called when a seek operation completes successfully.
  final Function(Duration position)? onSeekCompleted;

  const DesktopVideoControls({
    super.key,
    required this.player,
    required this.volumeController,
    required this.metadata,
    this.onNext,
    this.onPrevious,
    required this.onPlayPause,
    required this.chapters,
    required this.chaptersLoaded,
    this.showChapterMarkersOnTimeline = true,
    required this.seekTimeSmall,
    required this.onSeekToPreviousChapter,
    required this.onSeekToNextChapter,
    this.onSeekBackward,
    this.onSeekForward,
    required this.onSeek,
    required this.onSeekEnd,
    this.onScrubStart,
    this.onScrubEnd,
    required this.getReplayIcon,
    required this.getForwardIcon,
    this.onFocusActivity,
    this.onRequestPlayPauseFocus,
    this.onHideControls,
    this.trackControlsState = const TrackControlsState(),
    this.onBack,
    this.hasFirstFrame,
    this.thumbnailDataBuilder,
    this.liveChannelName,
    this.captureBuffer,
    this.isAtLiveEdge = true,
    this.liveEpochForPosition,
    this.onLiveSeek,
    this.onLiveSeekBy,
    this.onJumpToLive,
    this.onTvScanKey,
    required this.useDpadNavigation,
    this.serverId,
    this.showQueueTab = false,
    this.onQueueItemSelected,
    this.onCancelAutoHide,
    this.onStartAutoHide,
    this.onContentStripVisibilityChanged,
    this.chromeController,
    this.onSeekRequested,
    this.onSeekCompleted,
  });

  @override
  State<DesktopVideoControls> createState() => DesktopVideoControlsState();
}

class DesktopVideoControlsState extends State<DesktopVideoControls> {
  TrackControlsState get _trackControlsState => widget.trackControlsState;
  bool get _canControl => _trackControlsState.canControl;
  bool get _isLive => _trackControlsState.isLive;

  late final FocusNode _prevItemFocusNode;
  late final FocusNode _prevChapterFocusNode;
  late final FocusNode _skipBackFocusNode;
  late final FocusNode _playPauseFocusNode;
  late final FocusNode _skipForwardFocusNode;
  late final FocusNode _nextChapterFocusNode;
  late final FocusNode _nextItemFocusNode;
  late final FocusNode _goToLiveFocusNode;
  late final FocusNode _timelineFocusNode;

  late final FocusNode _volumeFocusNode;

  late final List<FocusNode> _trackControlFocusNodes;

  late final List<FocusNode> _buttonFocusNodes;
  late Stream<String?> _previousChapterLabelStream;
  late Stream<String?> _nextChapterLabelStream;

  LogicalKeyboardKey? _seekDirection; // Current direction being held
  int _seekRepeatCount = 0; // Consecutive key repeats for acceleration

  bool _showKeyRepeatThumbnail = false;
  Timer? _keyRepeatThumbnailTimer;
  late final DebouncedSeekAccumulator _timelineSeek;
  bool _cancelledPreviewOnBack = false;
  bool _committedPreviewOnSelect = false;
  static const _keyRepeatThumbnailTimeout = Duration(milliseconds: 400);

  /// Debounce before TV D-pad/FF/RW preview scrubbing commits a single seek
  /// to the player, avoiding flooding the native player with per-press seeks.
  static const tvScrubCommitDebounce = Duration(milliseconds: 600);

  bool get _isTvPreviewMode => PlatformDetector.isTV();

  bool _contentStripVisible = false;
  final GlobalKey<ContentStripState> _contentStripKey = GlobalKey<ContentStripState>();

  FocusNode? _lastFocusedButtonNode;

  bool get _hasStripContent {
    return widget.chapters.isNotEmpty || (widget.showQueueTab && widget.onQueueItemSelected != null);
  }

  @override
  void initState() {
    super.initState();
    _prevItemFocusNode = FocusNode(debugLabel: 'PrevItem');
    _prevChapterFocusNode = FocusNode(debugLabel: 'PrevChapter');
    _skipBackFocusNode = FocusNode(debugLabel: 'SkipBack');
    _playPauseFocusNode = FocusNode(debugLabel: 'PlayPause');
    _skipForwardFocusNode = FocusNode(debugLabel: 'SkipForward');
    _nextChapterFocusNode = FocusNode(debugLabel: 'NextChapter');
    _nextItemFocusNode = FocusNode(debugLabel: 'NextItem');
    _goToLiveFocusNode = FocusNode(debugLabel: 'GoToLive');
    _timelineFocusNode = FocusNode(debugLabel: 'Timeline');
    _volumeFocusNode = FocusNode(debugLabel: 'Volume');

    // Create focus nodes for track controls (up to 8 buttons)
    _trackControlFocusNodes = List.generate(8, (i) => FocusNode(debugLabel: 'TrackControl$i'));

    _buttonFocusNodes = [
      _prevItemFocusNode,
      _prevChapterFocusNode,
      _skipBackFocusNode,
      _playPauseFocusNode,
      _skipForwardFocusNode,
      _nextChapterFocusNode,
      _nextItemFocusNode,
      _goToLiveFocusNode,
    ];
    _bindChapterLabelStreams();
    widget.chromeController?.addListener(_onChromeControllerChanged);
    _timelineSeek = DebouncedSeekAccumulator(
      currentPosition: () => widget.player.state.position,
      duration: () => widget.player.state.duration,
      debounce: _isTvPreviewMode ? tvScrubCommitDebounce : const Duration(milliseconds: 800),
      seek: _commitTimelineSeek,
      playheadJumps: widget.player.streams.playheadJump,
      onChanged: () {
        if (mounted) setState(() {});
      },
      onBurstAbandoned: () {
        if (mounted && _showKeyRepeatThumbnail) {
          setState(() => _showKeyRepeatThumbnail = false);
        }
      },
    );
  }

  /// Drop a coalesced timeline burst that will never be committed, because what
  /// it was seeking through is being replaced.
  void abandonPendingSeek() {
    _timelineSeek.cancel();
    _resetSeekState();
  }

  void _commitTimelineSeek(Duration target) {
    if (_isTvPreviewMode) {
      appLogger.i('SeekPreview: committing seek to $target');
    }
    if (_showKeyRepeatThumbnail && mounted) {
      setState(() => _showKeyRepeatThumbnail = false);
    }
    widget.onSeekEnd(target);
  }

  /// Handle hardware FF/RW keys while the TV OSD is visible: focus the seek bar
  /// and scrub with preview-then-commit.
  KeyEventResult handleMediaSeekKey(KeyEvent event) {
    final direction = classifyMediaSeekKey(event.logicalKey);
    if (direction == null) return KeyEventResult.ignored;
    if (event.isActionable && !_timelineFocusNode.hasFocus && _timelineFocusNode.context != null) {
      _timelineFocusNode.requestFocus();
    }
    return _handleTimelineKeyEvent(_timelineFocusNode, event);
  }

  void _bindChapterLabelStreams() {
    if (widget.chapters.isEmpty) {
      _previousChapterLabelStream = const Stream<String?>.empty();
      _nextChapterLabelStream = const Stream<String?>.empty();
      return;
    }

    _previousChapterLabelStream = widget.player.streams.position.map(_getPreviousChapterLabel).distinct();
    _nextChapterLabelStream = widget.player.streams.position.map(_getNextChapterLabel).distinct();
  }

  @override
  void didUpdateWidget(DesktopVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player) || !identical(oldWidget.chapters, widget.chapters)) {
      _bindChapterLabelStreams();
    }
    if (oldWidget.player != widget.player) {
      _timelineSeek.attachPlayheadJumps(widget.player.streams.playheadJump);
    }
    if (oldWidget.chromeController != widget.chromeController) {
      oldWidget.chromeController?.removeListener(_onChromeControllerChanged);
      widget.chromeController?.addListener(_onChromeControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.chromeController?.removeListener(_onChromeControllerChanged);
    _keyRepeatThumbnailTimer?.cancel();
    _timelineSeek.dispose();
    _prevItemFocusNode.dispose();
    _prevChapterFocusNode.dispose();
    _skipBackFocusNode.dispose();
    _playPauseFocusNode.dispose();
    _skipForwardFocusNode.dispose();
    _nextChapterFocusNode.dispose();
    _nextItemFocusNode.dispose();
    _goToLiveFocusNode.dispose();
    _timelineFocusNode.dispose();
    _volumeFocusNode.dispose();
    for (final node in _trackControlFocusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _onChromeControllerChanged() {
    if (widget.chromeController?.contentStripVisible == false) {
      hideContentStrip();
    }
  }

  /// Move focus to the play/pause button.
  ///
  /// Raw mechanism: it does not decide whether focus *should* enter the chrome.
  /// A key that raises the chrome makes that decision with
  /// `eventRequestsFocusNavigation` before queueing a play/pause focus request
  /// on the chrome; internal hand-offs (the skip-marker button's
  /// ArrowDown, an item swap) are already inside a focus session.
  void requestPlayPauseFocus() {
    _playPauseFocusNode.requestFocus();
  }

  /// Hide content strip (called by parent when controls hide)
  void hideContentStrip() {
    if (_contentStripVisible) {
      setState(() {
        _contentStripVisible = false;
      });
      widget.onContentStripVisibilityChanged?.call(false);
    }
  }

  /// Open the chapter/queue strip (the TV remote's Down with the chrome
  /// hidden). A no-op when there is nothing to show.
  void openContentStrip() => _showContentStrip();

  /// Dismiss content strip and restore focus (called by parent on BACK key)
  void dismissContentStrip() {
    if (!_contentStripVisible) return;
    _onContentStripNavigateUp();
  }

  /// Handle left navigation from first track control - go to volume (or last button on TV)
  void navigateFromTrackToVolume() {
    if (PlatformDetector.isTV()) {
      // On TV (no volume), go to last mounted button
      for (int i = _buttonFocusNodes.length - 1; i >= 0; i--) {
        if (_buttonFocusNodes[i].context != null) {
          _buttonFocusNodes[i].requestFocus();
          widget.onFocusActivity?.call();
          return;
        }
      }
      _playPauseFocusNode.requestFocus(); // fallback
    } else {
      _volumeFocusNode.requestFocus();
    }
    widget.onFocusActivity?.call();
  }

  void _onFocusChange(bool hasFocus) {
    if (hasFocus) {
      widget.onFocusActivity?.call();
    }
  }

  void _onTimelineFocusChange(bool hasFocus) {
    if (hasFocus) {
      widget.onFocusActivity?.call();
    } else {
      // Reset progressive seek state when timeline loses focus
      _timelineSeek.flush();
      _resetSeekState();
    }
  }

  /// Track the last focused button node for returning from content strip
  void _onButtonRowFocusChange(bool hasFocus) {
    if (hasFocus) {
      widget.onFocusActivity?.call();
      // Find which button or track control has focus
      for (final node in _buttonFocusNodes) {
        if (node.hasFocus) {
          _lastFocusedButtonNode = node;
          return;
        }
      }
      for (final node in _trackControlFocusNodes) {
        if (node.hasFocus) {
          _lastFocusedButtonNode = node;
          return;
        }
      }
      if (_volumeFocusNode.hasFocus) {
        _lastFocusedButtonNode = _volumeFocusNode;
      }
    }
  }

  void _showContentStrip() {
    if (!widget.useDpadNavigation || !_hasStripContent) return;
    if (_contentStripVisible) {
      // Already visible - focus into it
      _contentStripKey.currentState?.requestInitialFocus();
      return;
    }

    setState(() {
      _contentStripVisible = true;
    });
    widget.onContentStripVisibilityChanged?.call(true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _contentStripKey.currentState?.requestInitialFocus();
    });
  }

  void _onContentStripNavigateUp() {
    // Hide content strip and show normal controls again
    setState(() {
      _contentStripVisible = false;
    });
    widget.onContentStripVisibilityChanged?.call(false);

    // Return focus to the last focused button (or play/pause as fallback)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _lastFocusedButtonNode;
      if (target != null && target.context != null) {
        target.requestFocus();
      } else {
        _playPauseFocusNode.requestFocus();
      }
      widget.onFocusActivity?.call();
    });
  }

  /// Handle directional navigation for bottom control row.
  ///
  /// Returns [KeyEventResult.handled] if the key was processed,
  /// [KeyEventResult.ignored] otherwise.
  /// UP always navigates to timeline.
  KeyEventResult _handleDirectionalNavigation(KeyEvent event, {FocusNode? leftTarget, FocusNode? rightTarget}) {
    if (!event.isActionable) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.arrowLeft) {
      leftTarget?.requestFocus();
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowRight) {
      rightTarget?.requestFocus();
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp) {
      _timelineFocusNode.requestFocus();
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown) {
      if (widget.useDpadNavigation && _hasStripContent) {
        _showContentStrip();
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  /// Handle key events for horizontal button navigation
  KeyEventResult _handleButtonKeyEvent(FocusNode _, KeyEvent event, int index) {
    // Find nearest mounted left neighbor
    FocusNode? leftTarget;
    for (int i = index - 1; i >= 0; i--) {
      if (_buttonFocusNodes[i].context != null) {
        leftTarget = _buttonFocusNodes[i];
        break;
      }
    }

    // Find nearest mounted right neighbor, falling through to volume/track controls
    FocusNode? rightTarget;
    for (int i = index + 1; i < _buttonFocusNodes.length; i++) {
      if (_buttonFocusNodes[i].context != null) {
        rightTarget = _buttonFocusNodes[i];
        break;
      }
    }
    rightTarget ??= PlatformDetector.isTV()
        ? (_trackControlFocusNodes.isNotEmpty ? _trackControlFocusNodes.first : null)
        : _volumeFocusNode;

    return _handleDirectionalNavigation(event, leftTarget: leftTarget, rightTarget: rightTarget);
  }

  /// Handle key events for volume control navigation
  KeyEventResult _handleVolumeKeyEvent(FocusNode _, KeyEvent event) {
    return _handleDirectionalNavigation(
      event,
      leftTarget: _nextItemFocusNode,
      rightTarget: _trackControlFocusNodes.isNotEmpty ? _trackControlFocusNodes.first : null,
    );
  }

  void _resetSeekState() {
    _seekDirection = null;
    _seekRepeatCount = 0;
    _keyRepeatThumbnailTimer?.cancel();
    _keyRepeatThumbnailTimer = null;
    if (_showKeyRepeatThumbnail) {
      setState(() => _showKeyRepeatThumbnail = false);
    }
  }

  /// Show the timeline preview thumbnail during sustained key-repeat seeking.
  /// Arms a short timer that hides the thumbnail once repeats stop.
  void _triggerKeyRepeatThumbnail() {
    if (!_showKeyRepeatThumbnail) {
      setState(() => _showKeyRepeatThumbnail = true);
    }
    _keyRepeatThumbnailTimer?.cancel();
    _keyRepeatThumbnailTimer = Timer(_keyRepeatThumbnailTimeout, () {
      if (!mounted) return;
      setState(() => _showKeyRepeatThumbnail = false);
    });
  }

  /// Handle key events for timeline navigation
  KeyEventResult _handleTimelineKeyEvent(FocusNode _, KeyEvent event) {
    if (widget.onTvScanKey?.call(event) ?? false) return KeyEventResult.handled;
    final key = event.logicalKey;
    final mediaSeekDirection = _isTvPreviewMode ? classifyMediaSeekKey(key) : null;
    final isLeftOrRight = key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight;
    final isSeekKey = isLeftOrRight || mediaSeekDirection != null;

    // Handle key release: on desktop, commit immediately on release; on TV,
    // use preview-then-commit so repeated taps move the preview thumbnail and
    // commit once after the 600ms pause (or immediately on OK).
    if (event is KeyUpEvent) {
      if (_cancelledPreviewOnBack && key.isBackKey) {
        _cancelledPreviewOnBack = false;
        return KeyEventResult.handled;
      }
      if (_committedPreviewOnSelect && key.isSelectKey) {
        _committedPreviewOnSelect = false;
        return KeyEventResult.handled;
      }
      if (isSeekKey) {
        if (_isTvPreviewMode) {
          _seekDirection = null;
          _seekRepeatCount = 0;
        } else {
          _timelineSeek.flush();
          _resetSeekState();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (!event.isActionable) {
      return KeyEventResult.ignored;
    }

    // TV preview-then-commit: Back cancels the pending preview without seeking.
    if (_isTvPreviewMode && key.isBackKey && _timelineSeek.hasUncommittedSeek) {
      if (event is KeyDownEvent) {
        BackKeyCoordinator.markHandled();
        _cancelledPreviewOnBack = true;
        appLogger.i('SeekPreview: cancelled preview at ${_timelineSeek.pendingPosition}');
        _timelineSeek.cancel();
        _resetSeekState();
      }
      return KeyEventResult.handled;
    }

    // TV preview-then-commit: OK commits the pending preview immediately.
    if (_isTvPreviewMode && key.isSelectKey && _timelineSeek.hasUncommittedSeek) {
      if (event is KeyDownEvent) {
        _committedPreviewOnSelect = true;
        appLogger.i('SeekPreview: immediate commit via OK at ${_timelineSeek.pendingPosition}');
        _timelineSeek.flush();
        _resetSeekState();
        widget.onFocusActivity?.call();
      }
      return KeyEventResult.handled;
    }

    final duration = widget.player.state.duration;

    // UP arrow - hide controls and reset seek state
    if (key == LogicalKeyboardKey.arrowUp) {
      _timelineSeek.flush();
      _resetSeekState();
      widget.onHideControls?.call();
      return KeyEventResult.handled;
    }

    // DOWN arrow - move focus to play/pause button and reset seek state
    if (key == LogicalKeyboardKey.arrowDown) {
      _timelineSeek.flush();
      _resetSeekState();
      _playPauseFocusNode.requestFocus();
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    // LEFT/RIGHT (and FF/RW on TV) for smooth scrubbing with progressive acceleration
    if (isSeekKey) {
      // Ignore seeking if user cannot control
      if (!_canControl) return KeyEventResult.handled;

      final isForward = mediaSeekDirection != null
          ? mediaSeekDirection == MediaSeekDirection.forward
          : key == LogicalKeyboardKey.arrowRight;

      // Track direction change - reset if direction changes
      if (_seekDirection != key) {
        _seekDirection = key;
        _seekRepeatCount = 0;
      }
      if (event is KeyRepeatEvent) {
        _seekRepeatCount++;
        if (!_isTvPreviewMode) {
          _triggerKeyRepeatThumbnail();
        }
      }

      final effectiveMultiplier = event is KeyRepeatEvent ? steppedSeekMultiplier(_seekRepeatCount) : 1.0;

      // Live TV: relative epoch-based seeking via the parent accumulator, which
      // coalesces a rapid/held burst into one transcode re-open (#1253). The
      // acceleration multiplier still grows the per-press step; the accumulator
      // sums them.
      if (_isLive && widget.onLiveSeekBy != null) {
        final stepSeconds = (widget.seekTimeSmall * effectiveMultiplier).clamp(1, 300).round();
        widget.onLiveSeekBy!(isForward ? stepSeconds : -stepSeconds);
        widget.onFocusActivity?.call();
        return KeyEventResult.handled;
      }

      if (duration.inMilliseconds <= 0) return KeyEventResult.handled;

      final baseStepMs = widget.seekTimeSmall * 1000;
      final stepMs = (baseStepMs * effectiveMultiplier).clamp(500, 120_000).toInt();
      final step = Duration(milliseconds: stepMs);

      _timelineSeek.seekBy(isForward ? step : -step);

      if (_isTvPreviewMode && _timelineSeek.hasUncommittedSeek) {
        _keyRepeatThumbnailTimer?.cancel();
        _keyRepeatThumbnailTimer = null;
        if (!_showKeyRepeatThumbnail) {
          appLogger.i(
            'SeekPreview: showing preview at ${_timelineSeek.pendingPosition} '
            'hasThumb=${widget.thumbnailDataBuilder != null}',
          );
          setState(() => _showKeyRepeatThumbnail = true);
        }
      }

      // Move only the preview while the key is held; commit a single seek once
      // the burst pauses (debounce) or the key is released (or OK on TV). Firing
      // a real seek per press/repeat floods a direct/progressive stream with
      // overlapping range requests and wedges low-power devices (e.g. Fire TV
      // Stick, Tizen videohole) in BUFFERING.
      widget.onFocusActivity?.call();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Top bar with back button and title (always visible)
        _buildTopBar(context),
        FirstFrameGuard(
          hasFirstFrame: widget.hasFirstFrame,
          placeholder: const Expanded(child: SizedBox.shrink()),
          builder: (context) => Expanded(
            child: Column(
              children: [
                const Spacer(),
                // When content strip is visible, hide the normal controls (like mobile)
                if (!_contentStripVisible)
                  _absorbMissedClicks(
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _buildBottomControlsContent(context, hasFrame: true),
                        // Down arrow hint when strip content is available
                        if (widget.useDpadNavigation && _hasStripContent)
                          const ContentStripHint(Symbols.keyboard_arrow_down_rounded),
                      ],
                    ),
                  ),
                // Content strip (TV/dpad only) — replaces normal controls
                if (_contentStripVisible && widget.useDpadNavigation)
                  _absorbMissedClicks(
                    ContentStripPanel(
                      padding: const EdgeInsets.only(left: 8, right: 8, bottom: 8, top: 32),
                      chevron: Symbols.keyboard_arrow_up_rounded,
                      child: ContentStrip(
                        key: _contentStripKey,
                        player: widget.player,
                        chapters: widget.chapters,
                        serverId: widget.serverId,
                        canControl: _canControl,
                        showQueueTab: widget.showQueueTab,
                        onQueueItemSelected: widget.onQueueItemSelected,
                        onSeekRequested: widget.onSeekRequested,
                        onSeekCompleted: widget.onSeekCompleted,
                        useFocusNavigation: true,
                        onNavigateUp: _onContentStripNavigateUp,
                        onFocusActivity: widget.onFocusActivity,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// A bar is chrome, not video. The controls overlay behind it treats every
  /// tap no control claims as a click on the video — play/pause, fullscreen on
  /// a double click, or hiding the chrome — so a click that misses a button or
  /// the seek bar by a few pixels would act on playback (#2578). This claims
  /// those taps without acting on them; the bar's own controls sit deeper in
  /// the hit-test path and still win the gesture arena.
  Widget _absorbMissedClicks(Widget bar) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    // ignore: no-empty-block - claims taps that miss every control in the bar
    onTap: () {},
    child: bar,
  );

  Widget _buildTopBar(BuildContext _) {
    // Use global fullscreen state for padding
    return ListenableBuilder(
      listenable: FullscreenStateManager(),
      builder: (context, _) {
        // On macOS the traffic lights need clearing in normal mode; they auto-hide in fullscreen.
        final leftPadding = Platform.isMacOS ? DesktopWindowPadding.macOSLeftCurrent : 0.0;

        return _buildTopBarContent(context, leftPadding);
      },
    );
  }

  Widget _buildTopBarContent(BuildContext _, double leftPadding) {
    final topBar = Padding(
      padding: .only(left: leftPadding, right: 16),
      child: Row(
        children: [
          Expanded(
            child: VideoControlsHeader(
              metadata: widget.metadata,
              style: Platform.isMacOS || InterfaceStyle.of(context).isPlezy3
                  ? VideoHeaderStyle.singleLine
                  : VideoHeaderStyle.multiLine,
              onBack: widget.onBack,
              onCancelAutoHide: widget.onCancelAutoHide,
              onStartAutoHide: widget.onStartAutoHide,
            ),
          ),
          if (_isLive && (widget.captureBuffer == null || widget.isAtLiveEdge)) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: const BoxDecoration(color: Colors.red, borderRadius: BorderRadius.all(Radius.circular(4))),
              child: Text(
                t.liveTv.live,
                style: const TextStyle(color: Colors.white, fontWeight: .bold, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );

    return DesktopAppBarHelper.wrapWithGestureDetector(_absorbMissedClicks(topBar), opaque: true);
  }

  Widget _buildBottomControlsContent(BuildContext _, {required bool hasFrame}) {
    if (InterfaceStyle.of(context).isPlezy3) return _buildPlezy3BottomControls(hasFrame: hasFrame);
    final canInteract = _canControl && hasFrame;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        children: [
          if (_isLive && widget.captureBuffer != null) ...[
            LiveTimelineBar(
              player: widget.player,
              captureBuffer: widget.captureBuffer!,
              epochForPosition: widget.liveEpochForPosition!,
              isAtLiveEdge: widget.isAtLiveEdge,
              onSeekEnd: widget.onLiveSeek,
              horizontalLayout: true,
              focusNode: _timelineFocusNode,
              onKeyEvent: _handleTimelineKeyEvent,
              onFocusChange: _onTimelineFocusChange,
              enabled: canInteract,
            ),
          ] else if (!_isLive) ...[
            VideoTimelineBar(
              player: widget.player,
              chapters: widget.chapters,
              chaptersLoaded: widget.chaptersLoaded,
              showChapterMarkersOnTimeline: widget.showChapterMarkersOnTimeline,
              onSeek: widget.onSeek,
              onSeekEnd: widget.onSeekEnd,
              onScrubStart: widget.onScrubStart,
              onScrubEnd: widget.onScrubEnd,
              horizontalLayout: true,
              focusNode: _timelineFocusNode,
              onKeyEvent: _handleTimelineKeyEvent,
              onFocusChange: _onTimelineFocusChange,
              enabled: canInteract,
              thumbnailDataBuilder: widget.thumbnailDataBuilder,
              showKeyRepeatThumbnail: _showKeyRepeatThumbnail,
              previewPosition: _timelineSeek.pendingPosition,
            ),
          ],
          Focus(
            onFocusChange: _onButtonRowFocusChange,
            skipTraversal: true,
            child: Row(
              children: [
                if (!_isLive) ...[
                  Opacity(
                    opacity: _canControl ? 1.0 : 0.5,
                    child: _buildFocusableButton(
                      focusNode: _prevItemFocusNode,
                      index: 0,
                      icon: Symbols.skip_previous_rounded,
                      color: widget.onPrevious != null && _canControl ? Colors.white : Colors.white54,
                      onPressed: _canControl ? widget.onPrevious : null,
                      semanticLabel: t.videoControls.previousButton,
                    ),
                  ),
                  // Previous chapter
                  StreamBuilder<String?>(
                    stream: _previousChapterLabelStream,
                    initialData: _getPreviousChapterLabel(widget.player.state.position),
                    builder: (context, prevLabelSnapshot) {
                      return Opacity(
                        opacity: _canControl ? 1.0 : 0.5,
                        child: _buildFocusableButton(
                          focusNode: _prevChapterFocusNode,
                          index: 1,
                          icon: Symbols.fast_rewind_rounded,
                          color: widget.chapters.isNotEmpty && _canControl ? Colors.white : Colors.white54,
                          onPressed: _canControl && widget.chapters.isNotEmpty ? widget.onSeekToPreviousChapter : null,
                          semanticLabel: t.videoControls.previousChapterButton,
                          tooltip: prevLabelSnapshot.data,
                        ),
                      );
                    },
                  ),
                ],
                if (!_isLive || widget.captureBuffer != null) ...[
                  // Skip backward
                  Opacity(
                    opacity: _canControl ? 1.0 : 0.5,
                    child: _buildFocusableButton(
                      focusNode: _skipBackFocusNode,
                      index: 2,
                      icon: widget.getReplayIcon(widget.seekTimeSmall),
                      onPressed: _canControl ? widget.onSeekBackward : null,
                      semanticLabel: t.videoControls.seekBackwardButton(seconds: widget.seekTimeSmall),
                    ),
                  ),
                ],
                // Play/Pause
                Opacity(
                  opacity: _canControl ? 1.0 : 0.5,
                  child: PlayPauseStreamBuilder(
                    player: widget.player,
                    builder: (context, isPlaying) {
                      return _buildFocusableButton(
                        focusNode: _playPauseFocusNode,
                        index: 3,
                        icon: isPlaying ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
                        iconSize: 32,
                        onPressed: _canControl ? widget.onPlayPause : null,
                        semanticLabel: isPlaying ? t.videoControls.pauseButton : t.videoControls.playButton,
                      );
                    },
                  ),
                ),
                if (!_isLive || widget.captureBuffer != null) ...[
                  // Skip forward
                  Opacity(
                    opacity: _canControl ? 1.0 : 0.5,
                    child: _buildFocusableButton(
                      focusNode: _skipForwardFocusNode,
                      index: 4,
                      icon: widget.getForwardIcon(widget.seekTimeSmall),
                      onPressed: _canControl ? widget.onSeekForward : null,
                      semanticLabel: t.videoControls.seekForwardButton(seconds: widget.seekTimeSmall),
                    ),
                  ),
                ],
                if (!_isLive) ...[
                  // Next chapter
                  StreamBuilder<String?>(
                    stream: _nextChapterLabelStream,
                    initialData: _getNextChapterLabel(widget.player.state.position),
                    builder: (context, nextLabelSnapshot) {
                      return Opacity(
                        opacity: _canControl ? 1.0 : 0.5,
                        child: _buildFocusableButton(
                          focusNode: _nextChapterFocusNode,
                          index: 5,
                          icon: Symbols.fast_forward_rounded,
                          color: widget.chapters.isNotEmpty && _canControl ? Colors.white : Colors.white54,
                          onPressed: _canControl && widget.chapters.isNotEmpty ? widget.onSeekToNextChapter : null,
                          semanticLabel: t.videoControls.nextChapterButton,
                          tooltip: nextLabelSnapshot.data,
                        ),
                      );
                    },
                  ),
                  // Next item
                  Opacity(
                    opacity: _canControl ? 1.0 : 0.5,
                    child: _buildFocusableButton(
                      focusNode: _nextItemFocusNode,
                      index: 6,
                      icon: Symbols.skip_next_rounded,
                      color: widget.onNext != null && _canControl ? Colors.white : Colors.white54,
                      onPressed: _canControl ? widget.onNext : null,
                      semanticLabel: t.videoControls.nextButton,
                    ),
                  ),
                ],
                // Live TV: Go to Live, only while time-shifted behind the live
                // edge. A labelled pill, since no glyph names this action and
                // a tooltip never shows under D-pad focus. It takes the slot
                // VOD gives the finish time, so a long translation ellipsizes
                // instead of overflowing the row.
                // VOD: finish time, faded when too narrow.
                if (_isLive)
                  Expanded(
                    child: widget.captureBuffer != null && !widget.isAtLiveEdge && widget.onJumpToLive != null
                        ? Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: _buildFocusableButton(
                              focusNode: _goToLiveFocusNode,
                              index: 7,
                              icon: Symbols.fiber_manual_record_rounded,
                              iconSize: 12,
                              label: t.liveTv.goToLive,
                              onPressed: _canControl ? widget.onJumpToLive : null,
                              semanticLabel: t.liveTv.goToLive,
                            ),
                          )
                        : const SizedBox.shrink(),
                  )
                else
                  Expanded(
                    child: FinishTimeBuilder(
                      player: widget.player,
                      builder: (context, finishTime) {
                        if (finishTime == null) return const SizedBox.shrink();

                        final text = t.videoControls.endsAt(
                          time: formatClockTime(finishTime, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context)),
                        );
                        const style = TextStyle(color: Colors.white70, fontSize: 13);

                        return Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(text, style: style, maxLines: 1, softWrap: false, overflow: .fade),
                        );
                      },
                    ),
                  ),
                // Volume control (hidden on TV — hardware handles volume)
                if (!PlatformDetector.isTV()) ...[
                  VolumeControl(
                    volumeController: widget.volumeController,
                    focusNode: _volumeFocusNode,
                    onKeyEvent: _handleVolumeKeyEvent,
                    onFocusChange: _onFocusChange,
                    onFocusActivity: widget.onFocusActivity,
                  ),
                  const SizedBox(width: 16),
                ],
                // Audio track, subtitle, and chapter controls
                TrackChapterControls(
                  player: widget.player,
                  chapters: widget.chapters,
                  chaptersLoaded: widget.chaptersLoaded,
                  trackControlsState: _trackControlsState,
                  onSeekRequested: widget.onSeekRequested,
                  onSeekCompleted: widget.onSeekCompleted,
                  focusNodes: _trackControlFocusNodes,
                  onFocusChange: _onFocusChange,
                  onNavigateLeft: navigateFromTrackToVolume,
                  onNavigateUp: () {
                    _timelineFocusNode.requestFocus();
                    widget.onFocusActivity?.call();
                  },
                  onNavigateDown: () {
                    if (widget.useDpadNavigation && _hasStripContent) {
                      _showContentStrip();
                    }
                  },
                  hideChaptersAndQueue: widget.useDpadNavigation && _hasStripContent,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Plezy 3 skin: the same controls (focus nodes, key handlers, callbacks)
  /// laid out as the 3.0 overlay — thin seek bar with "-remaining · total",
  /// centred transport around a large white play disc, and the track,
  /// subtitle and settings buttons on the right (which also carry the
  /// chapter/queue/More sheets).
  Widget _buildPlezy3BottomControls({required bool hasFrame}) {
    final canInteract = _canControl && hasFrame;
    double opacity() => _canControl ? 1.0 : 0.5;
    Widget? seekBar;
    if (_isLive && widget.captureBuffer != null) {
      seekBar = LiveTimelineBar(
        player: widget.player,
        captureBuffer: widget.captureBuffer!,
        epochForPosition: widget.liveEpochForPosition!,
        isAtLiveEdge: widget.isAtLiveEdge,
        onSeekEnd: widget.onLiveSeek,
        horizontalLayout: true,
        focusNode: _timelineFocusNode,
        onKeyEvent: _handleTimelineKeyEvent,
        onFocusChange: _onFocusChange,
        enabled: canInteract,
      );
    } else if (!_isLive) {
      seekBar = StreamBuilder<Duration>(
        stream: widget.player.streams.position,
        initialData: widget.player.state.position,
        builder: (context, positionSnapshot) => StreamBuilder<Duration>(
          stream: widget.player.streams.duration,
          initialData: widget.player.state.duration,
          builder: (context, durationSnapshot) {
            final duration = durationSnapshot.data ?? Duration.zero;
            final pending = _timelineSeek.pendingPosition;
            final position = pending == null
                ? positionSnapshot.data ?? Duration.zero
                : VideoTimelineBar.clampDuration(pending, duration);
            return Plezy3SeekBar(
              position: position,
              duration: duration,
              slider: TimelineSlider(
                position: position,
                duration: duration,
                bufferRanges: widget.player.state.bufferRanges,
                chapters: widget.chapters,
                chaptersLoaded: widget.chaptersLoaded,
                showChapterMarkersOnTimeline: widget.showChapterMarkersOnTimeline,
                onSeek: widget.onSeek,
                onSeekEnd: widget.onSeekEnd,
                onScrubStart: widget.onScrubStart,
                onScrubEnd: widget.onScrubEnd,
                focusNode: _timelineFocusNode,
                onKeyEvent: _handleTimelineKeyEvent,
                onFocusChange: _onFocusChange,
                enabled: canInteract,
                thumbnailDataBuilder: widget.thumbnailDataBuilder,
                showKeyRepeatThumbnail: _showKeyRepeatThumbnail,
              ),
            );
          },
        ),
      );
    }

    Widget button(
      int index,
      FocusNode node,
      IconData icon,
      VoidCallback? onPressed,
      String label, {
      bool enabled = true,
    }) => Opacity(
      opacity: opacity(),
      child: _buildFocusableButton(
        focusNode: node,
        index: index,
        icon: icon,
        iconSize: 30,
        color: enabled && _canControl ? Colors.white : Colors.white54,
        onPressed: _canControl && enabled ? onPressed : null,
        semanticLabel: label,
      ),
    );

    final hasChapters = widget.chapters.isNotEmpty;
    final canSkip = !_isLive || widget.captureBuffer != null;
    return Focus(
      onFocusChange: _onButtonRowFocusChange,
      skipTraversal: true,
      child: _plezy3Scaled(
        Plezy3PlayerBottomBar(
          seekBar: seekBar,
          leading: [
            if (!_isLive) ...[
              button(
                0,
                _prevItemFocusNode,
                Symbols.skip_previous_rounded,
                widget.onPrevious,
                t.videoControls.previousButton,
                enabled: widget.onPrevious != null,
              ),
              button(
                1,
                _prevChapterFocusNode,
                Symbols.fast_rewind_rounded,
                widget.onSeekToPreviousChapter,
                t.videoControls.previousChapterButton,
                enabled: hasChapters,
              ),
            ],
            if (canSkip)
              button(
                2,
                _skipBackFocusNode,
                widget.getReplayIcon(widget.seekTimeSmall),
                widget.onSeekBackward,
                t.videoControls.seekBackwardButton(seconds: widget.seekTimeSmall),
              ),
          ],
          playButton: Opacity(
            opacity: opacity(),
            child: PlayPauseStreamBuilder(
              player: widget.player,
              builder: (context, isPlaying) => Plezy3PlayPauseButton(
                isPlaying: isPlaying,
                semanticLabel: isPlaying ? t.videoControls.pauseButton : t.videoControls.playButton,
                focusNode: _playPauseFocusNode,
                onKeyEvent: (node, event) => _handleButtonKeyEvent(node, event, 3),
                onFocusChange: _onFocusChange,
                onPressed: _canControl ? widget.onPlayPause : null,
              ),
            ),
          ),
          trailing: [
            if (canSkip)
              button(
                4,
                _skipForwardFocusNode,
                widget.getForwardIcon(widget.seekTimeSmall),
                widget.onSeekForward,
                t.videoControls.seekForwardButton(seconds: widget.seekTimeSmall),
              ),
            if (!_isLive) ...[
              button(
                5,
                _nextChapterFocusNode,
                Symbols.fast_forward_rounded,
                widget.onSeekToNextChapter,
                t.videoControls.nextChapterButton,
                enabled: hasChapters,
              ),
              button(
                6,
                _nextItemFocusNode,
                Symbols.skip_next_rounded,
                widget.onNext,
                t.videoControls.nextButton,
                enabled: widget.onNext != null,
              ),
            ],
          ],
          rightControls: TrackChapterControls(
            player: widget.player,
            chapters: widget.chapters,
            chaptersLoaded: widget.chaptersLoaded,
            trackControlsState: _trackControlsState,
            onSeekRequested: widget.onSeekRequested,
            onSeekCompleted: widget.onSeekCompleted,
            focusNodes: _trackControlFocusNodes,
            onFocusChange: _onFocusChange,
            onNavigateLeft: navigateFromTrackToVolume,
            onNavigateUp: () {
              _timelineFocusNode.requestFocus();
              widget.onFocusActivity?.call();
            },
            onNavigateDown: () {
              if (widget.useDpadNavigation && _hasStripContent) {
                _showContentStrip();
              }
            },
            hideChaptersAndQueue: widget.useDpadNavigation && _hasStripContent,
          ),
          footer: _isLive && widget.captureBuffer != null && !widget.isAtLiveEdge && widget.onJumpToLive != null
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _buildFocusableButton(
                    focusNode: _goToLiveFocusNode,
                    index: 7,
                    icon: Symbols.fiber_manual_record_rounded,
                    iconSize: 12,
                    label: t.liveTv.goToLive,
                    onPressed: _canControl ? widget.onJumpToLive : null,
                    semanticLabel: t.liveTv.goToLive,
                  ),
                )
              : null,
        ),
      ),
    );
  }

  /// The skin's bottom bar is drawn on its 1920-wide design canvas.
  Widget _plezy3Scaled(Widget bar) => Plezy3Scale(child: bar);

  /// Returns the label of the next chapter the user would seek to, or null.
  String? _getNextChapterLabel(Duration position) {
    final index = MediaChapter.seekTargetIndex(position, widget.chapters, forward: true);
    return index == null ? null : widget.chapters[index].label;
  }

  /// Returns the label of the previous chapter the user would seek to, or null.
  String? _getPreviousChapterLabel(Duration position) {
    final index = MediaChapter.seekTargetIndex(position, widget.chapters, forward: false);
    return index == null ? null : widget.chapters[index].label;
  }

  Widget _buildFocusableButton({
    required FocusNode focusNode,
    required int index,
    required IconData icon,
    required VoidCallback? onPressed,
    required String semanticLabel,
    Color color = Colors.white,
    double iconSize = 24,
    String? tooltip,
    String? label,
  }) {
    return VideoControlButton(
      icon: icon,
      iconSize: iconSize,
      color: color,
      tooltip: tooltip,
      label: label,
      semanticLabel: semanticLabel,
      focusNode: focusNode,
      onKeyEvent: (node, event) => _handleButtonKeyEvent(node, event, index),
      onFocusChange: _onFocusChange,
      onPressed: onPressed,
    );
  }
}
