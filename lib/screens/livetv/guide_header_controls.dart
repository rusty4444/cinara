import 'package:flutter/material.dart';

import '../../services/settings_service.dart';

/// Controls the guide publishes for the Live TV screen header: [builder]
/// draws them and rebuilds whenever [listenable] fires (the guide's time
/// window moved).
class GuideHeaderControls {
  const GuideHeaderControls({required this.listenable, required this.builder});

  final Listenable listenable;
  final WidgetBuilder builder;
}

/// Where the guide hands its time controls (earlier / now / jump to time /
/// later) to the Live TV screen header. Null while no guide is mounted, or
/// when the guide keeps its controls above the grid.
class GuideHeaderControlsSlot extends ValueNotifier<GuideHeaderControls?> {
  GuideHeaderControlsSlot() : super(null);
}

/// Whether the guide should move its time controls into the header: the
/// "Guide time controls in header" setting, and only when the screen offered
/// a header slot.
bool guideUsesHeaderControls({required bool hasSlot, required bool settingEnabled}) => hasSlot && settingEnabled;

/// Reads the "Guide time controls in header" setting (default on when
/// settings are not loaded).
bool liveTvHeaderTimeControlsEnabled() =>
    SettingsService.instanceOrNull?.read(SettingsService.liveTvHeaderTimeControls) ??
    SettingsService.liveTvHeaderTimeControls.defaultValue;

/// Renders whatever the guide published into [slot]. The controls are driven
/// by the guide's own D-pad focus (UP from the first channel row lands on
/// them, UP again reaches the tabs), so they are kept out of the header's
/// focus traversal; pointer taps still work.
class GuideHeaderControlsHost extends StatelessWidget {
  const GuideHeaderControlsHost({super.key, required this.slot});

  final GuideHeaderControlsSlot slot;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GuideHeaderControls?>(
      valueListenable: slot,
      builder: (context, controls, _) {
        if (controls == null) return const SizedBox.shrink();
        return ExcludeFocus(
          child: ListenableBuilder(listenable: controls.listenable, builder: (context, _) => controls.builder(context)),
        );
      },
    );
  }
}

/// Horizontal position of the guide's "now" line inside the guide stack, or
/// null when now is outside the loaded window or scrolled behind the channel
/// column. Second-precise so the line moves smoothly between ticks.
double? guideNowLineLeft({
  required DateTime now,
  required DateTime gridStart,
  required DateTime gridEnd,
  required int minutesPerSlot,
  required double slotWidth,
  required double scrollOffset,
  required double channelColumnWidth,
}) {
  if (now.isBefore(gridStart) || !now.isBefore(gridEnd)) return null;
  final secondsSinceStart = now.difference(gridStart).inSeconds.toDouble();
  final nowOffset = (secondsSinceStart / (minutesPerSlot * 60)) * slotWidth;
  final left = channelColumnWidth + nowOffset - scrollOffset;
  if (left < channelColumnWidth) return null;
  return left;
}
