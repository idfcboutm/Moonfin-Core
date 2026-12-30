import 'package:flutter/material.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../../util/focus/dpad_keys.dart';

/// Read-only details. Keep the controls in view while the remote scrolls
/// the text, even when the content has no focusable rows.
class TvAdminInfoDialog extends StatefulWidget {
  const TvAdminInfoDialog({
    super.key,
    required this.title,
    required this.child,
    this.action,
  });

  final String title;
  final Widget child;
  final Widget? action;

  @override
  State<TvAdminInfoDialog> createState() => _TvAdminInfoDialogState();
}

class _TvAdminInfoDialogState extends State<TvAdminInfoDialog> {
  final _scroll = ScrollController();
  bool _canScroll = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (!event.isActionable || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final step = key.isDownKey
        ? .45
        : key.isUpKey
        ? -.45
        : key.pageDirection * .9;
    if (step == 0) return KeyEventResult.ignored;
    final p = _scroll.position;
    final target = (p.pixels + step * p.viewportDimension).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    if (p.pixels != target) {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 145),
        curve: Curves.easeOut,
      );
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context);
    return Dialog(
      backgroundColor: theme.colorScheme.surface.withValues(alpha: 1),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 22),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 820,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Focus(
              canRequestFocus: false,
              onKeyEvent: _key,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 18, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: theme.textTheme.titleLarge,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                      ),
                    ),
                    if (_canScroll) ...[
                      const Icon(Icons.unfold_more_rounded, size: 20),
                      Text(l.readerScroll, style: theme.textTheme.bodyMedium),
                      const SizedBox(width: 16),
                    ],
                    if (widget.action != null) ...[
                      widget.action!,
                      const SizedBox(width: 12),
                    ],
                    OutlinedButton.icon(
                      autofocus: true,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back, size: 20),
                      label: Text(l.back),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (event) {
                  final overflow = event.metrics.maxScrollExtent > 0;
                  if (event.depth == 0 && overflow != _canScroll) {
                    setState(() => _canScroll = overflow);
                  }
                  return false;
                },
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: ExcludeFocus(child: widget.child),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
