part of '../settings_side_panel.dart';

Future<void> openDetailButtonEditor(
  BuildContext context, {
  Set<DetailButton>? suggestionActions,
}) => SettingsPanel.open(
  context,
  _DetailButtonsScreen(suggestionActions: suggestionActions),
);

/// Switches and ordering for the action buttons on the details screen.
/// Only the buttons this kind of device can draw are listed, and the
/// arrangement it writes to is the one for this kind of device.
class _DetailButtonsScreen extends StatefulWidget {
  const _DetailButtonsScreen({this.suggestionActions});

  /// Actions possible on the current suggestion, including hidden ones.
  /// Null opens the regular library editor.
  final Set<DetailButton>? suggestionActions;

  @override
  State<_DetailButtonsScreen> createState() => _DetailButtonsScreenState();
}

class _DetailButtonsScreenState extends State<_DetailButtonsScreen> {
  // Keep as Complete only ever shows on a recording, so it stays out until
  // the server turns out to have Live TV.
  bool _hasLiveTv = false;

  @override
  void initState() {
    super.initState();
    if (widget.suggestionActions == null) _checkLiveTv();
  }

  Future<void> _checkLiveTv() async {
    try {
      final views = await GetIt.instance<UserViewsRepository>()
          .getAllViewsIncludingHidden();
      if (mounted && views.any(isLiveTvLibrary)) {
        setState(() => _hasLiveTv = true);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final suggestions = widget.suggestionActions;
    final layout = suggestions == null
        ? detailButtonLayout
        : suggestionButtonLayout;
    final buttons = suggestions == null
        ? DetailButton.values.where(
            (button) =>
                button.isOffered &&
                ((button != DetailButton.keepAsComplete &&
                        button != DetailButton.addToMyRecordings) ||
                    _hasLiveTv),
          )
        : DetailButton.suggestionActions.where(suggestions.contains);
    final theme = Theme.of(context);
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return RequestInitialFocus(
      child: withCleanSettingsTypography(
        context,
        Scaffold(
          appBar: buildSettingsAppBar(context, Text(l10n.detailButtons)),
          body: SettingsPreviewReporter(
            describe: () => SettingsPreviewEntry(
              prefKey: layout.orderPreference.key,
              title: l10n.detailButtons,
              description: l10n.detailButtonsDescription,
            ),
            child: ListView(
              children: [
                if (suggestions != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Text(
                      l10n.suggestions,
                      style: theme.textTheme.titleMedium,
                    ),
                  )
                else if (PlatformDetection.isTV)
                  IntPickerPreferenceTile(
                    preference: UserPreferences.detailButtonsPerRowTv,
                    icon: Icons.view_week_outlined,
                    title: l10n.detailButtonsPerRow,
                    description: l10n.detailButtonsPerRowHint,
                    options: {
                      0: l10n.actionButtonsOnScreenAuto,
                      for (var i = 2; i <= 10; i++) i: '$i',
                    },
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(
                    suggestions == null
                        ? l10n.detailButtonsSectionDescription
                        : l10n.detailButtonsDescription,
                    style: hint,
                  ),
                ),
                if (!PlatformDetection.isTV)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(l10n.detailButtonOrderHint, style: hint),
                  ),
                ButtonLayoutList(
                  layout: layout,
                  entries: [
                    for (final button in buttons)
                      ButtonLayoutEntry(
                        id: button.id,
                        title: button.label(l10n),
                        subtitle: button == DetailButton.watchWithGroup
                            ? l10n.buttonShownInSyncPlayGroup
                            : null,
                        icon: button.icon,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
