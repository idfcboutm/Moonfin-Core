import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:server_core/server_core.dart';

import '../../../l10n/app_localizations.dart';
import '../../util/error_message.dart';

class SeerrRequestActions extends StatefulWidget {
  const SeerrRequestActions({
    super.key,
    required this.tasks,
    required this.visible,
    required this.busy,
    required this.refreshing,
    required this.onRefresh,
  });

  final AdminTasksApi? tasks;
  final bool visible;
  final bool busy;
  final bool refreshing;
  final VoidCallback onRefresh;

  @override
  State<SeerrRequestActions> createState() => _SeerrRequestActionsState();
}

class _SeerrRequestActionsState extends State<SeerrRequestActions> {
  bool _scanning = false;
  bool _pendingRefresh = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(SeerrRequestActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pendingRefresh && !widget.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pendingRefresh && !widget.busy) _refresh();
      });
    }
  }

  void _refresh() {
    _pendingRefresh = widget.busy;
    if (!_pendingRefresh) widget.onRefresh();
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _scan() async {
    final api = widget.tasks;
    if (_scanning || api == null) return;
    setState(() => _scanning = true);
    final l = AppLocalizations.of(context);
    try {
      // Check immediately before starting, including scans started in Jellyfin.
      final tasks = await api.getTasks(isHidden: false);
      if (!mounted || widget.tasks == null) return;
      final raw = tasks.where((t) => t['Key'] == 'RefreshLibrary').firstOrNull;
      final task = raw == null ? null : TaskInfo.fromJson(raw);
      if (task == null || task.id.isEmpty) {
        _finish(l.libraryScanUnknown);
        return;
      }
      if (task.state == 'Idle') {
        await api.startTask(task.id);
        if (!mounted) return;
        _message(l.adminLibraryScanStarted);
      }
      _watch(task, 0);
    } catch (e) {
      if (mounted) _finish(l.adminScanFailed(describeError(e, l)));
    }
  }

  void _finish(String message) {
    setState(() => _scanning = false);
    _message(message);
  }

  // Poll only the selected task while a scan is in progress. A short scan
  // can finish before the first tick, so compare execution timestamps.
  void _watch(TaskInfo before, int idleChecks) {
    _timer = Timer(const Duration(seconds: 3), () async {
      final api = widget.tasks;
      if (api == null) return;
      final l = AppLocalizations.of(context);
      try {
        final task = TaskInfo.fromJson(await api.getTask(before.id));
        if (!mounted) return;
        if (task.state != 'Idle') {
          _watch(before, 0);
          return;
        }
        final result = task.lastExecutionResult;
        if (result == null ||
            result.endTime == before.lastExecutionResult?.endTime) {
          if (idleChecks < 3) {
            _watch(before, idleChecks + 1);
          } else {
            _finish(l.libraryScanUnknown);
          }
          return;
        }
        _finish(switch (result.status) {
          'Completed' => l.libraryScanCompleted,
          'Cancelled' => l.adminTaskResultCancelled,
          'Aborted' => l.adminTaskResultAborted,
          _ => l.adminTaskResultFailed,
        });
        if (result.status == 'Completed') _refresh();
      } catch (_) {
        if (mounted) _finish(l.libraryScanUnknown);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 760;
    Widget action(
      String label,
      IconData icon,
      bool loading,
      VoidCallback? tap,
    ) {
      final glyph = loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, size: 20);
      return wide
          ? TextButton.icon(onPressed: tap, icon: glyph, label: Text(label))
          : IconButton(tooltip: label, onPressed: tap, icon: glyph);
    }

    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
      },
      child: Wrap(
        spacing: 4,
        children: [
          action(
            l.refresh,
            Icons.refresh,
            widget.refreshing,
            widget.busy ? null : _refresh,
          ),
          if (widget.tasks != null)
            action(
              _scanning ? l.libraryScanRunning : l.adminScanAllLibraries,
              Icons.video_library_outlined,
              _scanning,
              _scanning ? null : _scan,
            ),
        ],
      ),
    );
  }
}
