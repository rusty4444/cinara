import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The application cache directory, or the temporary directory where the
/// platform has no such path.
///
/// LG's `path_provider_webos` does not implement `getApplicationCachePath`, so
/// the plain call throws there. The artwork cache opens this directory before
/// every download, which left the whole app without posters.
Future<Directory> appCacheDirectory() async {
  try {
    return await getApplicationCacheDirectory();
  } on UnimplementedError {
    return getTemporaryDirectory();
  }
}
