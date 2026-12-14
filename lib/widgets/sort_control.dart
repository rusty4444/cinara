import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/dpad_navigator.dart';
import '../focus/focusable_action_bar.dart';
import '../i18n/strings.g.dart';
import '../media/media_hub.dart';
import '../media/media_sort.dart';
import '../screens/libraries/sort_bottom_sheet.dart';
import '../services/settings_service.dart';
import '../utils/merged_recent_hubs.dart';
import 'anchored_option_menus.dart';
import 'app_icon.dart';
import 'clickable_cursor.dart';

/// The one sort control shared by library browsing and every View All page:
/// the same icon and label (the active sort's own title, or "Sort"), the
/// anchored popup on pointer platforms and the [SortBottomSheet] everywhere
/// else (TV, phones), committing the same way.
const IconData kSortControlIcon = Symbols.sort_rounded;

/// Label the sort control shows: the active sort's title, or "Sort".
String sortControlLabel(MediaSort? selectedSort) => selectedSort?.title ?? t.libraries.sort;

/// Opens the sort control and resolves to the picked sort, or null when it
/// was dismissed or nothing changed.
///
/// With an [anchorRect] on a pointer platform it opens the anchored popup
/// ([showAnchoredSortMenu]). Otherwise it hands a [SortBottomSheet] to
/// [openSheet] (an overlay-sheet `show` or `push`) and resolves one frame
/// after the sheet closes, so the caller's reload never runs while the sheet
/// still holds focus.
Future<AnchoredSortResult?> showSortControl(
  BuildContext context, {
  required Rect? anchorRect,
  required Future<dynamic> Function(WidgetBuilder builder) openSheet,
  required List<MediaSort> sortOptions,
  required MediaSort? selectedSort,
  required bool isSortDescending,
  VoidCallback? onSheetBack,
}) async {
  if (anchorRect != null && useAnchoredChipMenus(context)) {
    final result = await showAnchoredSortMenu(
      context,
      anchorRect: anchorRect,
      sortOptions: sortOptions,
      selectedSort: selectedSort,
      isSortDescending: isSortDescending,
      clearLabel: t.common.clear,
    );
    return result == null ? null : normaliseSortResult(result, selectedSort, isSortDescending);
  }

  SelectKeyUpSuppressor.suppressSelectUntilKeyUp();
  // Pending state lives in locals so the sheet's callbacks never trigger the
  // caller's setState/reload while the sheet is open (that steals focus).
  MediaSort? pendingSort = selectedSort;
  var pendingDescending = isSortDescending;
  var pendingCleared = false;
  await openSheet(
    (sheetContext) => SortBottomSheet(
      sortOptions: sortOptions,
      selectedSort: selectedSort,
      isSortDescending: isSortDescending,
      onBack: onSheetBack,
      onSortChanged: (sort, descending) {
        pendingSort = sort;
        pendingDescending = descending;
        pendingCleared = false;
      },
      onClear: () {
        pendingSort = null;
        pendingDescending = false;
        pendingCleared = true;
      },
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  return normaliseSortResult(
    (sort: pendingSort, descending: pendingDescending, cleared: pendingCleared),
    selectedSort,
    isSortDescending,
  );
}

/// Drops a result that changes nothing (same field and direction), so
/// callers only reload for a real change. A clear always passes through.
@visibleForTesting
AnchoredSortResult? normaliseSortResult(AnchoredSortResult result, MediaSort? selectedSort, bool isSortDescending) {
  if (result.cleared) return result;
  final sort = result.sort;
  if (sort == null) return null;
  if (sort.key == selectedSort?.key && result.descending == isSortDescending) return null;
  return result;
}

/// Whether [hub] is a Recently Added row (per library, merged, or Jellyfin's
/// synthesized `home.recent` / `library.<id>.recent`).
bool isRecentlyAddedHub(MediaHub hub) {
  if (hub.id == mergedRecentlyAddedHubId || hub.identifier == mergedRecentlyAddedHubId) return true;
  if (isLibraryRecentlyAddedHub(hub)) return true;
  final identifier = (hub.identifier ?? hub.id).toLowerCase();
  return identifier == 'home.recent' || identifier.endsWith('.recent') || identifier.contains('recentlyadded');
}

/// The sort a View All page opens with: Date Added, newest first, for
/// Recently Added rows when [newestFirst] (the "Recently Added newest first"
/// setting), else none (server order). Reuses the offered Date Added option
/// so its label matches the library's.
({MediaSort sort, bool descending})? initialViewAllSort({
  required MediaHub hub,
  required List<MediaSort> sortOptions,
  required bool newestFirst,
}) {
  if (!newestFirst || !isRecentlyAddedHub(hub)) return null;
  final dateAdded = sortOptions.where((sort) => sort.key == 'addedAt').firstOrNull;
  if (dateAdded == null) return null;
  return (sort: dateAdded, descending: true);
}

/// Reads the "Recently Added newest first" setting (default on when settings
/// are not loaded).
bool recentlyAddedNewestFirstEnabled() =>
    SettingsService.instanceOrNull?.read(SettingsService.recentlyAddedNewestFirst) ??
    SettingsService.recentlyAddedNewestFirst.defaultValue;

/// The sort control as an app-bar action (View All pages): the same chip the
/// library's chip bar shows, inside a [FocusableActionBar] so D-pad focus
/// follows the bar. [anchorKey] locates it for the anchored popup.
FocusableAction sortControlAction({
  required GlobalKey anchorKey,
  required MediaSort? selectedSort,
  required VoidCallback? onPressed,
}) {
  final label = sortControlLabel(selectedSort);
  return FocusableAction(
    icon: kSortControlIcon,
    tooltip: t.libraries.sort,
    onPressed: onPressed,
    builder: (context, state) => Tooltip(
      message: t.libraries.sort,
      child: SortControlChip(key: anchorKey, label: label, focused: state.showFocus, onPressed: onPressed),
    ),
  );
}

/// Visual twin of the library chip bar's sort chip, for hosts that own focus
/// themselves (the app-bar action bar).
class SortControlChip extends StatelessWidget {
  const SortControlChip({super.key, required this.label, required this.focused, this.onPressed});

  final String label;
  final bool focused;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final background = focused ? colorScheme.primary : colorScheme.surfaceContainerHighest;
    final foreground = focused ? colorScheme.onPrimary : colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      label: label,
      child: ClickableCursor(
        enabled: onPressed != null,
        child: GestureDetector(
          onTap: onPressed,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(100)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(kSortControlIcon, fill: 1, size: 16, color: foreground),
                const SizedBox(width: 6),
                Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: foreground)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
