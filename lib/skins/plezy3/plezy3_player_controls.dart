import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import 'plezy3_theme.dart';

/// Plezy 3's thin seek bar: elapsed time on the left, "-remaining · total"
/// on the right, and a slim white track with a round thumb. [slider] is the
/// player's own timeline slider (seeking, chapters, thumbnails), restyled.
class Plezy3SeekBar extends StatelessWidget {
  const Plezy3SeekBar({super.key, required this.position, required this.duration, required this.slider});

  final Duration position;
  final Duration duration;
  final Widget slider;

  static const _timeStyle = TextStyle(
    color: Colors.white,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// "-3:05 · 23:56".
  static String remainingLabel(Duration position, Duration duration) {
    final remaining = duration - position;
    return t.plezy3.remainingOfTotal(
      remaining: formatDurationTimestamp(remaining.isNegative ? Duration.zero : remaining),
      total: formatDurationTimestamp(duration),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SliderTheme.of(context).copyWith(
      trackHeight: 5,
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white.withValues(alpha: 0.28),
      secondaryActiveTrackColor: Colors.white.withValues(alpha: 0.45),
      thumbColor: Colors.white,
      overlayColor: Colors.white.withValues(alpha: 0.16),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11),
      trackShape: const RoundedRectSliderTrackShape(),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(data: theme, child: slider),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Text(formatDurationTimestamp(position), style: _timeStyle),
              const Spacer(),
              Text(remainingLabel(position, duration), style: _timeStyle),
            ],
          ),
        ),
      ],
    );
  }
}

/// The big white play/pause disc at the centre of the transport row. Keeps
/// the player's focus node and key handler so D-pad behaviour is unchanged.
class Plezy3PlayPauseButton extends StatefulWidget {
  const Plezy3PlayPauseButton({
    super.key,
    required this.isPlaying,
    required this.semanticLabel,
    this.onPressed,
    this.focusNode,
    this.onKeyEvent,
    this.onFocusChange,
    this.size = 96,
  });

  final bool isPlaying;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final FocusOnKeyEventCallback? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;
  final double size;

  @override
  State<Plezy3PlayPauseButton> createState() => _Plezy3PlayPauseButtonState();
}

class _Plezy3PlayPauseButtonState extends State<Plezy3PlayPauseButton> {
  bool _focused = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final handled = widget.onKeyEvent?.call(node, event) ?? KeyEventResult.ignored;
    if (handled != KeyEventResult.ignored) return handled;
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter ||
            event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
      widget.onPressed?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      onTap: widget.onPressed,
      child: Focus(
        focusNode: widget.focusNode,
        onKeyEvent: _onKey,
        onFocusChange: (focused) {
          setState(() => _focused = focused);
          widget.onFocusChange?.call(focused);
        },
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: _focused ? 1.08 : 1,
            duration: const Duration(milliseconds: 120),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: _focused ? const [BoxShadow(color: Color(0x80FFFFFF), blurRadius: 22)] : const [],
              ),
              child: Center(
                child: AppIcon(
                  widget.isPlaying ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
                  fill: 1,
                  size: size * 0.5,
                  color: Plezy3Colors.onWhite,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom of the Plezy 3 player overlay: the seek bar, then the transport
/// centred under it (previous · back 10 s · play/pause · forward 10 s · next)
/// with the subtitle/audio/settings buttons on the right, over a black fade.
class Plezy3PlayerBottomBar extends StatelessWidget {
  const Plezy3PlayerBottomBar({
    super.key,
    required this.seekBar,
    required this.leading,
    required this.playButton,
    required this.trailing,
    required this.rightControls,
    this.footer,
  });

  final Widget? seekBar;
  final List<Widget> leading;
  final Widget playButton;
  final List<Widget> trailing;
  final Widget rightControls;

  /// Optional extra line under the transport (the Live TV "Go to live" pill).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xCC000000), Color(0xF2000000)],
          stops: [0.0, 0.35, 1.0],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(56, 40, 56, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?seekBar,
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(child: SizedBox.shrink()),
                ...leading,
                const SizedBox(width: 18),
                playButton,
                const SizedBox(width: 18),
                ...trailing,
                Expanded(
                  child: Align(alignment: AlignmentDirectional.centerEnd, child: rightControls),
                ),
              ],
            ),
            ?footer,
          ],
        ),
      ),
    );
  }
}
