import '../utils/json_utils.dart';

/// Subtitle stream ids a Plex transcode decision says the server will burn
/// into the picture.
///
/// The decision echoes the selected media entry with its streams; a burned
/// subtitle is a `streamType=3` stream whose `decision` is `burn` (some PMS
/// builds also flag it with `burn="1"`). Anything that is not a decision body
/// burns nothing.
Set<int> burnedSubtitleStreamIdsFromDecision(dynamic data) {
  if (data is! Map) return const {};
  final container = data['MediaContainer'];
  final metadata = container is Map ? container['Metadata'] : null;
  if (metadata is! List) return const {};
  final burned = <int>{};
  for (final item in metadata) {
    final media = item is Map ? item['Media'] : null;
    if (media is! List) continue;
    for (final entry in media) {
      final parts = entry is Map ? entry['Part'] : null;
      if (parts is! List) continue;
      for (final part in parts) {
        final streams = part is Map ? part['Stream'] : null;
        if (streams is! List) continue;
        for (final stream in streams) {
          if (stream is! Map) continue;
          if (flexibleInt(stream['streamType']) != 3) continue;
          final decision = stream['decision']?.toString().toLowerCase();
          final burnFlag = flexibleBool(stream['burn']);
          if (decision != 'burn' && !burnFlag) continue;
          final id = flexibleInt(stream['id']);
          if (id != null) burned.add(id);
        }
      }
    }
  }
  return burned;
}

/// Burned subtitle streams the client did not ask for (#2813).
///
/// The client asks for `subtitles=burn` only for the embedded track it wants
/// in the picture ([requestedBurnStreamId]); every other subtitle is either
/// off or rendered by the client from a sidecar. PMS still burns whatever the
/// part's stored server-side selection points at when it decides to, so a
/// text track the client is already drawing appeared twice, in two fonts,
/// and the burned copy could not be switched off. Anything returned here is
/// such a stale burn.
Set<int> unrequestedBurnedSubtitleStreamIds(Set<int> burned, {required int? requestedBurnStreamId}) {
  if (burned.isEmpty) return const {};
  return {
    for (final id in burned)
      if (id != requestedBurnStreamId) id,
  };
}
