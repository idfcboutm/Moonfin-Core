import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../navigation/destinations.dart';
import '../providers/admin_status_providers.dart';
import '../providers/admin_media_analytics_provider.dart';
import '../widgets/admin_media_summary_section.dart';
import '../providers/admin_user_providers.dart';
import '../widgets/active_sessions_card.dart';
import '../widgets/activity_log_card.dart';
import '../widgets/server_actions_card.dart';
import '../providers/tv_media_storage_provider.dart';
import '../widgets/admin_form_styles.dart';
import '../widgets/server_info_card.dart';
import '../widgets/server_paths_card.dart';
import '../widgets/session_detail_sheet.dart';
import 'tv_admin_dialog.dart';
import 'tv_admin_info_dialog.dart';

String? tvUptime(Map<String, dynamic> info, DateTime now) {
  final start = parseServerDate(
    info['StartupTime'] ?? info['ServerStartTime'] ?? info['StartTimeUtc'],
  );
  final seconds = info['UptimeSeconds'];
  final duration = seconds is num && seconds.isFinite
      ? Duration(seconds: seconds.floor())
      : start == null
      ? null
      : now.difference(start);
  if (duration == null || duration.isNegative) return null;
  final hours = duration.inHours.remainder(24);
  final minutes = duration.inMinutes.remainder(60);
  return [
    if (duration.inDays > 0) '${duration.inDays} d',
    if (duration.inHours > 0) '$hours h',
    '$minutes min',
  ].join(' ');
}

String _capacity(int n, String locale) {
  const gb = 1024 * 1024 * 1024;
  if (n >= gb * 1024) {
    return '${NumberFormat('0.00', locale).format(n / gb / 1024)} TiB';
  }
  final format = NumberFormat('0.0', locale);
  if (n < gb) return '${format.format(n / 1024 / 1024)} MiB';
  return '${format.format(n / gb)} GiB';
}

class TvAdminDashboard extends ConsumerWidget {
  const TvAdminDashboard({
    super.key,
    required this.client,
    required this.system,
    required this.storage,
    required this.refresh,
    required this.controller,
    this.refreshing = false,
    this.refreshError,
  });
  final MediaServerClient client;
  final Map<String, dynamic> system;
  final StorageInfo? storage;
  final VoidCallback refresh;
  final bool refreshing;
  final String? refreshError;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final l = AppLocalizations.of(context);
    final activity = ref.watch(adminDashboardActivityProvider);
    final alerts = ref.watch(adminDashboardAlertsProvider);
    final uptime = tvUptime(system, DateTime.now());
    final server = system['ServerName']?.toString() ?? 'Jellyfin';
    final version = system['Version']?.toString() ?? l.tvAdminUnknown;
    void details({bool mediaFirst = false}) => showAdminDialog<void>(
      context: context,
      builder: (ctx) {
        final media = adminSection(
          ctx,
          title: l.tvAdminMediaStorage,
          icon: Icons.video_library_outlined,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: _MediaSpace(storage, detailed: true),
            ),
          ],
        );
        return TvAdminInfoDialog(
          title: l.tvAdminStorage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (mediaFirst) media,
              ServerInfoCard(systemInfo: system),
              if (!mediaFirst) media,
              if (storage != null) ServerPathsCard(storageInfo: storage!),
            ],
          ),
        );
      },
    );
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(26, 14, 26, 38),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          server,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Icon(Icons.circle, size: 9, color: c.primary),
                      const SizedBox(width: 6),
                      Text(
                        l.tvAdminOnline,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: c.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Jellyfin $version   ·   ${l.tvAdminUptime}  ${uptime ?? l.tvAdminUnknown}',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: details,
              icon: const Icon(Icons.dns_outlined, size: 19),
              label: Text(l.adminServerInfo),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: refresh,
              tooltip: l.refresh,
              icon: refreshing
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        if (refreshError != null)
          Text(l.adminDashboardLoadFailed, style: TextStyle(color: c.error)),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(flex: 6, child: _Sessions()),
            const SizedBox(width: 18),
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Surface(
                    onTap: details,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Heading(Icons.storage_rounded, l.tvAdminStorage),
                        const SizedBox(height: 12),
                        _DiskSpace(tvFolderSpace(storage?.programDataFolder)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _Surface(
                    onTap: () => details(mediaFirst: true),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Heading(
                          Icons.video_library_outlined,
                          l.tvAdminMediaStorage,
                        ),
                        const SizedBox(height: 12),
                        _MediaSpace(storage),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const _Tasks(),
                  const SizedBox(height: 14),
                  _Updates(system),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (activity.hasError)
          Text(l.adminActivityLoadFailed(l.tvAdminUnknown))
        else if (activity.hasValue)
          ActivityLogCard(
            title: l.adminRecentActivity,
            icon: Icons.history,
            entries: activity.requireValue.items,
            onOpen: () =>
                context.push('${Destinations.adminActivity}?useractivity=true'),
          ),
        if (alerts.valueOrNull?.items.isNotEmpty == true)
          ActivityLogCard(
            title: l.adminDashboardAlerts,
            icon: Icons.notifications_outlined,
            entries: alerts.requireValue.items,
            showOverview: false,
            onOpen: () => context.push(
              '${Destinations.adminActivity}?useractivity=false',
            ),
          ),
        ServerActionsCard(client: client, canRestart: true),
        Consumer(
          builder: (context, ref, _) => ref
              .watch(adminMediaSummaryProvider)
              .when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => TextButton(
                  onPressed: () => ref.invalidate(adminMediaSummaryProvider),
                  child: Text(l.adminMediaTotalsError),
                ),
                data: (summary) => AdminMediaSummarySection(
                  summary: summary,
                  onOpenAnalytics: () =>
                      context.push(Destinations.adminAnalytics),
                ),
              ),
        ),
      ],
    );
  }
}

class _MediaSpace extends ConsumerWidget {
  const _MediaSpace(this.storage, {this.detailed = false});
  final StorageInfo? storage;
  final bool detailed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context);
    final reading = ref.watch(tvMediaStorageProvider(storage));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (reading.isLoading && !reading.hasValue)
          const SizedBox(
            height: 32,
            child: Center(child: LinearProgressIndicator()),
          )
        else if (detailed && reading.valueOrNull == null)
          Text(l.tvAdminMediaStorageUnavailable)
        else
          _DiskSpace(reading.valueOrNull),
        const SizedBox(height: 6),
        Text(
          tvMediaPath,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _DiskSpace extends StatelessWidget {
  const _DiskSpace(this.space);
  final TvDiskSpace? space;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context);
    final disk = space;
    if (disk == null) return Text(l.tvAdminUnknown);
    final total = disk.total;
    final fraction = total == null ? 0.0 : (total - disk.free) / total;
    String capacity(int n) => _capacity(n, l.localeName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${capacity(disk.free)} ${l.tvAdminFree}',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (total != null) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: fraction,
            minHeight: 7,
            borderRadius: AppRadius.circular(4),
          ),
          const SizedBox(height: 8),
          Text(
            '${capacity(total - disk.free)} / ${capacity(total)} ${l.tvAdminUsed}  ·  ${(fraction * 100).round()} %',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child, this.onTap, this.focusNode});
  final FocusNode? focusNode;
  final Widget child;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.circular(16),
        side: BorderSide(color: c.onSurface.withValues(alpha: .12)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        focusNode: focusNode,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: child,
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.icon, this.title);
  final IconData icon;
  final String title;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, color: theme.colorScheme.primary, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Icon(
          Icons.chevron_right,
          size: 19,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ],
    );
  }
}

class _Tasks extends ConsumerWidget {
  const _Tasks();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final tasks = ref.watch(adminTasksProvider);
    final running = tasks.valueOrNull
        ?.where((t) => t.state == 'Running' || t.state == 'Cancelling')
        .toList();
    final failed = tasks.valueOrNull
        ?.where((t) => t.lastExecutionResult?.status == 'Failed')
        .toList();
    return _Surface(
      onTap: () => context.push(Destinations.adminTasks),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Heading(Icons.schedule, l.adminDrawerScheduledTasks),
          const SizedBox(height: 10),
          if (running == null || failed == null)
            Text(tasks.hasError ? l.tvAdminUnknown : '…')
          else ...[
            Text(
              '${l.tvAdminTasks}  ${running.length}    ·    ${l.tvAdminFailed}  ${failed.length}',
            ),
            for (final task in running.take(2)) ...[
              const SizedBox(height: 8),
              Text(
                [
                  task.name,
                  if (task.currentProgressPercentage case final pct?)
                    '${pct.round()} %',
                ].join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (task.currentProgressPercentage case final pct?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: LinearProgressIndicator(
                    value: (pct / 100).clamp(0, 1),
                  ),
                ),
            ],
            for (final task in failed.take(2))
              Text(
                task.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ],
      ),
    );
  }
}

class _Updates extends ConsumerWidget {
  const _Updates(this.system);
  final Map<String, dynamic> system;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final summary = ref.watch(adminNotificationSummaryProvider).valueOrNull;
    final failed =
        ref.watch(adminInstalledPluginsProvider).hasError ||
        ref.watch(adminAvailablePackagesProvider).hasError;
    return _Surface(
      onTap: () => context.push(Destinations.adminPlugins),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Heading(Icons.extension_outlined, l.adminDrawerPlugins),
          const SizedBox(height: 8),
          if (system['HasPendingRestart'] == true) Text(l.adminRestartPending),
          if (system['HasUpdateAvailable'] == true ||
              system['UpdateAvailable'] == true)
            Text(l.tvAdminUpdate),
          if (failed || summary == null)
            Text(failed ? l.tvAdminAvailability : '…')
          else ...[
            Text(l.adminPluginUpdatesAvailable(summary.pluginUpdateCount)),
            if (summary.hasRestartPendingPlugins)
              Text(
                l.adminPluginsRequiringRestart(
                  summary.restartPendingPluginCount,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Sessions extends ConsumerStatefulWidget {
  const _Sessions();
  @override
  ConsumerState<_Sessions> createState() => _SessionsState();
}

class _SessionsState extends ConsumerState<_Sessions> {
  final _nodes = <String, FocusNode>{};
  List<String> _order = const [];

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  // Scroll only when the old card has moved out of the viewport. Never
  // steal focus from an overlay or reset the scroll position on a tick.
  void _showCard(int index, {required bool restore}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (_order.isEmpty) {
        if (restore) FocusScope.of(context).nextFocus();
        return;
      }
      final node = _nodes[_order[index.clamp(0, _order.length - 1)]];
      if (node == null ||
          node.context?.mounted != true ||
          !node.canRequestFocus) {
        return;
      }
      if (restore) node.requestFocus();
      if (!restore && !node.hasPrimaryFocus) return;
      final position = Scrollable.maybeOf(node.context!)?.position;
      final object = node.context!.findRenderObject();
      if (position == null || object == null || !object.attached) return;
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ]) {
        position.ensureVisible(object, alignmentPolicy: policy);
      }
    });
  }

  void _syncCards(List<String> next) {
    final oldIndex = _order.indexWhere(
      (id) => _nodes[id]?.hasPrimaryFocus == true,
    );
    if (oldIndex >= 0) {
      final nextIndex = next.indexOf(_order[oldIndex]);
      if (oldIndex != nextIndex) {
        _showCard(nextIndex < 0 ? oldIndex : nextIndex, restore: nextIndex < 0);
      }
    }
    for (final id in _order.where((id) => !next.contains(id))) {
      final removed = _nodes.remove(id);
      WidgetsBinding.instance.addPostFrameCallback((_) => removed?.dispose());
    }
    _order = next;
    for (final id in next) {
      _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'Admin session'));
    }
  }

  Future<void> _open(Map<String, dynamic> session) async {
    final id = session['Id'] as String;
    final index = _order.indexOf(id);
    await showAdminDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface.withValues(alpha: 1),
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 22),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 780,
          child: SessionDetailSheet(session: session),
        ),
      ),
    );
    if (!mounted) return;
    final current = _order.indexOf(id);
    _showCard(current < 0 ? index : current, restore: true);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final sessions = ref.watch(adminSessionsProvider);
    if (sessions.hasError) {
      return _Surface(
        onTap: () => ref.invalidate(adminSessionsProvider),
        child: Text('${l.adminSessionsLoadFailed}  ·  ${l.retry}'),
      );
    }
    if (!sessions.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    // A row without an addressable session cannot safely open a remote.
    final all = sessions.requireValue.where(
      (s) => s['Id'] is String && (s['Id'] as String).isNotEmpty,
    );
    final users = all
        .map((s) => s['UserId'])
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .toSet();
    final playing = all.where((s) => s['NowPlayingItem'] != null);
    final ordered = [
      ...playing,
      ...all.where((s) => s['NowPlayingItem'] == null),
    ];
    _syncCards(ordered.map((s) => s['Id']).whereType<String>().toList());
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10, top: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l.adminActiveSessions,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '${l.tvAdminUsers}  ${users.length}   ·   ${l.tvAdminPlaying}  ${playing.length}',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        if (all.isEmpty) _Surface(child: Text(l.adminNoActiveSessions)),
        for (final s in ordered)
          Padding(
            key: s['Id'] == null ? null : ValueKey(s['Id']),
            padding: const EdgeInsets.only(bottom: 12),
            child: SizeChangedLayoutNotifier(
              child: _Session(s, _nodes[s['Id']], () => _open(s)),
            ),
          ),
      ],
    );
  }
}

class _Session extends StatelessWidget {
  const _Session(this.data, this.focusNode, this.onOpen);
  final VoidCallback onOpen;
  final Map<String, dynamic> data;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final item = data['NowPlayingItem'] as Map?;
    final play = data['PlayState'] as Map?;
    final rate =
        ((data['TranscodingInfo'] as Map?)?['Bitrate'] ??
                item?['Bitrate'] ??
                item?['BitRate'])
            as num?;
    final ticks = play?['PositionTicks'] as num?;
    final total = item?['RunTimeTicks'] as num?;
    final progress = (ticks == null || total == null || total <= 0)
        ? null
        : (ticks / total).clamp(0.0, 1.0);
    final method = tvPlayMethod(data);
    final paused = play?['IsPaused'] == true;
    final device = [
      data['Client'],
      data['DeviceName'],
    ].whereType<String>().toSet().join('  ·  ');
    return _Surface(
      focusNode: focusNode,
      onTap: focusNode == null ? null : onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: c.primaryContainer,
                child: Icon(
                  item == null
                      ? Icons.devices
                      : paused
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: c.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data['UserName']?.toString() ?? l.unknown,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      device,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
          if (item != null) ...[
            const SizedBox(height: 9),
            Text(
              [
                item['SeriesName'],
                item['Name'],
              ].whereType<String>().join('  ·  '),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (paused) l.paused,
                if (method != null)
                  playMethodLabel(method, l)
                else
                  l.tvAdminUnknown,
                if (rate != null && rate > 0)
                  '${(rate / 1000000).toStringAsFixed(1)} Mbit/s',
              ].join('   ·   '),
              style: theme.textTheme.bodyLarge?.copyWith(color: c.primary),
            ),
            if (progress != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      borderRadius: AppRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text('${(progress * 100).round()} %'),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}
