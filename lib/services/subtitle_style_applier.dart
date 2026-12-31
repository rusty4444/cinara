import '../mpv/mpv.dart';
import '../utils/app_logger.dart';
import 'settings_service.dart';

String _sanitizeHexColor(String value, String fallback) {
  final trimmed = value.trim();
  return RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(trimmed) ? trimmed : fallback;
}

/// Push the persisted subtitle styling preferences to [player] immediately while
/// playback is active.
///
/// Works across all player backends:
/// * Tizen (`playerType == 'tizen'`), webOS (`'webos'`) and ExoPlayer (`playerType == 'exoplayer'`)
///   receive [Player.setSubtitleStyle].
/// * mpv backends receive live `sub-*` property updates.
Future<void> applyLiveSubtitleStyle(Player player, SettingsService settingsService) async {
  final fontSize = settingsService.read(SettingsService.subtitleFontSize);
  final textColor = _sanitizeHexColor(
    settingsService.read(SettingsService.subtitleTextColor),
    SettingsService.subtitleTextColor.defaultValue,
  );
  final borderSize = settingsService.read(SettingsService.subtitleBorderSize);
  final borderColor = _sanitizeHexColor(
    settingsService.read(SettingsService.subtitleBorderColor),
    SettingsService.subtitleBorderColor.defaultValue,
  );
  final bgColor = _sanitizeHexColor(
    settingsService.read(SettingsService.subtitleBackgroundColor),
    SettingsService.subtitleBackgroundColor.defaultValue,
  );
  final bgOpacity = settingsService.read(SettingsService.subtitleBackgroundOpacity).clamp(0, 100);
  final position = settingsService.read(SettingsService.subtitlePosition).clamp(0, 150);
  final bold = settingsService.read(SettingsService.subtitleBold);
  final italic = settingsService.read(SettingsService.subtitleItalic);
  final anchorToScreen = settingsService.read(SettingsService.subtitleAnchorToScreen);

  appLogger.i(
    'SubtitleStyle: applying live backend=${player.playerType} '
    'fontSize=$fontSize pos=$position bgOpacity=$bgOpacity%',
  );

  if (const {'exoplayer', 'tizen', 'webos'}.contains(player.playerType)) {
    await player.setSubtitleStyle(
      fontSize: fontSize.toDouble(),
      textColor: textColor,
      borderSize: borderSize.toDouble(),
      borderColor: borderColor,
      bgColor: bgColor,
      bgOpacity: bgOpacity,
      subtitlePosition: position,
      bold: bold,
      italic: italic,
      anchorToScreen: anchorToScreen,
    );
    return;
  }

  final bgAlpha = (bgOpacity * 255 / 100).round().clamp(0, 255);
  final bgHex = '#${bgAlpha.toRadixString(16).padLeft(2, '0').toUpperCase()}${bgColor.replaceFirst('#', '')}';

  for (final (name, value) in [
    ('sub-font-size', fontSize.toString()),
    ('sub-pos', position.toString()),
    ('sub-back-color', bgHex),
    ('sub-border-style', bgOpacity > 0 ? 'background-box' : 'outline-and-shadow'),
  ]) {
    try {
      await player.setProperty(name, value);
    } catch (e) {
      appLogger.w('SubtitleStyle: live $name update failed', error: e);
    }
  }
}
