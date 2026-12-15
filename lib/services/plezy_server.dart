import 'cinara_build_config.dart';

/// Base URL of this build's own copy of `server/` (empty when it has none; see
/// [CinaraBuildConfig]): the tracker OAuth proxy (`/auth`), log
/// uploads (`/logs`) and Discord posters (`/posters`). Watch Together rooms
/// run on Open Watch Party relays, not here.
const String plezyServerBaseUrl = CinaraBuildConfig.serverUrl;
