import '../../preference/seerr_preferences.dart';
import '../repositories/seerr_repository.dart';
import '../services/seerr/seerr_api_models.dart';

/// A request destination, never a sum across potentially shared volumes.
typedef SeerrRequestSpace = ({bool isTv, bool is4k, int? freeBytes});

Future<List<SeerrRequestSpace>> loadSeerrRequestStorage(
  SeerrRepository repo,
  SeerrUser user,
  SeerrPreferences? prefs,
) async {
  final saved = user.hasAdvancedRequestPermission ? prefs : null;

  Future<List<SeerrRequestSpace>> readService({required bool isTv}) async {
    final List<SeerrServiceServer> servers;
    try {
      servers = isTv
          ? await repo.getSonarrServers()
          : await repo.getRadarrServers();
    } catch (_) {
      return [(isTv: isTv, is4k: false, freeBytes: null)];
    }

    Future<SeerrRequestSpace> readTarget(
      SeerrServiceServer server,
      int? folderId,
    ) async {
      int? bytes;
      try {
        final details = isTv
            ? await repo.getSonarrServerDetails(server.id)
            : await repo.getRadarrServerDetails(server.id);
        final roots = details.rootFolders;
        final path = _directory(details.server.activeDirectory);
        final folder =
            roots.where((f) => f.id == folderId).firstOrNull ??
            roots.where((f) => _directory(f.path) == path).firstOrNull ??
            (path.isEmpty && roots.length == 1 ? roots.single : null);
        bytes = folder?.freeSpace;
      } catch (_) {
        // A missing service must not hide space reported by the other one.
      }
      return (
        isTv: isTv,
        is4k: server.is4k,
        freeBytes: bytes != null && bytes >= 0 ? bytes : null,
      );
    }

    final targets = <Future<SeerrRequestSpace>>[];
    final allow4k = isTv ? user.canRequest4kTv : user.canRequest4kMovies;
    for (final is4k in [false, if (allow4k) true]) {
      final candidates = servers.where((s) => s.is4k == is4k);
      if (candidates.isEmpty) continue;
      final (serverId, folderId) = switch ((isTv, is4k)) {
        (false, false) => (saved?.hdMovieServerId, saved?.hdMovieRootFolderId),
        (false, true) => (
          saved?.fourKMovieServerId,
          saved?.fourKMovieRootFolderId,
        ),
        (true, false) => (saved?.hdTvServerId, saved?.hdTvRootFolderId),
        (true, true) => (saved?.fourKTvServerId, saved?.fourKTvRootFolderId),
      };
      final preferred = int.tryParse(serverId ?? '');
      final server =
          candidates.where((s) => s.id == preferred).firstOrNull ??
          candidates.where((s) => s.isDefault).firstOrNull ??
          candidates.first;
      // Folder IDs are scoped to one Radarr or Sonarr instance.
      targets.add(
        readTarget(
          server,
          preferred == null || server.id == preferred
              ? int.tryParse(folderId ?? '')
              : null,
        ),
      );
    }
    return Future.wait(targets);
  }

  final results = await Future.wait([
    readService(isTv: false),
    readService(isTv: true),
  ]);
  return results.expand((targets) => targets).toList();
}

String _directory(String path) =>
    path.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
