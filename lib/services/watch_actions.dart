import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../providers/offline_mode_provider.dart';
import '../providers/offline_watch_provider.dart';
import '../providers/watch_state_store.dart';
import '../utils/app_logger.dart';
import '../utils/pending_continue_watching_removals.dart';
import '../utils/provider_extensions.dart';
import '../utils/watch_state_notifier.dart';
import 'settings_service.dart';
import 'trackers/tracker_coordinator.dart';

enum WatchMarkOutcome {
  /// Queued for later sync (offline). The offline provider emitted the event.
  queuedOffline,

  /// Marked on the server; event emitted, trackers fired.
  marked,

  /// Nothing to do (no server id / no bound client).
  skipped,
}

/// Orchestrates watched/unwatched marks: routes offline marks to the offline
/// queue, online marks to the backend client, emits the single
/// [WatchStateNotifier] event, and fires trackers. UI surfaces call this
/// instead of hand-rolling the offline/online + tracker dance; snackbars and
/// refresh callbacks stay with the caller. Client `markWatched`/`markUnwatched`
/// are transport-only — they must never be called directly from UI code.
class WatchActions {
  WatchActions._();

  /// Whether optimistic watch actions are on ([SettingsService.optimisticWatchActions]).
  static bool get optimisticEnabled =>
      SettingsService.instanceOrNull?.read(SettingsService.optimisticWatchActions) ?? false;

  /// Marks [item] watched/unwatched. [offline] overrides the
  /// [OfflineModeProvider] read for callers that already know (e.g. screens
  /// rendering downloaded content).
  ///
  /// With [optimistic] (default: the setting), an online mark shows in the UI
  /// before the server answers through [WatchStateStore.applyOptimisticWatched]
  /// and is reverted if the request throws; the error is rethrown as an
  /// [OptimisticActionReverted] so callers can say the change was undone.
  static Future<WatchMarkOutcome> setWatched(
    BuildContext context,
    MediaItem item, {
    required bool watched,
    bool? offline,
    bool? optimistic,
  }) async {
    final isOffline = offline ?? context.read<OfflineModeProvider>().isOffline;
    final serverId = item.serverId;

    if (isOffline && serverId != null) {
      final offlineWatch = context.read<OfflineWatchProvider>();
      if (watched) {
        await offlineWatch.markAsWatched(serverId: ServerId(serverId), itemId: item.id);
      } else {
        await offlineWatch.markAsUnwatched(serverId: ServerId(serverId), itemId: item.id);
      }
      return WatchMarkOutcome.queuedOffline;
    }

    if (serverId == null) return WatchMarkOutcome.skipped;
    final client = context.tryGetMediaClientForServer(ServerId(serverId));
    if (client == null) return WatchMarkOutcome.skipped;

    WatchStateStore? store;
    WatchPatchId? optimisticId;
    if (optimistic ?? optimisticEnabled) {
      store = _tryReadStore(context);
      optimisticId = store?.applyOptimisticWatched(item, watched: watched, cacheServerId: client.cacheServerId);
      if (optimisticId != null) appLogger.i('Optimistic watch: showing ${item.kind.name} as watched=$watched');
    }

    try {
      if (watched) {
        await client.markWatched(item);
      } else {
        await client.markUnwatched(item);
      }
    } catch (error) {
      if (optimisticId != null) {
        final reverted = store!.revertOptimistic(optimisticId);
        appLogger.i('Optimistic watch: server refused ${item.kind.name}; reverted=$reverted');
        throw OptimisticActionReverted(error);
      }
      rethrow;
    }
    WatchStateNotifier().notifyWatched(
      item: item,
      isNowWatched: watched,
      cacheServerId: client.cacheServerId,
      serverAcknowledged: true,
    );
    if (optimisticId != null) store!.settleOptimistic(optimisticId);
    unawaited(
      watched
          ? TrackerCoordinator.instance.markWatched(item, client)
          : TrackerCoordinator.instance.markUnwatched(item, client),
    );
    return WatchMarkOutcome.marked;
  }

  /// Removes [item] from Continue Watching without touching watch state.
  /// Throws when no client is bound for the item's server (mirrors the
  /// pre-existing menu behaviour so callers surface an error snackbar).
  ///
  /// With [optimistic] (default: the setting), the removal event goes out
  /// first so the row disappears at once, and refetches keep it hidden via
  /// [PendingContinueWatchingRemovals] until the server has applied it. If
  /// the server refuses, the row is released and an [OptimisticActionReverted]
  /// is thrown; the caller refetches Continue Watching to bring it back.
  static Future<void> removeFromContinueWatching(BuildContext context, MediaItem item, {bool? optimistic}) async {
    final client = context.getMediaClientForServer(ServerId(item.serverId!));
    if (!(optimistic ?? optimisticEnabled)) {
      await client.removeFromContinueWatching(item);
      WatchStateNotifier().notifyRemovedFromContinueWatching(item: item);
      return;
    }

    final pending = PendingContinueWatchingRemovals.instance;
    final key = item.globalKey;
    pending.add(key);
    appLogger.i('Optimistic Continue Watching: hiding ${item.kind.name} before the server confirms');
    WatchStateNotifier().notifyRemovedFromContinueWatching(item: item);
    try {
      await client.removeFromContinueWatching(item);
    } catch (error) {
      pending.release(key);
      appLogger.i('Optimistic Continue Watching: server refused; restoring the row');
      throw OptimisticActionReverted(error);
    }
    pending.release(key, after: PendingContinueWatchingRemovals.settleGrace);
  }

  static WatchStateStore? _tryReadStore(BuildContext context) {
    try {
      return context.read<WatchStateStore>();
    } on ProviderNotFoundException {
      return null;
    }
  }
}

/// An optimistic watch action was shown in the UI, the server refused it,
/// and the UI change has been undone. [cause] is the original error.
class OptimisticActionReverted implements Exception {
  final Object cause;

  const OptimisticActionReverted(this.cause);

  @override
  String toString() => 'OptimisticActionReverted($cause)';
}
