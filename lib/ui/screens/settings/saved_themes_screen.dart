import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:moonfin_design/moonfin_design.dart';

import 'package:server_core/server_core.dart';

import '../../../auth/repositories/user_repository.dart';
import '../../../data/services/plugin_sync_service.dart';
import '../../widgets/seerr/seerr_text_field.dart';
import '../../../data/services/storage_path_service.dart';
import '../../../data/services/theme_store_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../../preference/user_preferences.dart';
import '../../theme/app_theme_controller.dart';
import '../../widgets/adaptive/adaptive_dialog.dart';
import '../../widgets/settings/clean_settings_typography.dart';
import 'settings_app_bar.dart';
import 'theme_pick.dart';
import '../../../util/platform_detection.dart';
import '../../widgets/focus/request_initial_focus.dart';
import '../../widgets/settings/preference_tiles.dart';
import '../../widgets/overlay_sheet.dart';

class SavedThemesScreen extends StatefulWidget {
  const SavedThemesScreen({super.key});

  @override
  State<SavedThemesScreen> createState() => _SavedThemesScreenState();
}

class _SavedThemesScreenState extends State<SavedThemesScreen> {
  final _prefs = GetIt.instance<UserPreferences>();
  final _themeStore = ThemeStoreService(GetIt.instance<StoragePathService>());

  final _refreshFocusNode = FocusNode(debugLabel: 'saved_themes_refresh');
  final _firstItemFocusNode = FocusNode(debugLabel: 'saved_themes_first_item');

  String? _statusMessage;
  String? _deletingThemeId;
  List<_SavedTheme> _savedThemes = _registeredThemes();
  bool _busy = false;
  final _name = TextEditingController();

  bool get _admin =>
      GetIt.instance<UserRepository>().currentUser?.isAdministrator == true;
  PluginSyncService get _sync => GetIt.instance<PluginSyncService>();
  MediaServerClient get _client => GetIt.instance<MediaServerClient>();

  @override
  void initState() {
    super.initState();
    if (_sync.pluginAvailable) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refresh());
      });
    }
  }

  Future<void> _run(Future<void> Function() task, {String? success}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      await task();
      if (mounted) _statusMessage = success;
    } catch (_) {
      if (mounted) _statusMessage = AppLocalizations.of(context).presetError;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _savedThemes = _registeredThemes();
        });
      }
    }
  }

  Future<void> _refresh() => _run(() async {
    if (_sync.pluginAvailable) await _sync.refreshAppearancePresets(_client);
  });

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final scope = _prefs.activeProfileScopeSuffix();
    _name.clear();
    final name = await showFocusRestoringDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.saveAppearance),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.presetScope),
              const SizedBox(height: 12),
              SeerrTextField(controller: _name, hint: l.presetName),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.cancel),
          ),
          ValueListenableBuilder(
            valueListenable: _name,
            builder: (_, value, _) => FilledButton(
              onPressed: value.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, value.text.trim()),
              child: Text(l.save),
            ),
          ),
        ],
      ),
    );
    if (name == null ||
        !mounted ||
        !_admin ||
        scope != _prefs.activeProfileScopeSuffix()) {
      return;
    }
    final base = AppThemeScope.of(context).pickedTheme;
    await _run(
      () => _sync.saveAppearancePreset(_client, base, name),
      success: l.presetSaved,
    );
  }

  @override
  void dispose() {
    _refreshFocusNode.dispose();
    _name.dispose();
    _firstItemFocusNode.dispose();
    super.dispose();
  }

  /// The server's themes and the ones saved from the Theme Store, both
  /// already registered. Server themes come back on every sync, so only store
  /// themes can be deleted.
  static List<_SavedTheme> _registeredThemes() {
    return [
      for (final spec in ThemeRegistry.customThemes)
        _SavedTheme(spec: spec, fromStore: false),
      for (final spec in ThemeRegistry.storeThemes)
        if (!ThemeRegistry.customThemes.any((s) => s.id == spec.id))
          _SavedTheme(spec: spec, fromStore: true),
    ]..sort((left, right) {
      return left.spec.displayName.toLowerCase().compareTo(
        right.spec.displayName.toLowerCase(),
      );
    });
  }

  Future<void> _confirmDelete(_SavedTheme theme) async {
    final l10n = AppLocalizations.of(context);
    final shouldDelete = await showFocusRestoringDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog.adaptive(
          title: Text(l10n.savedThemesDeleteDialogTitle),
          content: Text(
            l10n.savedThemesDeleteDialogMessage(theme.spec.displayName),
          ),
          actions: [
            adaptiveDialogAction(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.delete),
            ),
          ],
        );
      },
    );

    if (shouldDelete == true) {
      await _deleteTheme(theme);
    }
  }

  Future<void> _deleteTheme(_SavedTheme theme) async {
    if (_deletingThemeId != null) {
      return;
    }
    final l10n = AppLocalizations.of(context);

    setState(() {
      _deletingThemeId = theme.spec.id;
      _statusMessage = null;
    });

    try {
      await _themeStore.deleteStoreTheme(theme.spec.id);

      if (!mounted) {
        return;
      }

      final controller = AppThemeScope.of(context);
      final selectedCustomId = _prefs.get(UserPreferences.customThemeId);
      if (selectedCustomId == theme.spec.id) {
        await controller.applyCustomTheme(_prefs, '');
      } else {
        controller.refreshFromPreferences(_prefs);
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _savedThemes.removeWhere((entry) => entry.spec.id == theme.spec.id);
        _statusMessage = l10n.savedThemesDeletedMessage(theme.spec.displayName);
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _statusMessage = l10n.savedThemesDeleteFailedMessage(
          theme.spec.displayName,
        );
      });
    } finally {
      if (!mounted) {
        _deletingThemeId = null;
      } else {
        setState(() {
          _deletingThemeId = null;
        });
      }
    }
  }

  Future<void> _showThemeActionsDialog(_SavedTheme themeSpecFile) async {
    final l10n = AppLocalizations.of(context);
    final selectedCustomId = _prefs.get(UserPreferences.customThemeId);
    final spec = themeSpecFile.spec;
    final preset = spec.sourceJson?[AppearancePresets.marker] is Map;
    final isCurrent = selectedCustomId == spec.id;
    final scope = _prefs.activeProfileScopeSuffix();

    await showFocusRestoringDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog.adaptive(
          backgroundColor: AppColorScheme.surface.withValues(alpha: 0.9),
          title: Text(themeSpecFile.spec.displayName),
          actions: [
            if (!isCurrent || preset)
              adaptiveDialogAction(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  if (scope != _prefs.activeProfileScopeSuffix()) return;
                  if (!preset) {
                    unawaited(pickTheme(context, spec.id));
                    return;
                  }
                  final controller = AppThemeScope.of(context);
                  unawaited(
                    _run(() async {
                      await _sync.applyAppearancePreset(spec);
                      if (mounted &&
                          scope == _prefs.activeProfileScopeSuffix()) {
                        controller.refreshFromPreferences(_prefs);
                      }
                    }, success: l10n.presetApplied),
                  );
                },
                child: Text(l10n.apply),
              ),
            if (themeSpecFile.fromStore)
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  unawaited(_confirmDelete(themeSpecFile));
                },
                child: Text(
                  l10n.delete,
                  style: TextStyle(color: AppColorScheme.statusRequested),
                ),
              ),
            adaptiveDialogAction(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final themeController = AppThemeScope.of(context);
    final selectedCustomId = themeController.activeCustomId;

    return withCleanSettingsTypography(
      context,
      RequestInitialFocus(
        targetNode: PlatformDetection.isTV
            ? (_savedThemes.isNotEmpty
                  ? _firstItemFocusNode
                  : _refreshFocusNode)
            : null,
        child: Scaffold(
          appBar: buildSettingsAppBar(
            context,
            Text(l10n.savedThemesTitle),
            actions: [
              IconButton(
                focusNode: _refreshFocusNode,
                style: IconButton.styleFrom(
                  focusColor: AppColorScheme.accent.withValues(alpha: 0.18),
                ),
                onPressed: _busy ? null : _refresh,
                icon: const Icon(Icons.refresh),
                tooltip: l10n.refresh,
              ),
            ],
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (_admin && _sync.pluginAvailable)
                ListTile(
                  leading: const Icon(Icons.add),
                  title: Text(l10n.saveAppearance),
                  onTap: _busy ? null : _save,
                ),
              Text(
                _sync.pluginAvailable
                    ? l10n.presetScope
                    : l10n.settingsThemePluginRequired,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.74),
                ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 16),
                Text(
                  _statusMessage!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (_savedThemes.isEmpty)
                Text(
                  l10n.savedThemesEmpty,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.74),
                  ),
                ),
              for (final (i, entry) in _savedThemes.indexed) ...[
                if (PlatformDetection.isTV) ...[
                  TvFocusHighlight(
                    builder: (context, focused) => ListTile(
                      focusNode: i == 0 ? _firstItemFocusNode : null,
                      leading: Icon(
                        entry.fromStore
                            ? Icons.storefront_outlined
                            : Icons.download_done_outlined,
                      ),
                      title: Text(entry.spec.displayName),
                      subtitle: Text(
                        selectedCustomId == entry.spec.id
                            ? l10n.savedThemesCurrentThemeId(entry.spec.id)
                            : entry.spec.id,
                      ),
                      onTap: () => unawaited(_showThemeActionsDialog(entry)),
                      trailing: _deletingThemeId == entry.spec.id
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : entry.fromStore
                          ? Icon(
                              Icons.delete_outline,
                              color: focused
                                  ? AppColors.black.withValues(alpha: 0.54)
                                  : null,
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else ...[
                  Card(
                    child: ListTile(
                      leading: Icon(
                        entry.fromStore
                            ? Icons.storefront_outlined
                            : Icons.download_done_outlined,
                      ),
                      title: Text(entry.spec.displayName),
                      subtitle: Text(
                        selectedCustomId == entry.spec.id
                            ? l10n.savedThemesCurrentThemeId(entry.spec.id)
                            : entry.spec.id,
                      ),
                      onTap: () =>
                          entry.spec.sourceJson?[AppearancePresets.marker]
                              is Map
                          ? unawaited(_showThemeActionsDialog(entry))
                          : unawaited(pickTheme(context, entry.spec.id)),
                      trailing: _deletingThemeId == entry.spec.id
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : entry.fromStore
                          ? IconButton(
                              onPressed: () => unawaited(_confirmDelete(entry)),
                              icon: const Icon(Icons.delete_outline),
                              tooltip: l10n.savedThemesDeleteTooltip,
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SavedTheme {
  final ThemeSpec spec;
  final bool fromStore;

  const _SavedTheme({required this.spec, required this.fromStore});
}
