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
  static const _tileText = TextStyle(fontFamily: kCleanSettingsFontFamily);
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
    } on PresetNameTaken {
      if (mounted) {
        _statusMessage = AppLocalizations.of(context).presetNameTaken;
      }
    } catch (_) {
      if (mounted) _statusMessage = AppLocalizations.of(context).presetError;
    } finally {
      if (mounted) {
        AppThemeScope.of(context).refreshFromPreferences(_prefs);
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

  Future<void> _save({ThemeSpec? rename}) async {
    final l = AppLocalizations.of(context);
    final scope = _prefs.activeProfileScopeSuffix();
    _name.text = rename?.displayName ?? '';
    _name.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _name.text.length,
    );
    final name = await showFocusRestoringDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(rename == null ? l.saveAppearance : l.rename),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(rename == null ? l.presetScope : l.presetRenameHint),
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
              onPressed:
                  value.text.trim().isEmpty ||
                      value.text.trim() == rename?.displayName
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
        !_sync.pluginAvailable ||
        scope != _prefs.activeProfileScopeSuffix()) {
      return;
    }
    final base = AppThemeScope.of(context).pickedTheme;
    await _run(
      () => rename == null
          ? _sync.saveAppearancePreset(_client, base, name)
          : _sync.renameAppearancePreset(_client, rename, name),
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

  /// A server theme takes precedence over a store copy of the same ID.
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

  Future<bool> _confirmChange(ThemeSpec theme, {required bool delete}) async {
    final l = AppLocalizations.of(context);
    return await showFocusRestoringDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(theme.displayName),
            content: Text(
              delete ? l.presetDeletePrompt : l.presetOverwritePrompt,
            ),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(delete ? l.delete : l.presetOverwrite),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _showThemeActionsDialog(_SavedTheme entry) async {
    if (_busy || _deletingThemeId != null) return;
    final l = AppLocalizations.of(context);
    final spec = entry.spec;
    final preset = entry.isPreset;
    final manage = preset && _admin && _sync.pluginAvailable;
    final scope = _prefs.activeProfileScopeSuffix();
    final selected = _prefs.get(UserPreferences.customThemeId) == spec.id;
    final action = await showFocusRestoringDialog<_ThemeAction>(
      context: context,
      builder: (ctx) {
        Widget option(
          _ThemeAction? action,
          IconData icon,
          String label, {
          String? hint,
        }) => TvFocusHighlight(
          quiet: true,
          builder: (_, focused) => ListTile(
            autofocus:
                action == _ThemeAction.apply ||
                (action == null && selected && !preset),
            leading: Icon(icon),
            title: Text(label, style: _tileText),
            subtitle: hint == null ? null : Text(hint, style: _tileText),
            onTap: () => Navigator.pop(ctx, action),
          ),
        );

        return SimpleDialog(
          constraints: const BoxConstraints(minWidth: 300, maxWidth: 520),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          title: Text(spec.displayName, style: _tileText),
          children: [
            if (!selected || preset)
              option(_ThemeAction.apply, Icons.check, l.apply),
            if (preset && _sync.hasDeviceSettings(spec))
              option(
                _ThemeAction.device,
                Icons.devices,
                l.presetApplyDevice,
                hint: l.presetDeviceHint,
              ),
            if (manage) ...[
              option(
                _ThemeAction.overwrite,
                Icons.save_outlined,
                l.presetOverwrite,
              ),
              option(_ThemeAction.rename, Icons.edit_outlined, l.rename),
            ],
            if (manage || entry.fromStore)
              option(_ThemeAction.delete, Icons.delete_outline, l.delete),
            option(null, Icons.close, l.cancel),
          ],
        );
      },
    );
    if (!mounted ||
        action == null ||
        scope != _prefs.activeProfileScopeSuffix()) {
      return;
    }
    switch (action) {
      case _ThemeAction.apply:
      case _ThemeAction.device:
        if (!preset) return pickTheme(context, spec.id);
        final device = action == _ThemeAction.device;
        await _run(
          () => _sync.applyAppearancePreset(spec, includeDevice: device),
          success: device ? l.presetDeviceApplied : l.presetApplied,
        );
      case _ThemeAction.rename:
        if (manage) await _save(rename: spec);
      case _ThemeAction.delete:
      case _ThemeAction.overwrite:
        final delete = action == _ThemeAction.delete;
        if (entry.fromStore && delete) return _confirmDelete(entry);
        if (!manage ||
            !await _confirmChange(spec, delete: delete) ||
            !mounted ||
            !_admin ||
            !_sync.pluginAvailable ||
            scope != _prefs.activeProfileScopeSuffix()) {
          return;
        }
        final base = AppThemeScope.of(context).pickedTheme;
        await _run(
          () => delete
              ? _sync.deleteAppearancePreset(_client, spec)
              : _sync.overwriteAppearancePreset(_client, spec, base),
          success: delete ? l.presetDeleted : l.presetSaved,
        );
    }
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
                      title: Text(entry.spec.displayName, style: _tileText),
                      subtitle: Text(
                        entry.subtitle(l10n, selectedCustomId),
                        style: _tileText,
                      ),
                      onTap: _busy
                          ? null
                          : () => unawaited(_showThemeActionsDialog(entry)),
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
                          : entry.isPreset
                          ? const Icon(Icons.more_horiz)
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
                      title: Text(entry.spec.displayName, style: _tileText),
                      subtitle: Text(
                        entry.subtitle(l10n, selectedCustomId),
                        style: _tileText,
                      ),
                      onTap: _busy
                          ? null
                          : () => entry.isPreset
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
                          : entry.isPreset
                          ? const Icon(Icons.more_horiz)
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

enum _ThemeAction { apply, device, overwrite, rename, delete }

class _SavedTheme {
  final ThemeSpec spec;
  final bool fromStore;

  bool get isPreset => !fromStore && AppearancePresets.isSavedPreset(spec);

  String subtitle(AppLocalizations l, String selectedId) {
    final label = !isPreset
        ? spec.id
        : AppearancePresets.hasProfileSettings(spec)
        ? l.presetFullLabel
        : l.presetLegacyLabel;
    return selectedId == spec.id ? l.savedThemesCurrentThemeId(label) : label;
  }

  const _SavedTheme({required this.spec, required this.fromStore});
}
