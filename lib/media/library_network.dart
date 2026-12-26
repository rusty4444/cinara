import 'ids.dart';
import 'library_query.dart';
import 'media_kind.dart';

class LibraryNetwork {
  final ServerId serverId;
  final String libraryId;
  final String key;
  final String title;

  const LibraryNetwork({required this.serverId, required this.libraryId, required this.key, required this.title});

  LibraryQuery shows(int offset, int limit) => LibraryQuery(
    kind: MediaKind.show,
    offset: offset,
    limit: limit,
    filters: [
      LibraryFilter(field: 'network', values: [key]),
    ],
  );
}
