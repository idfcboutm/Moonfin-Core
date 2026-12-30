import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../../../../di/providers.dart';
import '../tv/tv_admin_access.dart';

final adminUsersListProvider = FutureProvider<List<ServerUser>>((ref) async {
  final client = GetIt.instance<MediaServerClient>();
  return client.adminUsersApi.getUsers();
});

final adminUserProvider =
    FutureProvider.family<ServerUser, String>((ref, userId) async {
  final client = GetIt.instance<MediaServerClient>();
  return client.adminUsersApi.getUserById(userId);
});

final adminLibrariesProvider =
    FutureProvider<List<VirtualFolderInfo>>((ref) async {
  final client = GetIt.instance<MediaServerClient>();
  return client.adminLibraryApi.getVirtualFolders();
});

/// The visible tasks (`isHidden=false`), kept current by the server's
/// ScheduledTasksInfo feed for as long as anything watches it.
final adminTasksProvider = StreamProvider.autoDispose<List<TaskInfo>>((ref) {
  return _liveFeed<TaskInfo>(
    ref,
    feed: 'ScheduledTasksInfo',
    load: () async {
      final data = await GetIt.instance<MediaServerClient>().adminTasksApi
          .getTasks(isHidden: false);
      return data.map(TaskInfo.fromJson).toList();
    },
    onPush: (event, current) => event is ScheduledTasksInfoMessage
        ? _keepNames(event.tasks.map(TaskInfo.fromJson).toList(), current)
        : null,
    merge: (loaded, pushed) => _keepNames(pushed, loaded),
  );
});

/// [pushed], with the name, description, category and order of each task
/// taken from [known]. Tasks [known] doesn't have go last, in pushed order.
List<TaskInfo> _keepNames(List<TaskInfo> pushed, List<TaskInfo> known) {
  final position = {for (final (i, task) in known.indexed) task.id: i};
  final byId = {for (final task in known) task.id: task};
  final merged = [
    for (final task in pushed)
      if (byId[task.id] case final earlier?)
        TaskInfo(
          id: task.id,
          name: earlier.name,
          key: task.key,
          description: earlier.description,
          category: earlier.category,
          state: task.state,
          currentProgressPercentage: task.currentProgressPercentage,
          lastExecutionResult: task.lastExecutionResult,
          triggers: task.triggers,
        )
      else
        task,
  ];
  int rank(TaskInfo task) => position[task.id] ?? known.length;
  mergeSort(merged, compare: (a, b) => rank(a).compareTo(rank(b)));
  return merged;
}

/// One task out of the live list, so its progress moves without polling.
final adminTaskProvider =
    Provider.autoDispose.family<AsyncValue<TaskInfo>, String>((ref, taskId) {
  final list = ref.watch(adminTasksProvider);
  final task = list.valueOrNull?.where((t) => t.id == taskId).firstOrNull;
  if (task != null) return AsyncData(task);
  if (!list.hasValue) {
    return list.hasError
        ? AsyncError(list.error!, list.stackTrace ?? StackTrace.current)
        : const AsyncLoading();
  }
  // Hidden tasks aren't in the feed, so ask for this one alone.
  return ref.watch(adminTaskByIdProvider(taskId));
});

final adminTaskByIdProvider =
    FutureProvider.autoDispose.family<TaskInfo, String>((ref, taskId) async {
  final client = GetIt.instance<MediaServerClient>();
  return TaskInfo.fromJson(await client.adminTasksApi.getTask(taskId));
});

/// The TV uses the same 95-second activity window for the initial list and
/// subsequent pushes. Other layouts keep their longer session history.
final adminSessionsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  final tv = usesTvAdmin;
  final endedBeforeLoad = <String>{};
  var pending = true;
  return _liveFeed<Map<String, dynamic>>(
    ref,
    feed: 'Sessions',
    load: () async {
      final rows = await GetIt.instance<MediaServerClient>().sessionApi.getSessions(
        activeWithinSeconds: tv ? 95 : 960,
      );
      pending = false;
      if (!tv) return rows;
      return mergeLiveSessions(
        const [],
        rows.where((s) => !endedBeforeLoad.contains(s['Id'])).toList(),
        null,
      );
    },
    onPush: (event, current) {
      if (tv && event is SessionEndedMessage) {
        if (pending) endedBeforeLoad.add(event.sessionId);
        return current.where((s) => s['Id'] != event.sessionId).toList();
      }
      if (event is! SessionsMessage) return null;
      final now = DateTime.now();
      if (tv) {
        // Don't keep stale remote-control targets on the shared display.
        current = current.where((session) {
          final seen = parseServerDate(session['LastActivityDate']);
          return seen != null && now.difference(seen).inSeconds <= 95;
        }).toList();
      }
      return mergeLiveSessions(current, event.sessions, now);
    },
    merge: (loaded, pushed) => mergeLiveSessions(loaded, pushed, null),
  );
});

/// Match a session by ID, including device changes, and replace a device's
/// former session on reconnect. A missing device ID is never a match. Only sessions
/// active in the last 95 s that play something or belong to a user count. A
/// null [now] skips that filter, for entries that were already filtered.
List<Map<String, dynamic>> mergeLiveSessions(
  List<Map<String, dynamic>> current,
  List<Map<String, dynamic>> pushed,
  DateTime? now,
) {
  final merged = [...current];
  for (final session in pushed) {
    if (now != null) {
      final last = parseServerDate(session['LastActivityDate']);
      final active =
          last != null && !last.isBefore(now.subtract(const Duration(seconds: 95)));
      if (!active ||
          (session['NowPlayingItem'] == null && session['UserId'] == null)) {
        continue;
      }
    }
    final id = session['Id'];
    final device = session['DeviceId'];
    bool matches(Map<String, dynamic> row) =>
        (id is String && id.isNotEmpty && row['Id'] == id) ||
        (device is String && device.isNotEmpty && row['DeviceId'] == device);
    final index = merged.indexWhere(matches);
    if (index == -1) {
      merged.add(session);
    } else {
      merged[index] = session;
      // The new ID and device may each replace a separate old row.
      for (var i = merged.length - 1; i > index; i--) {
        if (matches(merged[i])) merged.removeAt(i);
      }
    }
  }
  return merged;
}

/// A first load plus a server feed. A push that lands before the load answers
/// is kept: [merge] lays it over the loaded list (by default the push wins).
Stream<List<T>> _liveFeed<T>(
  Ref ref, {
  required String feed,
  required Future<List<T>> Function() load,
  required List<T>? Function(ServerWebSocketMessage event, List<T> current)
  onPush,
  List<T> Function(List<T> loaded, List<T> pushed)? merge,
}) {
  final socket = ref.watch(socketHandlerProvider);
  final controller = StreamController<List<T>>();
  var current = <T>[];
  var loaded = false;
  var pushed = false;

  final sub = socket.events.listen((event) {
    final next = onPush(event, current);
    if (next == null) return;
    current = next;
    pushed = true;
    if (loaded) controller.add(current);
  });
  socket.subscribe(feed);

  load().then(
    (items) {
      if (controller.isClosed) return;
      current = pushed ? (merge?.call(items, current) ?? current) : items;
      loaded = true;
      controller.add(current);
    },
    onError: (Object error, StackTrace stack) {
      if (controller.isClosed) return;
      // A push carries the whole list, so the next one replaces the error.
      loaded = true;
      if (pushed) {
        controller.add(current);
      } else {
        controller.addError(error, stack);
      }
    },
  );

  ref.onDispose(() {
    sub.cancel();
    socket.unsubscribe(feed);
    controller.close();
  });
  return controller.stream;
}

final adminInstalledPluginsProvider =
    FutureProvider<List<PluginInfo>>((ref) async {
  final client = GetIt.instance<MediaServerClient>();
  return client.adminPluginsApi.getInstalledPlugins();
});

final adminAvailablePackagesProvider =
    FutureProvider<List<PackageInfo>>((ref) async {
  final client = GetIt.instance<MediaServerClient>();
  return client.adminPluginsApi.getAvailablePackages();
});

final adminRepositoriesProvider =
    FutureProvider<List<RepositoryInfo>>((ref) async {
  final client = GetIt.instance<MediaServerClient>();
  return client.adminPluginsApi.getRepositories();
});

final adminDevicesProvider = FutureProvider<List<DeviceInfoDto>>((ref) async {
  final client = GetIt.instance<MediaServerClient>();
  return client.adminDevicesApi.getDevices();
});
