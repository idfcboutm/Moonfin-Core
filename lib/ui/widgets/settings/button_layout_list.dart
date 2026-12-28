import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../l10n/app_localizations.dart';
import '../../../preference/button_layout.dart';
import '../../../preference/user_preferences.dart';
import '../../../util/extensions.dart';
import '../../../util/focus/dpad_keys.dart';
import '../../../util/platform_detection.dart';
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
    this.groupHiddenAtEnd = true,
  }) : orderOnly = null, visibleIds = null;

  const ButtonLayoutList.orderOnly({
    super.key,
    required Preference<String> this.orderOnly,
    required this.entries,
    this.visibleIds,
  }) : layout = null, groupHiddenAtEnd = false;

  final ButtonLayout? layout;
  final Preference<String>? orderOnly;
  final Set<String>? visibleIds;
  final List<ButtonLayoutEntry> entries;
  final bool groupHiddenAtEnd;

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
  Preference<String> get _order => widget.orderOnly ?? widget.layout!.orderPreference;

  bool get _groupHidden => _reorderable && widget.groupHiddenAtEnd;

  List<ButtonLayoutEntry> get _orderedEntries =>
      ButtonLayout.sortByOrder(widget.entries, (e) => e.id, _prefs.get(_order));

  List<ButtonLayoutEntry> _rows(Set<String> hidden) {
    if (!_reorderable) return widget.entries;
    final ordered = _orderedEntries;
    final visible = widget.visibleIds;
    if (visible != null) {
      return ordered.where((entry) => visible.contains(entry.id)).toList();
    }
    if (!_groupHidden) return ordered;
    return ordered.sortedEnabledAboveDisabled((e) => !hidden.contains(e.id));
  }

  void _setShown(ButtonLayoutEntry entry, bool shown) {
    final ids = _hidden.toList();
    if (shown) {
      ids.remove(entry.id);
    } else if (!ids.contains(entry.id)) {
      ids.add(entry.id);
    }
    final saved = _prefs.set(widget.layout!.hiddenPreference, ids.join(','));
    if (_groupHidden) {
      unawaited(saved.then((_) => _keepUpWith(entry.id, movingUp: shown)));
    } else {
      unawaited(saved);
    }
  }

  void _move(List<ButtonLayoutEntry> rows, int from, int to) {
    if (to < 0 || to >= rows.length) return;
    final ids = [for (final entry in rows) entry.id];
    ids.insert(to, ids.removeAt(from));
    // Only replace visible slots so hidden entries retain their positions.
    final visible = widget.visibleIds;
    var index = 0;
    final saved = visible == null
        ? ids
        : [
            for (final entry in _orderedEntries)
              visible.contains(entry.id) ? ids[index++] : entry.id,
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

  Widget _buildRow(
    List<ButtonLayoutEntry> rows,
    Set<String> hidden,
    int shownCount,
    int index,
  ) {
    final entry = rows[index];
    final isShown = !hidden.contains(entry.id);
    final groupStart = _groupHidden && !isShown ? shownCount : 0;
    final groupEnd = _groupHidden && isShown ? shownCount - 1 : rows.length - 1;

    return _ButtonLayoutRow(
      key: ValueKey(entry.id),
      entry: entry,
      orderOnly: widget.orderOnly != null,
      focusNode: _focusNodeFor(entry.id),
      shown: isShown,
      reorderable: _reorderable,
      isFirst: index == groupStart,
      isLast: index == groupEnd,
      onShownChanged: (value) => _setShown(entry, value),
      onMoveUp: () => _move(rows, index, index - 1),
      onMoveDown: () => _move(rows, index, index + 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _prefs,
      builder: (context, _) {
        final hidden = _hidden;
        final rows = _rows(hidden);
        final shownCount = rows
            .where((entry) => !hidden.contains(entry.id))
            .length;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < rows.length; index++)
              _buildRow(rows, hidden, shownCount, index),
          ],
        );
      },
    );
  }
}

class _ButtonLayoutRow extends StatelessWidget {
  const _ButtonLayoutRow({
    required this.orderOnly,
    super.key,
    required this.entry,
    required this.focusNode,
    required this.shown,
    required this.reorderable,
    required this.isFirst,
    required this.isLast,
    required this.onShownChanged,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final ButtonLayoutEntry entry;
  final bool orderOnly;
  final FocusNode focusNode;
  final bool shown;
  final bool reorderable;
  final bool isFirst;
  final bool isLast;
  final ValueChanged<bool> onShownChanged;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  void _toggle() {
    if (!orderOnly && entry.canHide) onShownChanged(!shown);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (isActivateKey(event)) {
      _toggle();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent || !reorderable) return KeyEventResult.ignored;
    if (event.logicalKey.isLeftKey && !isFirst) {
      onMoveUp();
      return KeyEventResult.handled;
    }
    if (event.logicalKey.isRightKey && !isLast) {
      onMoveDown();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isTv = PlatformDetection.isTV;

    return TvFocusHighlight(
      builder: (context, focused) {
        final iconColor = focused && settingsTileInvertsOnFocus
            ? AppColors.black.withValues(alpha: 0.54)
            : (Theme.of(context).iconTheme.color ?? AppColorScheme.onSurface);
        // On a remote this node is the row's only focus stop, which is what
        // lets a button with no switch still be highlighted and moved.
        // Everywhere else it just gives the row somewhere to scroll to.
        return Focus(
          focusNode: focusNode,
          canRequestFocus: isTv,
          skipTraversal: !isTv,
          onKeyEvent: isTv ? _onKey : null,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 4,
            ),
            leading: buildSettingsLeadingIconShell(
              context,
              icon: Icon(entry.icon),
              focused: focused,
              iconColor: iconColor,
            ),
            title: Text(entry.title),
            subtitle: entry.subtitle != null ? Text(entry.subtitle!) : null,
            titleAlignment: ListTileTitleAlignment.center,
            onTap: !isTv && entry.canHide ? _toggle : null,
            // A remote works the whole row from the outside, so nothing in
            // here should collect a highlight of its own.
            trailing: ExcludeFocus(
              excluding: isTv,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (reorderable) ...[
                    IconButton(
                      icon: const Icon(Icons.keyboard_arrow_up),
                      tooltip: l10n.moveUp,
                      onPressed: isFirst ? null : onMoveUp,
                    ),
                    IconButton(
                      icon: const Icon(Icons.keyboard_arrow_down),
                      tooltip: l10n.moveDown,
                      onPressed: isLast ? null : onMoveDown,
                    ),
                  ],
                  if (orderOnly)
                    const SizedBox.shrink()
                  else if (entry.canHide)
                    Switch.adaptive(value: shown, onChanged: onShownChanged)
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Icon(
                        Icons.lock_outline,
                        size: 18,
                        color: iconColor.withValues(alpha: 0.6),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
