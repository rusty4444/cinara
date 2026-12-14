/// Broad programme category used to colour-code the Live TV guide (#3290).
enum LiveTvProgramCategory { movie, sports, news, kids, other }

/// Category flags a backend reports directly (Jellyfin's `IsKids`,
/// `IsSports`, `IsNews`, `IsMovie`), or null when it reports none.
///
/// Jellyfin's own guide picks one in the order Kids > Sports > News > Movie,
/// and so does this.
LiveTvProgramCategory? categoryFromFlags({bool? isKids, bool? isSports, bool? isNews, bool? isMovie}) {
  if (isKids == true) return LiveTvProgramCategory.kids;
  if (isSports == true) return LiveTvProgramCategory.sports;
  if (isNews == true) return LiveTvProgramCategory.news;
  if (isMovie == true) return LiveTvProgramCategory.movie;
  return null;
}

/// Classify a programme from its type and genre tags (Plex EPG metadata).
///
/// Deliberately conservative: only genre names that unambiguously mean the
/// category count, so a family drama or an animated sitcom stays "other"
/// rather than being painted as kids' TV. Same precedence as
/// [categoryFromFlags]; a `movie` type is a movie whatever its genres say,
/// unless they mark it as kids' or sport.
LiveTvProgramCategory classifyLiveTvProgram({String? type, Iterable<String> genres = const []}) {
  final tags = [for (final genre in genres) genre.trim().toLowerCase()];
  bool any(bool Function(String tag) test) => tags.any(test);

  if (any(_isKidsGenre)) return LiveTvProgramCategory.kids;
  if (any(_isSportsGenre)) return LiveTvProgramCategory.sports;
  if (any(_isNewsGenre)) return LiveTvProgramCategory.news;
  if (type?.toLowerCase() == 'movie' || any((tag) => tag == 'movie' || tag == 'movies' || tag == 'film')) {
    return LiveTvProgramCategory.movie;
  }
  return LiveTvProgramCategory.other;
}

bool _isKidsGenre(String tag) =>
    tag == 'children' || tag == "children's" || tag == 'childrens' || tag == 'kids' || tag.startsWith('children');

const _sportsGenres = {
  'football',
  'soccer',
  'basketball',
  'baseball',
  'hockey',
  'ice hockey',
  'golf',
  'tennis',
  'cricket',
  'rugby',
  'rugby league',
  'rugby union',
  'australian rules football',
  'afl',
  'boxing',
  'cycling',
  'athletics',
};

bool _isSportsGenre(String tag) => tag.contains('sport') || _sportsGenres.contains(tag);

bool _isNewsGenre(String tag) => tag == 'news' || tag.startsWith('news') || tag == 'current affairs';
