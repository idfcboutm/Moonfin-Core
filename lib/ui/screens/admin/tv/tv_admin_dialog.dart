import 'package:flutter/material.dart';

import '../../../../l10n/app_localizations.dart';
import '../admin_shell_screen.dart';
import 'tv_admin_access.dart';

/// Keep every admin modal under the guarded navigator, including dialogs
/// launched by the unsaved bar and GoRouter.onExit outside that navigator.
Future<T?> showAdminDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => showDialog<T>(
  context: usesTvAdmin
      ? AdminShellScreen.navigatorKey.currentState?.overlay?.context ?? context
      : context,
  useRootNavigator: !usesTvAdmin,
  barrierDismissible: barrierDismissible,
  builder: builder,
);

Future<bool> confirmTvAdminAction(
  BuildContext context,
  String title,
  String detail, {
  String? action,
}) async {
  final l = AppLocalizations.of(context);
  return await showAdminDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Theme.of(ctx).colorScheme.surface
              .withValues(alpha: 1),
          title: Text(title),
          scrollable: true,
          content: Text(detail),
          actions: [
            TextButton(
              autofocus: true,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(ctx).colorScheme.onSurface,
              ),
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action ?? l.confirm),
            ),
          ],
        ),
      ) ==
      true;
}
