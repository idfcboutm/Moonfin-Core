import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/viewmodels/seerr_requests_view_model.dart';
import 'package:moonfin/preference/seerr_preferences.dart';

SeerrServiceServer _server(int id, {bool is4k = false}) => SeerrServiceServer(
  id: id,
  name: 'Server $id',
  activeProfileId: 1,
  activeDirectory: '/media/',
  isDefault: id == 2,
  is4k: is4k,
);

class _Prefs extends Fake implements SeerrPreferences {
  @override
  String get requestsFilter => 'all';
  @override
  String hdMovieServerId = '1';
  @override
  String get hdMovieRootFolderId => '9';
  @override
  String get hdTvServerId => '';
  @override
  String get hdTvRootFolderId => '';
}

class _Repo extends Fake implements SeerrRepository {
  final moviesRead = <int>[];
  int permissions = SeerrPermission.request;
  int? bytes = 500;
  bool seriesOffline = false;
  Completer<void>? waiting;

  @override
  Future<void> ensureInitialized({bool force = false}) async {}

  @override
  Future<SeerrUser> getCurrentUser() async =>
      SeerrUser(id: 5, permissions: permissions);

  @override
  Future<SeerrRequestListResponse> getRequests({
    String? filter,
    String? sort,
    int? requestedBy,
    int limit = 50,
    int offset = 0,
  }) async => SeerrRequestListResponse(results: const []);

  @override
  Future<List<SeerrServiceServer>> getRadarrServers() async => [
    _server(1),
    _server(2),
    _server(3, is4k: true),
  ];

  @override
  Future<SeerrServiceServerDetails> getRadarrServerDetails(int serverId) async {
    moviesRead.add(serverId);
    await waiting?.future;
    return SeerrServiceServerDetails(
      server: _server(serverId, is4k: serverId == 3),
      rootFolders: [
        const SeerrRootFolder(id: 9, path: '/alternate', freeSpace: 100),
        SeerrRootFolder(id: 8, path: '/media', freeSpace: bytes),
      ],
    );
  }

  @override
  Future<List<SeerrServiceServer>> getSonarrServers() async {
    if (seriesOffline) throw Exception('unreachable');
    return [_server(4), _server(5, is4k: true)];
  }

  @override
  Future<SeerrServiceServerDetails> getSonarrServerDetails(int id) async =>
      SeerrServiceServerDetails(
        server: _server(id, is4k: id == 5),
        rootFolders: const [
          SeerrRootFolder(id: 1, path: '/media', freeSpace: 0),
        ],
      );
}

void main() {
  late _Repo repo;
  late _Prefs prefs;
  late SeerrRequestsViewModel vm;

  setUp(() {
    repo = _Repo();
    prefs = _Prefs();
    vm = SeerrRequestsViewModel(repo, prefs);
    addTearDown(vm.dispose);
  });

  test(
    'reads defaults and only exposes the permitted 4K destination',
    () async {
      repo.permissions |= SeerrPermission.request4kMovie;
      await vm.load();
      expect(await vm.storage, [
        (isTv: false, is4k: false, freeBytes: 500),
        (isTv: false, is4k: true, freeBytes: 500),
        (isTv: true, is4k: false, freeBytes: 0),
      ]);
      expect(repo.moviesRead, [2, 3]);
    },
  );

  test('saved folder IDs apply only to their own server', () async {
    repo.permissions |= SeerrPermission.requestAdvanced;
    await vm.load();
    expect((await vm.storage!).first.freeBytes, 100);
    prefs.hdMovieServerId = '999';
    await vm.refresh();
    expect((await vm.storage!).first.freeBytes, 500);
    expect(repo.moviesRead, [1, 2]);
  });

  test(
    'storage is lazy, does not delay the list and reloads on refresh',
    () async {
      repo.waiting = Completer<void>();
      expect(vm.storage, isNull);
      await vm.load();
      expect(repo.moviesRead, isEmpty);
      final pending = vm.storage;
      await vm.setSort('modified');
      expect(vm.storage, same(pending));
      repo.waiting!.complete();
      expect((await pending!).first.freeBytes, 500);
      repo.bytes = 400;
      await vm.refresh();
      expect((await vm.storage!).first.freeBytes, 400);
      expect(repo.moviesRead, [2, 2]);
    },
  );

  test(
    'missing or invalid space is unknown and does not break requests',
    () async {
      repo.seriesOffline = true;
      await vm.load();
      expect((await vm.storage!).first.freeBytes, 500);
      expect((await vm.storage!).last.freeBytes, isNull);
      for (final value in [-1, null]) {
        repo.bytes = value;
        await vm.refresh();
        expect((await vm.storage!).first.freeBytes, isNull);
        expect(vm.state.error, isNull);
      }
    },
  );
}
