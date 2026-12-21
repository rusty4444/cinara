import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../services/settings_service.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_section.dart';

/// Playback settings for player error recovery, Up Next cancel-on-input and
/// remote-style TV seeking. The scan row only shows on TV, where it applies.
class PlayerRemoteRecoverySettingsGroup extends StatelessWidget {
  const PlayerRemoteRecoverySettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: t.playerRecovery.settingsGroupTitle,
      children: [
        SettingSwitchTile(
          pref: SettingsService.offerTranscodeOnPlaybackFailure,
          icon: Symbols.transform_rounded,
          title: t.playerRecovery.offerTranscodeOnFailure,
          subtitle: t.playerRecovery.offerTranscodeOnFailureDescription,
        ),
        SettingSwitchTile(
          pref: SettingsService.reconnectAfterStreamDrop,
          icon: Symbols.wifi_protected_setup_rounded,
          title: t.playerRecovery.reconnectAfterDrop,
          subtitle: t.playerRecovery.reconnectAfterDropDescription,
        ),
        SettingSwitchTile(
          pref: SettingsService.upNextCancelOnInput,
          icon: Symbols.timer_off_rounded,
          title: t.playerRecovery.upNextCancelOnInput,
          subtitle: t.playerRecovery.upNextCancelOnInputDescription,
        ),
        if (PlatformDetector.isTV())
          SettingSwitchTile(
            pref: SettingsService.tvPlexStyleSeek,
            icon: Symbols.linear_scale_rounded,
            title: t.playerRecovery.plexStyleSeek,
            subtitle: t.playerRecovery.plexStyleSeekDescription,
          ),
        if (PlatformDetector.isTV())
          SettingSwitchTile(
            pref: SettingsService.tvHoldToScan,
            icon: Symbols.fast_forward_rounded,
            title: t.playerRecovery.holdToScan,
            subtitle: t.playerRecovery.holdToScanDescription,
          ),
      ],
    );
  }
}
