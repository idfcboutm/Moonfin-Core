import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../l10n/app_localizations.dart';
import '../../../util/focus/dpad_keys.dart';
import 'clean_settings_typography.dart';
import 'preference_tiles.dart';

/// The same switch is used by Manage Rows and the shorter ordering lists.
class ArrangeModeTile extends StatelessWidget {
  const ArrangeModeTile({
    super.key,
    required this.active,
    required this.onChanged,
    this.canToggle = true,
    this.description,
  });

  final bool active;
  final bool canToggle;
  final ValueChanged<bool> onChanged;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    const style = TextStyle(fontFamily: kCleanSettingsFontFamily);
    return TvFocusHighlight(
      builder: (context, focused) => SwitchListTile.adaptive(
        secondary: buildSettingsLeadingIconShell(
          context,
          icon: const Icon(Icons.swap_vert),
          focused: focused,
          iconColor: focused && settingsTileInvertsOnFocus
              ? settingsFocusInk.withValues(alpha: .78)
              : AppColorScheme.onSurface.withValues(alpha: .78),
        ),
        title: Text(
          active ? l.settingsArrangeActive : l.arrangeRows,
          style: style,
        ),
        subtitle: Text(
          description ??
              (canToggle ? l.settingsArrangeItems : l.settingsArrangeOrderOnly),
          style: style,
        ),
        value: active,
        onChanged: onChanged,
      ),
    );
  }
}

/// The mode belongs to this list, never to the profile or the next screen.
class TvArrangeList extends StatefulWidget {
  const TvArrangeList({super.key, required this.rows, this.canToggle = true});

  final List<Widget> Function(bool active) rows;
  final bool canToggle;

  @override
  State<TvArrangeList> createState() => _TvArrangeListState();
}

class _TvArrangeListState extends State<TvArrangeList> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows(_active);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (rows.length > 1)
          ArrangeModeTile(
            active: _active,
            canToggle: widget.canToggle,
            onChanged: (value) => setState(() => _active = value),
          ),
        ...rows,
      ],
    );
  }
}

/// One remote focus stop per item. The key must identify the item, not its
/// current index, so the highlight stays on it when its position changes.
class TvArrangeRow extends StatelessWidget {
  const TvArrangeRow({
    required Key super.key,
    required this.active,
    required this.title,
    required this.moveUp,
    required this.moveDown,
    this.focusNode,
    this.leading,
    this.subtitle,
    this.value,
    this.onSelect,
    this.busy = false,
    this.locked = false,
  });

  final bool active;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool? value;
  final FocusNode? focusNode;
  final VoidCallback? moveUp;
  final VoidCallback? moveDown;
  final VoidCallback? onSelect;
  final bool busy;
  final bool locked;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (isActivateKey(event) && onSelect != null) {
      onSelect!();
      return KeyEventResult.handled;
    }
    if (!active || event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final move = key.isLeftKey
        ? moveUp
        : key.isRightKey
        ? moveDown
        : null;
    if (move == null) return KeyEventResult.ignored;
    move();
    final scope = node.nearestScope;
    if (scope != null && node.context != null) {
      FocusTraversalGroup.maybeOf(node.context!)?.invalidateScopeData(scope);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = node.context;
      if (context == null || !context.mounted || !node.hasFocus) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          alignmentPolicy: key.isLeftKey
              ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
              : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontFamily: kCleanSettingsFontFamily);
    return TvFocusHighlight(
      builder: (_, focused) => Focus(
        focusNode: focusNode,
        onKeyEvent: _onKey,
        child: ExcludeFocus(
          child: ListTile(
            onTap: onSelect,
            leading: leading,
            title: Text(title, style: style),
            subtitle: subtitle == null ? null : Text(subtitle!, style: style),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (active && moveUp != null) const Icon(Icons.arrow_left),
                if (active && moveDown != null) const Icon(Icons.arrow_right),
                if (locked) const Icon(Icons.lock_outline, size: 18),
                if (busy)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (value != null)
                  Switch.adaptive(
                    value: value!,
                    onChanged: onSelect == null ? null : (_) => onSelect!(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
