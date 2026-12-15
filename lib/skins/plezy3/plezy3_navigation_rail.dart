import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_activation.dart';
import '../../profiles/profile_avatar.dart';
import '../../screens/profile/profile_switch_screen.dart';
import '../../screens/profile/profile_teardown.dart';
import '../../utils/app_logger.dart';
import '../../utils/dialogs.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_menu.dart';
import 'plezy3_theme.dart';
import 'widgets/plezy3_focusable.dart';
import '../../widgets/watchlist_fly_animation.dart';

/// One rail entry.
class Plezy3RailDestination {
  const Plezy3RailDestination({
    required this.id,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onSelect,
    required this.focusNode,
    this.flyTarget = false,
  });

  final String id;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onSelect;
  final FocusNode focusNode;

  /// Whether this entry is where an added title's artwork lands (Watchlist).
  final bool flyTarget;
}

/// The Plezy 3 sidebar: a slim icon rail whose labels only show while it is
/// expanded (focused or hovered), with the profile avatar pinned to the
/// bottom. Settings lives in the avatar's profile menu instead of the rail.
class Plezy3NavigationRail extends StatelessWidget {
  const Plezy3NavigationRail({
    super.key,
    required this.destinations,
    required this.expanded,
    required this.expandedWidth,
    required this.profileFocusNode,
    required this.onOpenSettings,
    this.onNavigateRight,
    this.duration = const Duration(milliseconds: 200),
  });

  final List<Plezy3RailDestination> destinations;
  final bool expanded;
  final double expandedWidth;
  final FocusNode profileFocusNode;
  final VoidCallback onOpenSettings;
  final VoidCallback? onNavigateRight;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      width: expanded ? expandedWidth : Plezy3Metrics.railCollapsedWidth,
      decoration: BoxDecoration(
        gradient: expanded
            ? const LinearGradient(colors: [Color(0xF5000000), Color(0xE60A0A0A)])
            : const LinearGradient(colors: [Color(0x00000000), Color(0x00000000)]),
      ),
      clipBehavior: Clip.hardEdge,
      child: FocusTraversalGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Spacer(flex: 3),
            for (final destination in destinations)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: _Plezy3RailItem(destination: destination, expanded: expanded, onNavigateRight: onNavigateRight),
              ),
            const Spacer(flex: 4),
            Padding(
              padding: const EdgeInsets.only(bottom: 40),
              child: Plezy3ProfileButton(
                focusNode: profileFocusNode,
                expanded: expanded,
                onOpenSettings: onOpenSettings,
                onNavigateRight: onNavigateRight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Plezy3RailItem extends StatelessWidget {
  const _Plezy3RailItem({required this.destination, required this.expanded, this.onNavigateRight});

  final Plezy3RailDestination destination;
  final bool expanded;
  final VoidCallback? onNavigateRight;

  Widget _maybeFlyTarget(Widget icon) => destination.flyTarget ? WatchlistFlyTarget(child: icon) : icon;

  @override
  Widget build(BuildContext context) {
    return Plezy3Focusable(
      focusNode: destination.focusNode,
      onSelect: destination.onSelect,
      onRightEdge: onNavigateRight,
      // Nothing lies left of the rail; keep Left from escaping the shell.
      onLeftEdge: () {},
      semanticLabel: destination.label,
      builder: (context, focused) => _Plezy3RailRow(
        expanded: expanded,
        focused: focused,
        selected: destination.selected,
        label: destination.label,
        leading: _maybeFlyTarget(
          AppIcon(
            destination.icon,
            fill: destination.selected || focused ? 1 : 0,
            size: 28,
            color: focused ? Plezy3Colors.onWhite : Plezy3Colors.text,
          ),
        ),
      ),
    );
  }
}

/// Icon disc plus the label that appears while the rail is expanded.
class _Plezy3RailRow extends StatelessWidget {
  const _Plezy3RailRow({
    required this.expanded,
    required this.focused,
    required this.selected,
    required this.label,
    required this.leading,
    this.disc = true,
  });

  final bool expanded;
  final bool focused;
  final bool selected;
  final String label;
  final Widget leading;
  final bool disc;

  @override
  Widget build(BuildContext context) {
    const size = Plezy3Metrics.railItemSize;
    final discColor = !disc
        ? Colors.transparent
        : focused
        ? Plezy3Colors.pillFocused
        : selected
        ? Plezy3Colors.railSelected
        : Colors.transparent;
    return Padding(
      padding: const EdgeInsets.only(left: (Plezy3Metrics.railCollapsedWidth - size) / 2),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: discColor,
              border: !disc && focused
                  ? Border.all(color: Plezy3Colors.focusRing, width: Plezy3Metrics.focusRingWidth)
                  : null,
            ),
            child: Center(child: leading),
          ),
          if (expanded) ...[
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: focused || selected ? Plezy3Colors.text : Plezy3Colors.textMuted,
                  fontSize: 20,
                  fontWeight: focused || selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The avatar at the bottom of the rail. Select opens the profile menu:
/// switch profile, manage profiles, Settings and sign out.
class Plezy3ProfileButton extends StatelessWidget {
  const Plezy3ProfileButton({
    super.key,
    required this.focusNode,
    required this.expanded,
    required this.onOpenSettings,
    this.onNavigateRight,
  });

  final FocusNode focusNode;
  final bool expanded;
  final VoidCallback onOpenSettings;
  final VoidCallback? onNavigateRight;

  static const _settings = 'settings';
  static const _manageProfiles = 'manage_profiles';
  static const _logout = 'logout';
  static const _profilePrefix = 'profile:';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ActiveProfileProvider?>();
    final active = provider?.active;
    final name = active?.displayName ?? t.plezy3.profile;
    return Plezy3Focusable(
      focusNode: focusNode,
      onSelect: () => unawaited(_openMenu(context, provider)),
      onRightEdge: onNavigateRight,
      onLeftEdge: () {},
      semanticLabel: name,
      builder: (context, focused) => _Plezy3RailRow(
        expanded: expanded,
        focused: focused,
        selected: false,
        disc: false,
        label: name,
        leading: active != null && provider != null
            ? ProfileAvatar(
                profile: active,
                size: 48,
                avatarUrl: provider.avatarUrlFor(active.id),
                showLockBadge: false,
              )
            : const _InitialAvatar(),
      ),
    );
  }

  Future<void> _openMenu(BuildContext context, ActiveProfileProvider? provider) async {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final topLeft = renderBox.localToGlobal(Offset.zero);
    final anchorRect = Rect.fromLTWH(topLeft.dx, topLeft.dy, renderBox.size.width, renderBox.size.height);
    final active = provider?.active;
    final switchable = provider?.profiles.where((p) => p.id != active?.id).toList() ?? const <Profile>[];
    final selected = await showAdaptiveAppMenu<String>(
      context,
      anchorRect: anchorRect,
      focusFirstItem: true,
      entries: [
        for (final p in switchable)
          AppMenuItem<String>(
            value: '$_profilePrefix${p.id}',
            leading: ProfileAvatar(profile: p, size: 24, avatarUrl: provider!.avatarUrlFor(p.id)),
            label: p.displayName,
          ),
        if (switchable.isNotEmpty) const AppMenuDivider(),
        AppMenuItem<String>(value: _manageProfiles, icon: Symbols.group_rounded, label: t.profiles.sectionTitle),
        AppMenuItem<String>(value: _settings, icon: Symbols.settings_rounded, label: t.common.settings),
        AppMenuItem<String>(value: _logout, icon: Symbols.logout_rounded, label: t.common.logout),
      ],
    );
    if (selected == null || !context.mounted) return;
    appLogger.i('Plezy3 skin: profile menu -> ${selected.startsWith(_profilePrefix) ? 'switch profile' : selected}');
    switch (selected) {
      case _settings:
        onOpenSettings();
      case _manageProfiles:
        await Navigator.of(
          context,
          rootNavigator: true,
        ).push(MaterialPageRoute<void>(builder: (_) => const ProfileSwitchScreen()));
      case _logout:
        final confirm = await showConfirmDialog(
          context,
          title: t.common.logout,
          message: t.messages.logoutConfirm,
          confirmText: t.common.logout,
          isDestructive: true,
        );
        if (confirm && context.mounted) await logoutAllProfiles(context);
      default:
        final id = selected.substring(_profilePrefix.length);
        final target = provider?.profiles.where((p) => p.id == id).firstOrNull;
        if (target != null) await switchProfileFromUi(context, target);
    }
  }
}

class _InitialAvatar extends StatelessWidget {
  const _InitialAvatar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      decoration: const BoxDecoration(color: Plezy3Colors.avatar, shape: BoxShape.circle),
      child: const Center(child: AppIcon(Symbols.person_rounded, fill: 1, size: 28, color: Colors.white)),
    );
  }
}
