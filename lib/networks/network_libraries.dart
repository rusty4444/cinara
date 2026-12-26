import '../media/media_kind.dart';
import '../media/media_library.dart';
import '../services/settings_service.dart';

Iterable<MediaLibrary> connectedShowLibraries(Iterable<MediaLibrary> libraries, List<String> online) =>
    libraries.where((library) => library.kind == MediaKind.show && online.contains(library.serverId));

bool networksVisible(Iterable<MediaLibrary> libraries, List<String> online) =>
    (SettingsService.instanceOrNull?.read(SettingsService.showNetworksInSidebar) ?? true) &&
    connectedShowLibraries(libraries, online).isNotEmpty;
