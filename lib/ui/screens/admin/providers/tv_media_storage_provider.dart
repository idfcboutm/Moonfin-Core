import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../../../../data/repositories/seerr_repository.dart';

// One host bind mount, exposed as /media in Jellyfin and /data in the
// download stack. Film and series root folders share its free space.
const tvMediaPath = '/mnt/data/jellyfin/media';

typedef TvDiskSpace = ({int free, int? total});

TvDiskSpace? tvFolderSpace(FolderStorageInfo? folder) {
  if (folder == null || folder.freeSpace < 0 || folder.totalSpace <= 0) {
    return null;
  }
  return (
    free: folder.freeSpace,
    total: folder.usedSpace < 0 ? null : folder.totalSpace,
  );
}

final tvMediaStorageProvider = FutureProvider.autoDispose
    .family<TvDiskSpace?, StorageInfo?>((ref, storage) async {
      // Jellyfin typically only reports application folders. Never substitute
      // the config or cache disk for a missing reading on the media mount.
      if (storage != null) {
        for (final folder in [
          storage.programDataFolder,
          storage.imageCacheFolder,
          storage.cacheFolder,
          storage.logFolder,
          storage.internalMetadataFolder,
          storage.transcodingTempFolder,
          storage.webFolder,
        ].nonNulls) {
          final path = folder.path;
          if (path == '/media' ||
              path.startsWith('/media/') ||
              path == tvMediaPath ||
              path.startsWith('$tvMediaPath/')) {
            final space = tvFolderSpace(folder);
            if (space != null) return space;
          }
        }
      }

      final di = GetIt.instance;
      if (!di.isRegistered<SeerrRepository>()) return null;
      var disposed = false;
      ref.onDispose(() => disposed = true);
      final repo = await di.getAsync<SeerrRepository>();
      if (disposed) return null;
      await repo.ensureInitialized();
      if (!repo.isAvailable) return null;

      for (final series in [false, true]) {
        if (disposed) return null;
        try {
          final servers = series
              ? await repo.getSonarrServers()
              : await repo.getRadarrServers();
          final candidates = servers.where((s) => !s.is4k);
          final server =
              candidates.where((s) => s.isDefault).firstOrNull ??
              candidates.firstOrNull;
          if (server == null || disposed) continue;
          final details = series
              ? await repo.getSonarrServerDetails(server.id)
              : await repo.getRadarrServerDetails(server.id);
          final name = series ? 'serien' : 'filme';
          for (final root in details.rootFolders) {
            final path = root.path.trim().replaceAll(RegExp(r'^/+|/+$'), '');
            if (path != 'data/$name' && '/$path' != '$tvMediaPath/$name') {
              continue;
            }
            final free = root.freeSpace;
            if (free == null || free < 0) continue;
            final total = root.totalSpace;
            return (
              free: free,
              total: total != null && total > 0 && total >= free ? total : null,
            );
          }
        } catch (_) {
          // Either service can independently report the same volume.
        }
      }
      return null;
    });
