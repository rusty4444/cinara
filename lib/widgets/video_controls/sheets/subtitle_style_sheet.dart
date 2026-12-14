import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/focusable_slider.dart';
import '../../../focus/focusable_wrapper.dart';
import '../../../i18n/strings.g.dart';
import '../../../mpv/mpv.dart';
import '../../../mpv/tizen_subtitle_style.dart';
import '../../../services/settings_service.dart';
import '../../../services/subtitle_style_applier.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/latest_async_write.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/overlay_sheet.dart';

/// Compact top-anchored overlay for live in-player subtitle appearance controls
/// (size, vertical position, background box opacity).
///
/// Anchoring at the top keeps the bottom of the video unobstructed so viewers
/// can see subtitle changes apply live while adjusting with the D-pad or mouse.
class SubtitleStyleSheet extends StatefulWidget {
  final Player player;
  final FocusNode? sizeFocusNode;
  final SettingsService? settingsService;

  const SubtitleStyleSheet({super.key, required this.player, this.sizeFocusNode, this.settingsService});

  @override
  State<SubtitleStyleSheet> createState() => _SubtitleStyleSheetState();
}

class _SubtitleStyleSheetState extends State<SubtitleStyleSheet> {
  final _writes = LatestAsyncWrite<String>();
  late final FocusNode _sizeFocusNode;
  late final bool _ownsSizeFocusNode;
  final _positionFocusNode = FocusNode(debugLabel: 'SubtitlePositionSlider');
  final _opacityFocusNode = FocusNode(debugLabel: 'SubtitleOpacitySlider');
  final _resetFocusNode = FocusNode(debugLabel: 'SubtitleStyleResetButton');
  final _closeFocusNode = FocusNode(debugLabel: 'SubtitleStyleCloseButton');

  late int _sizePercent;
  late int _position;
  late int _bgOpacity;

  SettingsService? get _settings => widget.settingsService ?? SettingsService.instanceOrNull;

  bool get _isModified =>
      _sizePercent != 100 ||
      _position != SettingsService.subtitlePosition.defaultValue ||
      _bgOpacity != SettingsService.subtitleBackgroundOpacity.defaultValue;

  @override
  void initState() {
    super.initState();
    _ownsSizeFocusNode = widget.sizeFocusNode == null;
    _sizeFocusNode = widget.sizeFocusNode ?? FocusNode(debugLabel: 'SubtitleSizeSlider');
    final svc = _settings;
    final storedFontSize = svc?.read(SettingsService.subtitleFontSize) ?? SettingsService.subtitleFontSize.defaultValue;
    _sizePercent = TizenSubtitleStyle.fontSizeToSliderPercent(storedFontSize);
    _position = (svc?.read(SettingsService.subtitlePosition) ?? SettingsService.subtitlePosition.defaultValue).clamp(
      0,
      150,
    );
    _bgOpacity =
        (svc?.read(SettingsService.subtitleBackgroundOpacity) ?? SettingsService.subtitleBackgroundOpacity.defaultValue)
            .clamp(0, 100);
  }

  @override
  void dispose() {
    if (_ownsSizeFocusNode) _sizeFocusNode.dispose();
    _positionFocusNode.dispose();
    _opacityFocusNode.dispose();
    _resetFocusNode.dispose();
    _closeFocusNode.dispose();
    super.dispose();
  }

  void _updateSizePercent(double rawPercent) {
    final snapped = ((rawPercent / 10).round() * 10).clamp(
      TizenSubtitleStyle.minScalePercent,
      TizenSubtitleStyle.maxScalePercent,
    );
    if (snapped == _sizePercent) return;
    setState(() => _sizePercent = snapped);
    final fontSize = TizenSubtitleStyle.percentToFontSize(snapped);
    _persistAndApply(
      key: SettingsService.subtitleFontSize.key,
      write: (s) => s.write(SettingsService.subtitleFontSize, fontSize),
    );
  }

  void _updatePosition(double rawPosition) {
    final snapped = ((rawPosition / 5).round() * 5).clamp(0, 150);
    if (snapped == _position) return;
    setState(() => _position = snapped);
    _persistAndApply(
      key: SettingsService.subtitlePosition.key,
      write: (s) => s.write(SettingsService.subtitlePosition, snapped),
    );
  }

  void _updateBgOpacity(double rawOpacity) {
    final snapped = ((rawOpacity / 10).round() * 10).clamp(0, 100);
    if (snapped == _bgOpacity) return;
    setState(() => _bgOpacity = snapped);
    _persistAndApply(
      key: SettingsService.subtitleBackgroundOpacity.key,
      write: (s) => s.write(SettingsService.subtitleBackgroundOpacity, snapped),
    );
  }

  void _resetDefaults() {
    final defaultPos = SettingsService.subtitlePosition.defaultValue;
    final defaultOpacity = SettingsService.subtitleBackgroundOpacity.defaultValue;
    setState(() {
      _sizePercent = 100;
      _position = defaultPos;
      _bgOpacity = defaultOpacity;
    });
    _persistAndApply(
      key: 'subtitle_style_reset',
      write: (s) async {
        await s.write(SettingsService.subtitleFontSize, SettingsService.subtitleFontSize.defaultValue);
        await s.write(SettingsService.subtitlePosition, defaultPos);
        await s.write(SettingsService.subtitleBackgroundOpacity, defaultOpacity);
      },
    );
  }

  void _persistAndApply({required String key, required Future<void> Function(SettingsService settings) write}) {
    final targetPlayer = widget.player;
    final svc = _settings;
    final token = _writes.begin(key);
    unawaited(() async {
      try {
        await _writes.commitIfLatest(key, token, () async {
          if (svc != null) {
            await write(svc);
            await applyLiveSubtitleStyle(targetPlayer, svc);
          } else {
            final fontSize = TizenSubtitleStyle.percentToFontSize(_sizePercent);
            await targetPlayer.setSubtitleStyle(
              fontSize: fontSize.toDouble(),
              textColor: SettingsService.subtitleTextColor.defaultValue,
              borderSize: SettingsService.subtitleBorderSize.defaultValue.toDouble(),
              borderColor: SettingsService.subtitleBorderColor.defaultValue,
              bgColor: SettingsService.subtitleBackgroundColor.defaultValue,
              bgOpacity: _bgOpacity,
              subtitlePosition: _position,
            );
          }
        });
      } catch (error, stackTrace) {
        appLogger.w('SubtitleStyle: failed to persist/apply $key', error: error, stackTrace: stackTrace);
      }
    }());
  }

  String _formatPosition(int value) {
    if (value == 0) return t.subtitlingStyling.positionTop;
    if (value == 100) return t.subtitlingStyling.positionBottom;
    return '$value%';
  }

  Widget _buildSliderRow({
    required FocusNode focusNode,
    FocusNode? upFocusNode,
    FocusNode? downFocusNode,
    required IconData icon,
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    final muted = tokens(context).textMuted;
    return Focus(
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (!event.isActionable) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          upFocusNode?.requestFocus();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          downFocusNode?.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: Row(
          children: [
            AppIcon(icon, fill: 1, color: muted, size: 18),
            const SizedBox(width: 10),
            SizedBox(
              width: 152,
              child: Text(
                label,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
                child: FocusableSlider(
                  focusNode: focusNode,
                  value: value,
                  min: min,
                  max: max,
                  divisions: divisions,
                  activeColor: Theme.of(context).colorScheme.primary,
                  inactiveColor: Theme.of(context).colorScheme.outlineVariant,
                  onChanged: onChanged,
                  onChangeEnd: onChanged,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 64,
              child: Text(
                valueText,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = tokens(context).textMuted;
    final textColor = tokens(context).text;

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              child: Row(
                children: [
                  AppIcon(Symbols.subtitles_rounded, fill: 1, color: muted, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    t.videoControls.subtitleAppearance,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  FocusableWrapper(
                    focusNode: _resetFocusNode,
                    onSelect: _isModified ? _resetDefaults : null,
                    onNavigateRight: () => _closeFocusNode.requestFocus(),
                    onNavigateDown: () => _sizeFocusNode.requestFocus(),
                    borderRadius: 18,
                    autoScroll: false,
                    useBackgroundFocus: true,
                    child: Tooltip(
                      message: t.common.reset,
                      child: GestureDetector(
                        onTap: _isModified ? _resetDefaults : null,
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          child: AppIcon(
                            Symbols.restart_alt_rounded,
                            fill: 1,
                            color: _isModified ? textColor : muted,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  FocusableWrapper(
                    focusNode: _closeFocusNode,
                    onSelect: () => OverlaySheetController.of(context).close(),
                    onNavigateLeft: () => _resetFocusNode.requestFocus(),
                    onNavigateDown: () => _sizeFocusNode.requestFocus(),
                    borderRadius: 18,
                    autoScroll: false,
                    useBackgroundFocus: true,
                    child: Tooltip(
                      message: t.common.close,
                      child: GestureDetector(
                        onTap: () => OverlaySheetController.of(context).close(),
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          child: AppIcon(Symbols.close_rounded, fill: 1, color: muted, size: 20),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 12, color: Theme.of(context).dividerColor),
            _buildSliderRow(
              focusNode: _sizeFocusNode,
              upFocusNode: _resetFocusNode,
              downFocusNode: _positionFocusNode,
              icon: Symbols.format_size_rounded,
              label: t.subtitlingStyling.fontSize,
              valueText: '$_sizePercent%',
              value: _sizePercent.toDouble(),
              min: TizenSubtitleStyle.minScalePercent.toDouble(),
              max: TizenSubtitleStyle.maxScalePercent.toDouble(),
              divisions: (TizenSubtitleStyle.maxScalePercent - TizenSubtitleStyle.minScalePercent) ~/ 10,
              onChanged: _updateSizePercent,
            ),
            _buildSliderRow(
              focusNode: _positionFocusNode,
              upFocusNode: _sizeFocusNode,
              downFocusNode: _opacityFocusNode,
              icon: Symbols.vertical_align_bottom_rounded,
              label: t.subtitlingStyling.position,
              valueText: _formatPosition(_position),
              value: _position.toDouble(),
              min: 0,
              max: 150,
              divisions: 30,
              onChanged: _updatePosition,
            ),
            _buildSliderRow(
              focusNode: _opacityFocusNode,
              upFocusNode: _positionFocusNode,
              icon: Symbols.opacity_rounded,
              label: t.subtitlingStyling.backgroundOpacity,
              valueText: '$_bgOpacity%',
              value: _bgOpacity.toDouble(),
              min: 0,
              max: 100,
              divisions: 10,
              onChanged: _updateBgOpacity,
            ),
          ],
        ),
      ),
    );
  }
}
