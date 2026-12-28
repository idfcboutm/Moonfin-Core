import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../data/services/plugin_sync_service.dart';
import '../../../data/services/rating_icon_provider.dart';
import '../../../preference/user_preferences.dart';
import '../../../util/platform_detection.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/adaptive/adaptive_dialog.dart';
import '../../widgets/overlay_sheet.dart';
import '../../widgets/settings/arrange_list.dart';
import '../../widgets/settings/clean_settings_typography.dart';
import '../../widgets/settings/settings_preview_scope.dart';
import 'settings_app_bar.dart';
import '../../widgets/focus/request_initial_focus.dart';
import '../../../util/focus/scroll_utils.dart';

// The rating sources MDBList actually returns, plus the Jellyfin community
// rating ('stars') and the viewer's own rating ('personal'). Stored
// selections with unknown sources are ignored.
const _allSources = [
  'personal',
  'tomatoes',
  'tomatoes_audience',
  'imdb',
  'tmdb',
  'metacritic',
  'metacriticuser',
  'trakt',
  'letterboxd',
  'myanimelist',
  'rogerebert',
  'stars',
];

class _RatingItem {
  final String key;
  bool enabled;

  _RatingItem({required this.key, required this.enabled});
}

class RatingsConfigScreen extends StatefulWidget {
  const RatingsConfigScreen({super.key, this.settings});

  /// Which surface's settings this edits and resets. Null is the global set.
  final RatingSettings? settings;

  @override
  State<RatingsConfigScreen> createState() => _RatingsConfigScreenState();
}

class _RatingsConfigScreenState extends State<RatingsConfigScreen> {
  String _sourceLabel(String key, AppLocalizations l10n) => switch (key) {
    'tomatoes' => l10n.rottenTomatoesCritics,
    'tomatoes_audience' => l10n.rottenTomatoesAudience,
    'imdb' => l10n.imdb,
    'tmdb' => l10n.tmdb,
    'metacritic' => l10n.metacritic,
    'metacriticuser' => l10n.metacriticUser,
    'trakt' => l10n.trakt,
    'letterboxd' => l10n.letterboxd,
    'myanimelist' => l10n.myAnimeList,
    'stars' => l10n.communityRating,
    _ => RatingIconProvider.sourceDisplayName(key),
  };

  final _prefs = GetIt.instance<UserPreferences>();
  late final _settings = widget.settings ?? UserPreferences.detailsRatings;
  String _lastEnabledRatingsCsv = '';
  String _lastOrder = '';
  late List<_RatingItem> _items;
  final _nodesBySource = <String, FocusNode>{};
  FocusNode _nodeFor(_RatingItem item) => _nodesBySource.putIfAbsent(
    item.key,
    () => FocusNode(debugLabel: 'rating_${item.key}'),
  );
  final _restoreFocusNode = FocusNode(debugLabel: 'ratings_restore');

  @override
  void initState() {
    super.initState();
    _loadFromPrefs();
    _prefs.addListener(_onPrefsChanged);
  }

  @override
  void dispose() {
    _prefs.removeListener(_onPrefsChanged);
    for (final n in _nodesBySource.values) {
      n.dispose();
    }
    _restoreFocusNode.dispose();
    super.dispose();
  }

  void _onPrefsChanged() {
    if (!mounted) return;
    if (_prefs.get(_settings.sources) == _lastEnabledRatingsCsv &&
        _prefs.get(_settings.sourceOrder) == _lastOrder) {
      return;
    }
    setState(_loadFromPrefs);
  }

  void _loadFromPrefs() {
    _lastEnabledRatingsCsv = _prefs.get(_settings.sources);
    _lastOrder = _prefs.get(_settings.sourceOrder);
    final enabled = _lastEnabledRatingsCsv
        .split(',')
        .where(_allSources.contains)
        .toSet();
    final order = {
      ..._lastOrder.split(',').where(_allSources.contains),
      ..._allSources,
    };
    // A legacy profile only tells us the relative order of active sources.
    // Replace those slots in sequence without displacing any inactive row.
    final active = enabled.toList();
    var next = 0;
    _items = [
      for (final id in order)
        if (enabled.contains(id))
          _RatingItem(key: active[next++], enabled: true)
        else
          _RatingItem(key: id, enabled: false),
    ];
  }

  Future<void> _save() async {
    _lastEnabledRatingsCsv = _items
        .where((i) => i.enabled)
        .map((i) => i.key)
        .join(',');
    _lastOrder = _items.map((i) => i.key).join(',');
    await _prefs.batchNotifications(() async {
      await Future.wait([
        _prefs.set(_settings.sources, _lastEnabledRatingsCsv),
        _prefs.set(_settings.sourceOrder, _lastOrder),
      ]);
    });
    final syncService = GetIt.instance<PluginSyncService>();
    if (syncService.pluginAvailable) {
      await syncService.pushSettings(GetIt.instance<MediaServerClient>());
    }
  }

  Future<void> _resetToDefaults() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showFocusRestoringDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text(l10n.resetRatingsTitle),
        content: Text(l10n.resetRatingsDescription),
        actions: [
          // Focused on open, so a remote lands on the harmless action rather
          // than on the dialog scope, where the first press would go on waking
          // focus up instead of moving between the two.
          adaptiveDialogAction(
            onPressed: () => Navigator.pop(dialogContext, false),
            autofocus: true,
            focusRingColor: AppColorScheme.accent,
            child: Text(l10n.cancel),
          ),
          adaptiveDialogAction(
            onPressed: () => Navigator.pop(dialogContext, true),
            isDestructive: true,
            focusRingColor: AppColorScheme.accent,
            child: Text(l10n.reset),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _prefs.batchNotifications(() async {
      // Every ratings setting of this surface, including the ones the parent
      // screen shows, so the reset covers the whole set rather than just the
      // source list.
      for (final pref in _settings.all) {
        await _prefs.removePreference(pref);
      }
    });

    if (!mounted) return;
    setState(_loadFromPrefs);

    // Forced, because a reset has to overwrite whatever the server holds. A
    // plain push is skipped when the payload matches what this device sent
    // last, which is exactly the case when the settings were already default.
    final syncService = GetIt.instance<PluginSyncService>();
    if (syncService.pluginAvailable) {
      await syncService.pushSettings(
        GetIt.instance<MediaServerClient>(),
        force: true,
      );
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.ratingsReset)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return withCleanSettingsTypography(
      context,
      RequestInitialFocus(
        targetNode: PlatformDetection.isTV
            ? (_items.isNotEmpty ? _nodeFor(_items.first) : _restoreFocusNode)
            : null,
        child: Scaffold(
          appBar: buildSettingsAppBar(
            context,
            Text(l10n.ratings),
            actions: [
              IconButton(
                focusNode: _restoreFocusNode,
                style: IconButton.styleFrom(
                  focusColor: AppColorScheme.accent.withValues(alpha: 0.18),
                ),
                icon: const Icon(Icons.restore),
                tooltip: l10n.resetToDefaults,
                onPressed: _resetToDefaults,
              ),
            ],
          ),
          body: SettingsPreviewReporter(
            describe: () => SettingsPreviewEntry(
              prefKey: _settings.sources.key,
              title: l10n.ratingSources,
              description: l10n.ratingSourcesDescription,
            ),
            child: PlatformDetection.isTV
                ? _buildTvList(l10n)
                : _buildReorderableList(l10n),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(AppLocalizations l10n) {
    return ListTile(
      leading: const Icon(Icons.reorder),
      title: Text(l10n.ratingSources),
      subtitle: Text(l10n.ratingSourcesDescription),
    );
  }

  Widget _buildReorderableList(AppLocalizations l10n) {
    return ListView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).padding.bottom + 16,
      ),
      children: [
        _buildHeader(l10n),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _items.length,
          buildDefaultDragHandles: false,
          onReorderItem: _moveItemTo,
          itemBuilder: (context, index) {
            final item = _items[index];
            return _ReorderableTile(
              key: ValueKey(item.key),
              focusNode: _nodeFor(item),
              label: _sourceLabel(item.key, l10n),
              enabled: item.enabled,
              isFirst: index == 0,
              isLast: index == _items.length - 1,
              trailing: ReorderableDragStartListener(
                index: index,
                child: Icon(
                  Icons.drag_handle,
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.7),
                ),
              ),
              onToggle: (enabled) => _toggleRatingItem(index, enabled),
              onMoveUp: () => _moveItemTo(index, index - 1),
              onMoveDown: () => _moveItemTo(index, index + 1),
            );
          },
        ),
      ],
    );
  }

  Widget _buildTvList(AppLocalizations l10n) => ListView(
    children: [
      _buildHeader(l10n),
      TvArrangeList(
        rows: (active) => [
          for (final (index, item) in _items.indexed)
            TvArrangeRow(
              key: ValueKey(item.key),
              focusNode: _nodeFor(item),
              active: active,
              title: _sourceLabel(item.key, l10n),
              value: item.enabled,
              onSelect: () => _toggleRatingItem(index, !item.enabled),
              moveUp: index == 0 ? null : () => _moveItemTo(index, index - 1),
              moveDown: index == _items.length - 1
                  ? null
                  : () => _moveItemTo(index, index + 1),
            ),
        ],
      ),
    ],
  );

  void _toggleRatingItem(int index, bool enabled) {
    setState(() => _items[index].enabled = enabled);
    unawaited(_save());
  }

  void _focusItemAndEnsureVisible(int index) {
    focusItemAndEnsureVisible(
      isMounted: () => mounted,
      focusNodes: _items.map(_nodeFor).toList(),
      index: index,
    );
  }

  void _moveItemTo(int index, int newIndex) {
    if (newIndex < 0 || newIndex >= _items.length || index == newIndex) return;
    setState(() {
      final item = _items.removeAt(index);
      _items.insert(newIndex, item);
    });
    unawaited(_save());
    if (!PlatformDetection.isTV) _focusItemAndEnsureVisible(newIndex);
  }
}

class _ReorderableTile extends StatefulWidget {
  final FocusNode focusNode;
  final String label;
  final bool enabled;
  final bool isFirst;
  final bool isLast;
  final Widget? trailing;
  final ValueChanged<bool> onToggle;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  const _ReorderableTile({
    super.key,
    required this.focusNode,
    required this.label,
    required this.enabled,
    required this.isFirst,
    required this.isLast,
    this.trailing,
    required this.onToggle,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  @override
  State<_ReorderableTile> createState() => _ReorderableTileState();
}

class _ReorderableTileState extends State<_ReorderableTile> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focused = widget.focusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant _ReorderableTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hasFocus = widget.focusNode.hasFocus;
    if (_focused != hasFocus) {
      _focused = hasFocus;
    }
  }

  void _ensureFocusedTileVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focused) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        alignment: 0.2,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bg = _focused
        ? colorScheme.primary.withValues(alpha: 0.18)
        : Colors.transparent;

    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) {
        if (_focused != f && mounted) {
          setState(() => _focused = f);
        }
        if (f) {
          _ensureFocusedTileVisible();
        }
      },
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            !widget.isFirst) {
          widget.onMoveUp();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            !widget.isLast) {
          widget.onMoveDown();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter) {
          widget.onToggle(!widget.enabled);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        color: bg,
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            onTap: () => widget.onToggle(!widget.enabled),
            leading: Icon(
              widget.enabled ? Icons.check_box : Icons.check_box_outline_blank,
              color: widget.enabled ? colorScheme.primary : null,
            ),
            title: Text(widget.label),
            trailing: widget.trailing,
          ),
        ),
      ),
    );
  }
}
