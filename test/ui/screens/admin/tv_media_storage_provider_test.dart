import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/ui/screens/admin/providers/tv_media_storage_provider.dart';
import 'package:server_core/server_core.dart'
    show StorageInfo, FolderStorageInfo;

class _Seerr extends Mock implements SeerrRepository {}

void main() {
  const server = SeerrServiceServer(
    id: 1,
    name: 'HD',
    isDefault: true,
    activeProfileId: 1,
    activeDirectory: '/data/filme',
  );
  const appStorage = StorageInfo(
    programDataFolder: FolderStorageInfo(path: '/config', freeSpace: 90),
    cacheFolder: FolderStorageInfo(path: '/media-cache', freeSpace: 80),
  );
  late _Seerr repo;
  late ProviderContainer container;
  Future<TvDiskSpace?> read([StorageInfo? storage = appStorage]) =>
      container.read(tvMediaStorageProvider(storage).future);

  setUp(() {
    container = ProviderContainer();
    repo = _Seerr();
    GetIt.instance.registerLazySingletonAsync<SeerrRepository>(
      () async => repo,
    );
    when(() => repo.ensureInitialized()).thenAnswer((_) async {});
    when(() => repo.isAvailable).thenReturn(true);
    when(() => repo.getRadarrServers()).thenAnswer((_) async => [server]);
    when(() => repo.getSonarrServers()).thenAnswer((_) async => [server]);
  });
  tearDown(() async {
    container.dispose();
    await GetIt.instance.reset();
  });

  test('uses a matching Jellyfin folder without connecting to Seerr', () async {
    expect(
      await read(
        const StorageInfo(
          internalMetadataFolder: FolderStorageInfo(
            path: '/media/metadata',
            freeSpace: 4,
            usedSpace: 16,
          ),
        ),
      ),
      (free: 4, total: 20),
    );
    verifyNever(() => repo.ensureInitialized());
  });

  test('counts the media disk once and ignores other roots', () async {
    when(() => repo.getRadarrServerDetails(1)).thenAnswer(
      (_) async => const SeerrServiceServerDetails(
        server: server,
        rootFolders: [
          SeerrRootFolder(id: 1, path: '/data2/filme', freeSpace: 30),
          SeerrRootFolder(
            id: 2,
            path: '/data/filme/',
            freeSpace: 8,
            totalSpace: 32,
          ),
        ],
      ),
    );
    expect(await read(), (free: 8, total: 32));
    verifyNever(() => repo.getSonarrServers());
  });

  test(
    'uses Sonarr if Radarr fails, including a full disk without total',
    () async {
      when(() => repo.getRadarrServers()).thenThrow(StateError('unavailable'));
      when(() => repo.getSonarrServerDetails(1)).thenAnswer(
        (_) async => const SeerrServiceServerDetails(
          server: server,
          rootFolders: [
            SeerrRootFolder(id: 1, path: 'data/serien', freeSpace: 0),
          ],
        ),
      );
      expect(await read(null), (free: 0, total: null));
    },
  );

  test('drops impossible totals and refreshes the available space', () async {
    var free = 12;
    when(() => repo.getRadarrServerDetails(1)).thenAnswer(
      (_) async => SeerrServiceServerDetails(
        server: server,
        rootFolders: [
          SeerrRootFolder(
            id: 1,
            path: '$tvMediaPath/filme',
            freeSpace: free,
            totalSpace: 5,
          ),
        ],
      ),
    );
    expect(await read(), (free: 12, total: null));
    free = 4;
    container.invalidate(tvMediaStorageProvider);
    expect(await read(), (free: 4, total: 5));
  });

  test(
    'never substitutes the server disk for missing media readings',
    () async {
      when(() => repo.getRadarrServerDetails(1)).thenAnswer(
        (_) async => const SeerrServiceServerDetails(
          server: server,
          rootFolders: [
            SeerrRootFolder(id: 1, path: '/data/filme', freeSpace: -1),
            SeerrRootFolder(id: 2, path: '/mnt/backup', freeSpace: 9),
          ],
        ),
      );
      when(() => repo.getSonarrServers()).thenAnswer((_) async => []);
      expect(await read(), isNull);
    },
  );
}
