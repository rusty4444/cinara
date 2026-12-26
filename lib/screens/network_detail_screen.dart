import 'package:flutter/material.dart';

import '../focus/focusable_action_bar.dart';
import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../mixins/grid_focus_node_mixin.dart';
import '../networks/network_sections.dart';
import '../networks/network_shows.dart';
import '../utils/error_message_utils.dart';
import '../utils/media_server_http_client.dart';
import '../utils/provider_extensions.dart';
import '../widgets/desktop_app_bar.dart';
import '../widgets/network_tile.dart';
import 'base_media_list_detail_screen.dart';
import 'focusable_detail_screen_mixin.dart';

class NetworkDetailScreen extends StatefulWidget {
  const NetworkDetailScreen({super.key, required this.network, this.movies = const [], this.loadShows});
  final List<NetworkMovieLibrary> movies;
  final MergedNetwork network;
  final Future<List<MediaItem>> Function()? loadShows;

  @override
  State<NetworkDetailScreen> createState() => _NetworkDetailScreenState();
}

class _NetworkDetailScreenState extends BaseMediaListDetailScreen<NetworkDetailScreen>
    with GridFocusNodeMixin<NetworkDetailScreen>, FocusableDetailScreenMixin<NetworkDetailScreen> {
  final _abort = AbortController();

  String get _count {
    final movies = items.where((item) => item.kind == MediaKind.movie).length;
    final shows = items.length - movies;
    return [
      if (shows > 0 || movies == 0) t.networks.showCount(n: shows),
      if (movies > 0) t.networks.movieCount(n: movies),
    ].join(' · ');
  }

  @override
  Object get mediaItem => widget.network;
  @override
  String get title => widget.network.name;
  @override
  String get emptyMessage => t.discover.noContentAvailable;
  @override
  bool get hasItems => items.isNotEmpty;
  @override
  List<FocusableAction> getAppBarActions() => [];

  @override
  void dispose() {
    _abort.abort();
    disposeFocusResources();
    super.dispose();
  }

  @override
  Future<void> loadItems() async {
    if (isLoading) return;
    setState(() {
      isLoading = true;
      errorMessage = null;
    });
    try {
      final titles =
          await (widget.loadShows?.call() ??
              loadNetworkShows(widget.network, context.getMediaClientForServer, _abort, movies: widget.movies));
      if (!mounted) return;
      setState(() {
        items = titles;
        isLoading = false;
      });
      autoFocusFirstItemAfterLoad();
    } catch (e, st) {
      if (!mounted) return;
      setState(() {
        isLoading = false;
        errorMessage = localizedLoadErrorMessage(e, st, context: title);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return buildDetailScaffold(
      slivers: [
        CustomAppBar(
          title: Text(t.networks.title),
          pinned: true,
          actions: buildFocusableAppBarActions(),
          onBackPressed: popFromAppBar,
        ),
        SliverToBoxAdapter(
          child: Container(
            height: compact ? 116 : 160,
            padding: EdgeInsets.symmetric(horizontal: compact ? 20 : 32, vertical: compact ? 16 : 24),
            decoration: BoxDecoration(gradient: networkGradient(context, widget.network.brand)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SizedBox(
                    width: compact ? 240 : 340,
                    child: NetworkLogo(network: widget.network, header: true),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  !isLoading && errorMessage == null ? _count : '',
                  style: TextStyle(color: Colors.white, fontSize: compact ? 15 : 18),
                ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ...buildStateSlivers(),
        if (hasItems) buildFocusableGrid(items: items, onRefresh: updateItem),
      ],
    );
  }
}
