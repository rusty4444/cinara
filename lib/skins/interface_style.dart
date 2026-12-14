import 'package:flutter/widgets.dart';

import '../services/settings_service.dart';
import '../widgets/settings_builder.dart';

/// The app's look and feel. [classic] is the 2.x interface; [plezy3] is the
/// Plezy 3.0-style skin (lib/skins/plezy3). Value names are the persisted ids.
enum InterfaceStyle {
  classic,
  plezy3;

  bool get isPlezy3 => this == InterfaceStyle.plezy3;

  /// The style in effect for [context]. Registers a dependency on the nearest
  /// [InterfaceStyleScope] so the caller rebuilds when the setting changes;
  /// without a scope (isolated widget tests) it reads the setting directly.
  static InterfaceStyle of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_InterfaceStyleInherited>();
    return scope?.style ?? current;
  }

  /// Non-reactive read for callbacks and static helpers.
  static InterfaceStyle get current =>
      SettingsService.instanceOrNull?.read(SettingsService.interfaceStyle) ?? InterfaceStyle.classic;
}

/// Publishes [SettingsService.interfaceStyle] to [InterfaceStyle.of], so a
/// switch in Settings › Appearance swaps every skinned screen live.
class InterfaceStyleScope extends StatelessWidget {
  const InterfaceStyleScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (SettingsService.instanceOrNull == null) return child;
    return SettingValueBuilder<InterfaceStyle>(
      pref: SettingsService.interfaceStyle,
      builder: (context, style, child) => _InterfaceStyleInherited(style: style, child: child!),
      child: child,
    );
  }
}

/// Forces [style] for a subtree regardless of the stored setting (tests,
/// previews).
class InterfaceStyleOverride extends StatelessWidget {
  const InterfaceStyleOverride({super.key, required this.style, required this.child});

  final InterfaceStyle style;
  final Widget child;

  @override
  Widget build(BuildContext context) => _InterfaceStyleInherited(style: style, child: child);
}

class _InterfaceStyleInherited extends InheritedWidget {
  const _InterfaceStyleInherited({required this.style, required super.child});

  final InterfaceStyle style;

  @override
  bool updateShouldNotify(_InterfaceStyleInherited oldWidget) => style != oldWidget.style;
}
