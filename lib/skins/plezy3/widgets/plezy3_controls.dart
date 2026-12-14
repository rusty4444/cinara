import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../widgets/app_icon.dart';
import '../plezy3_theme.dart';
import 'plezy3_focusable.dart';

/// Thin rounded progress bar: translucent white track, solid white fill.
class Plezy3ProgressBar extends StatelessWidget {
  const Plezy3ProgressBar({super.key, required this.value, this.height = 5});

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Plezy3Colors.progressTrack),
            FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: clamped,
              child: const ColoredBox(color: Plezy3Colors.progressFill),
            ),
          ],
        ),
      ),
    );
  }
}

/// Section heading ("Continue Watching", "Recently Added in Movies").
class Plezy3SectionHeader extends StatelessWidget {
  const Plezy3SectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: Plezy3Colors.text,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        height: 1.15,
      ),
    );
  }
}

/// Dark pill with an optional leading icon and trailing chevron. Focus turns
/// it white with dark content, as on the 3.0 TV home and library bars.
class Plezy3Pill extends StatelessWidget {
  const Plezy3Pill({
    super.key,
    required this.label,
    this.icon,
    this.onSelect,
    this.focusNode,
    this.dropdown = false,
    this.selected = false,
    this.height = Plezy3Metrics.pillHeight,
    this.onLeftEdge,
    this.onUpEdge,
    this.onDownEdge,
    this.autofocus = false,
    this.edgeFirst = const {},
    this.scrollAlignment = 0.5,
  });

  final String label;
  final Set<TraversalDirection> edgeFirst;
  final double? scrollAlignment;
  final IconData? icon;
  final VoidCallback? onSelect;
  final FocusNode? focusNode;
  final bool dropdown;

  /// Filled lighter grey while not focused (the active season chip).
  final bool selected;
  final double height;
  final VoidCallback? onLeftEdge;
  final VoidCallback? onUpEdge;
  final VoidCallback? onDownEdge;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Plezy3Focusable(
      focusNode: focusNode,
      autofocus: autofocus,
      onSelect: onSelect,
      onLeftEdge: onLeftEdge,
      onUpEdge: onUpEdge,
      onDownEdge: onDownEdge,
      edgeFirst: edgeFirst,
      scrollAlignment: scrollAlignment,
      semanticLabel: label,
      builder: (context, focused) {
        final fg = focused ? Plezy3Colors.onWhite : Plezy3Colors.text;
        final bg = focused
            ? Plezy3Colors.pillFocused
            : selected
            ? const Color(0xFF3A3A3A)
            : Plezy3Colors.pill;
        final fontSize = height * 0.32;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: height,
          padding: EdgeInsets.symmetric(horizontal: height * 0.42),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(height)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                AppIcon(icon!, fill: 1, size: height * 0.42, color: fg),
                SizedBox(width: height * 0.18),
              ],
              Text(
                label,
                maxLines: 1,
                style: TextStyle(color: fg, fontSize: fontSize, fontWeight: FontWeight.w600),
              ),
              if (dropdown) ...[
                SizedBox(width: height * 0.1),
                AppIcon(Symbols.keyboard_arrow_down_rounded, size: height * 0.4, color: fg),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Round translucent icon button (Shuffle, Download, Watched, More).
class Plezy3RoundIconButton extends StatelessWidget {
  const Plezy3RoundIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onSelect,
    this.focusNode,
    this.size = 72,
    this.onLeftEdge,
    this.onUpEdge,
    this.onDownEdge,
    this.fill = 0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onSelect;
  final FocusNode? focusNode;
  final double size;
  final VoidCallback? onLeftEdge;
  final VoidCallback? onUpEdge;
  final VoidCallback? onDownEdge;
  final double fill;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Plezy3Focusable(
        focusNode: focusNode,
        onSelect: onSelect,
        onLeftEdge: onLeftEdge,
        onUpEdge: onUpEdge,
        onDownEdge: onDownEdge,
        scrollAlignment: null,
        semanticLabel: tooltip,
        builder: (context, focused) => AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: focused ? Plezy3Colors.pillFocused : Plezy3Colors.iconButton,
          ),
          child: Center(
            child: AppIcon(
              icon,
              fill: fill,
              size: size * 0.42,
              color: onSelect == null
                  ? Plezy3Colors.textMuted
                  : focused
                  ? Plezy3Colors.onWhite
                  : Plezy3Colors.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// The large white primary button ("▶ S9 E2").
class Plezy3PrimaryButton extends StatelessWidget {
  const Plezy3PrimaryButton({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    this.onSelect,
    this.focusNode,
    this.height = 72,
    this.autofocus = false,
    this.onLeftEdge,
    this.onUpEdge,
    this.onDownEdge,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final VoidCallback? onSelect;
  final FocusNode? focusNode;
  final double height;
  final bool autofocus;
  final VoidCallback? onLeftEdge;
  final VoidCallback? onUpEdge;
  final VoidCallback? onDownEdge;

  @override
  Widget build(BuildContext context) {
    return Plezy3Focusable(
      focusNode: focusNode,
      autofocus: autofocus,
      onSelect: onSelect,
      onLeftEdge: onLeftEdge,
      onUpEdge: onUpEdge,
      onDownEdge: onDownEdge,
      scrollAlignment: null,
      semanticLabel: semanticLabel,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: height,
        padding: EdgeInsets.symmetric(horizontal: height * 0.45),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(height),
          boxShadow: focused ? const [BoxShadow(color: Color(0x66FFFFFF), blurRadius: 18, spreadRadius: 1)] : const [],
          border: Border.all(
            color: focused ? Plezy3Colors.focusRing : Colors.transparent,
            width: Plezy3Metrics.focusRingWidth,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, fill: 1, size: height * 0.45, color: Plezy3Colors.onWhite),
            if (label.isNotEmpty) ...[
              SizedBox(width: height * 0.14),
              Text(
                label,
                style: TextStyle(color: Plezy3Colors.onWhite, fontSize: height * 0.34, fontWeight: FontWeight.w700),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
