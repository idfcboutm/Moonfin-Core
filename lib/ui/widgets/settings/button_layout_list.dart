import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../l10n/app_localizations.dart';
import '../../../preference/button_layout.dart';
import '../../../preference/user_preferences.dart';
import '../../../util/platform_detection.dart';
import 'arrange_list.dart';
import 'preference_tiles.dart';

/// One button a user can switch off and move within its row.
class ButtonLayoutEntry {
  const ButtonLayoutEntry({
    required this.id,
    required this.title,
    this.subtitle,
    required this.icon,
    this.canHide = true,
  });

  final String id;
  final String title;
  final String? subtitle;
  final IconData icon;

  /// A button the row always keeps. It still moves, it just has no switch.
  final bool canHide;
}

/// The rows of a settings screen that decides which buttons one row of the app
/// shows and in what order. A remote moves a button with left and right, a
/// pointer uses the arrows on each row.
///
/// A [ButtonLayout] without order preferences only switches things on and off,
/// so its rows keep the order they were declared in and offer no arrows.
class ButtonLayoutList extends StatefulWidget {
  const ButtonLayoutList({
    super.key,
    required ButtonLayout this.layout,
    required this.entries,
  }) : orderOnly = null,
       visibleIds = null;

  const ButtonLayoutList.orderOnly({
    super.key,
    required Preference<String> this.orderOnly,
    required this.entries,
    this.visibleIds,
  }) : layout = null;

  final ButtonLayout? layout;
  final Preference<String>? orderOnly;
  final Set<String>? visibleIds;
  final List<ButtonLayoutEntry> entries;

  @override
  State<ButtonLayoutList> createState() => _ButtonLayoutListState();
}

class _ButtonLayoutListState extends State<ButtonLayoutList> {
  final _focusNodes = <String, FocusNode>{};

  UserPreferences get _prefs => GetIt.instance<UserPreferences>();

  @override
  void dispose() {
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// Kept by id so a row holds on to its highlight while it travels.
  FocusNode _focusNodeFor(String id) =>
      _focusNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'buttonRow $id'));

  // Read straight from the store on every build and every write. The rows
  // share one preference, so a copy taken when a row was built goes stale as
  // soon as a neighbour writes, and the next write would undo the neighbour.
  Set<String> get _hidden => widget.layout?.hidden(_prefs) ?? const {};

  bool get _reorderable => widget.layout?.isReorderable ?? true;
  Preference<String> get _order =>
      widget.orderOnly ?? widget.layout!.orderPreference;

  List<ButtonLayoutEntry> get _orderedEntries =>
      ButtonLayout.sortByOrder(widget.entries, (e) => e.id, _prefs.get(_order));

  List<ButtonLayoutEntry> get _rows {
    if (!_reorderable) return widget.entries;
    final visible = widget.visibleIds;
    final ordered = _orderedEntries;
    return visible == null
        ? ordered
        : ordered.where((item) => visible.contains(item.id)).toList();
  }

  void _setShown(ButtonLayoutEntry entry, bool shown) {
    final ids = _hidden.toList();
    if (shown) {
      ids.remove(entry.id);
    } else if (!ids.contains(entry.id)) {
      ids.add(entry.id);
    }
    unawaited(_prefs.set(widget.layout!.hiddenPreference, ids.join(',')));
  }

  void _move(List<ButtonLayoutEntry> rows, int from, int to) {
    if (to < 0 || to >= rows.length) return;
    final ids = [for (final entry in rows) entry.id];
    ids.insert(to, ids.removeAt(from));
    // Hidden switches stay in the list. A temporarily unavailable button
    // (for example a Live TV action) keeps its stored slot as well.
    final visible = rows.map((row) => row.id).toSet();
    final slots = [for (final entry in _orderedEntries) entry.id];
    final previous = _prefs
        .get(_order)
        .split(',')
        .where((id) => id.isNotEmpty)
        .toList();
    for (final (i, id) in previous.indexed) {
      if (!slots.contains(id)) slots.insert(i.clamp(0, slots.length), id);
    }
    var index = 0;
    final saved = [
      for (final id in slots) visible.contains(id) ? ids[index++] : id,
    ];
    unawaited(
      _prefs
          .set(_order, saved.join(','))
          .then((_) => _keepUpWith(rows[from].id, movingUp: to < from)),
    );
  }

  /// A highlighted row that travels has to take the viewport and the traversal
  /// memory with it. Without the scroll the highlight walks off screen, and
  /// without clearing the memory the next press of up or down carries on from
  /// where the row used to sit.
  ///
  /// Called once the write lands, because that is what rebuilds the list, and
  /// the row has to be sitting in its new place before it can be scrolled to.
  void _keepUpWith(String id, {required bool movingUp}) {
    if (!mounted) return;
    final focused = FocusManager.instance.primaryFocus;
    final scope = focused?.nearestScope;
    final focusedContext = focused?.context;
    if (scope != null && focusedContext != null) {
      FocusTraversalGroup.maybeOf(focusedContext)?.invalidateScopeData(scope);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final rowContext = _focusNodes[id]?.context;
      if (rowContext == null || !rowContext.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          rowContext,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          alignmentPolicy: movingUp
              ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
              : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _prefs,
    builder: (context, _) {
      final hidden = _hidden;
      final rows = _rows;
      final orderOnly = widget.orderOnly != null;
      final l = AppLocalizations.of(context);

      List<Widget> buildRows(bool active) {
        return [
          for (final (index, entry) in rows.indexed)
            if (PlatformDetection.isTV)
              TvArrangeRow(
                key: ValueKey(entry.id),
                active: active,
                focusNode: _focusNodeFor(entry.id),
                leading: Icon(entry.icon),
                title: entry.title,
                subtitle: entry.subtitle,
                locked: !orderOnly && !entry.canHide,
                value: orderOnly || !entry.canHide
                    ? null
                    : !hidden.contains(entry.id),
                onSelect: orderOnly || !entry.canHide
                    ? null
                    : () => _setShown(entry, _hidden.contains(entry.id)),
                moveUp: index == 0 ? null : () => _move(rows, index, index - 1),
                moveDown: index == rows.length - 1
                    ? null
                    : () => _move(rows, index, index + 1),
              )
            else
              TvFocusHighlight(
                key: ValueKey(entry.id),
                builder: (context, focused) => Focus(
                  focusNode: _focusNodeFor(entry.id),
                  canRequestFocus: false,
                  skipTraversal: true,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    leading: buildSettingsLeadingIconShell(
                      context,
                      icon: Icon(entry.icon),
                      focused: focused,
                      iconColor: focused && settingsTileInvertsOnFocus
                          ? AppColors.black.withValues(alpha: 0.54)
                          : (Theme.of(context).iconTheme.color ??
                                AppColorScheme.onSurface),
                    ),
                    title: Text(entry.title),
                    subtitle: entry.subtitle != null
                        ? Text(entry.subtitle!)
                        : null,
                    titleAlignment: ListTileTitleAlignment.center,
                    onTap: !orderOnly && entry.canHide
                        ? () => _setShown(entry, _hidden.contains(entry.id))
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_reorderable) ...[
                          IconButton(
                            icon: const Icon(Icons.keyboard_arrow_up),
                            tooltip: l.moveUp,
                            onPressed: index == 0
                                ? null
                                : () => _move(rows, index, index - 1),
                          ),
                          IconButton(
                            icon: const Icon(Icons.keyboard_arrow_down),
                            tooltip: l.moveDown,
                            onPressed: index == rows.length - 1
                                ? null
                                : () => _move(rows, index, index + 1),
                          ),
                        ],
                        if (!orderOnly)
                          if (entry.canHide)
                            Switch.adaptive(
                              value: !hidden.contains(entry.id),
                              onChanged: (v) => _setShown(entry, v),
                            )
                          else
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12),
                              child: Icon(Icons.lock_outline, size: 18),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
        ];
      }

      if (_reorderable && PlatformDetection.isTV) {
        return TvArrangeList(canToggle: !orderOnly, rows: buildRows);
      }
      return Column(mainAxisSize: MainAxisSize.min, children: buildRows(false));
    },
  );
}
