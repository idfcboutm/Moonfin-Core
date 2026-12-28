part of 'plugin_sync_service.dart';

// Only appearance settings may travel in a server-wide theme. In particular,
// never serialize the profile, server credentials, row URLs or watch history.
const _appearanceKeys = {
  ...PluginSyncService.themeLayoutKeys,
  'visualTheme',
  'oledMode',
  'focusColor',
  'navbarOpacity',
  'navbarColor',
  'navbarAlwaysExpanded',
  'bottomNavbarTabs',
  'showPosterLabels',
  'cardFocusExpansion',
  'modernHomeRowsPadding',
  'classicHomeRowsPadding',
  'fullScreenRows',
  'libraryPosterSize',
  'playlistPosterSize',
  'libraryCardTitles',
  'showShuffleButton',
  'showGenresButton',
  'showFavoritesButton',
  'showLiveTvButton',
  'showSyncPlayButton',
  'showFriendsButton',
  'showLibrariesInToolbar',
  'showLibrariesIndividually',
  'showCalendarButton',
  'showSeerrButton',
  'showServerMessagesButton',
  'hideBackdropsInLibraries',
  'mediaBarOpacity',
  'mediaBarOverlayColor',
  'mediaBarItemCount',
  'mediaBarAutoAdvance',
  'mediaBarIntervalMs',
  'detailsBackdropSize',
  'homeBackdropEnabled',
  'detailShowTechnicalDetails',
  'detailShowFullDate',
  'detailButtonsMaxVisible',
  'loadingAnimationPosition',
  'loadingAnimationSize',
  'loadingAnimationSpeed',
  'showLoadingAnimationText',
  'detailButtonOrderTv',
  'hiddenDetailButtonsTv',
  'detailMetadataOrderTv',
  'hiddenDetailMetadataTv',
  'hiddenDetailSectionsTv',
  'detailSectionOrderTv',
  'detailButtonOrderMobile',
  'hiddenDetailButtonsMobile',
  'detailButtonOrderDesktop',
  'hiddenDetailButtonsDesktop',
};

String _rowKey(String id) => sha256.convert(utf8.encode(id)).toString();

extension AppearancePresets on PluginSyncService {
  static const marker = 'moonfinAppearanceV1';

  Future<void> refreshAppearancePresets(MediaServerClient client) =>
      _refreshCustomThemes(client, requireResponse: true);

  Map<String, dynamic> captureAppearance(ThemeSpec base, String name) {
    if (_prefs.activeProfileScopeSuffix() == null || name.trim().isEmpty) {
      throw StateError('A profile and theme name are required');
    }
    final rows = _prefs.homeRowsSettings;
    return {
      ...base.toJson(),
      'id': 'mf-${const Uuid().v4()}',
      'displayName': name.trim(),
      marker: {
        'appearance': {
          for (final field in syncedFields)
            if (_appearanceKeys.contains(field.serverKey) &&
                _prefs.getEffectivePreference(field.pref).key != field.pref.key)
              field.serverKey: _encodeSyncedField(field),
          'mediaBarMode': _prefs.get(UserPreferences.mediaBarMode),
        },
        'order': _prefs.get(UserPreferences.tvSidebarOrder),
        'hiddenLibraries': _prefs.get(
          UserPreferences.hiddenNavigationLibraries,
        ),
        'perRow': _prefs.get(UserPreferences.detailButtonsPerRowTv),
        'screens': _prefs.get(UserPreferences.themeScreenLayouts),
        'mediaBar': _prefs.get(UserPreferences.themeMediaBarLayout),
        'rows': {
          for (final row in _prefs.homeSectionsConfig)
            _rowKey(row.stableId): {
              'enabled': row.enabled,
              'order': row.order,
              'style': ?rows.rows[row.stableId]?.toJson(),
            },
        },
        'all': (jsonDecode(rows.encode()) as Map)[HomeRowsSettings.allKey],
      },
    };
  }

  Future<void> saveAppearancePreset(
    MediaServerClient client,
    ThemeSpec base,
    String name,
  ) async {
    final scope = _prefs.activeProfileScopeSuffix();
    final payload = captureAppearance(base, name);
    final ep = await moonbaseEndpoint(client, _dio);
    if (ep == null || scope != _prefs.activeProfileScopeSuffix()) {
      throw StateError('No active server');
    }
    await _dio.post(
      '${ep.base}/Moonfin/Admin/Themes',
      data: payload,
      options: Options(headers: ep.headers),
    );
    if (scope != _prefs.activeProfileScopeSuffix()) return;
    await refreshAppearancePresets(client);
    if (!ThemeRegistry.customThemes.any(
      (t) => t.id == payload['id'] && t.sourceJson?[marker] is Map,
    )) {
      throw StateError('Server did not return the saved preset');
    }
  }

  Future<void> applyAppearancePreset(ThemeSpec theme) async {
    final scope = _prefs.activeProfileScopeSuffix();
    final data = theme.sourceJson?[marker];
    if (scope == null || data is! Map || data['appearance'] is! Map) {
      throw StateError('No active profile or invalid preset');
    }
    final appearance = data['appearance'] as Map;
    final values = _readLayout({
      for (final key in _appearanceKeys)
        if (appearance.containsKey(key)) key: appearance[key],
    });
    values[UserPreferences.customThemeId] = theme.id;
    if (data['order'] case final String order) {
      values[UserPreferences.tvSidebarOrder] = order;
    }
    if (data['hiddenLibraries'] case final String ids) {
      values[UserPreferences.hiddenNavigationLibraries] = ids;
    }
    if (data['perRow'] case final int n when n == 0 || (n >= 2 && n <= 10)) {
      values[UserPreferences.detailButtonsPerRowTv] = n;
    }
    if (data['screens'] case final bool enabled) {
      values[UserPreferences.themeScreenLayouts] = enabled;
    }
    if (data['mediaBar'] case final bool enabled) {
      values[UserPreferences.themeMediaBarLayout] = enabled;
    }
    final saved = data['rows'];
    if (saved is Map) {
      final styles = <String, dynamic>{HomeRowsSettings.allKey: data['all']};
      final sections = _prefs.homeSectionsConfig.map((row) {
        final match = saved[_rowKey(row.stableId)];
        if (match is! Map) return row;
        styles[row.stableId] = match['style'];
        return row.copyWith(
          enabled: match['enabled'] as bool?,
          order: match['order'] as int?,
        );
      }).toList()..sort((a, b) => a.order.compareTo(b.order));
      values[UserPreferences.homeSectionsJson] = HomeSectionConfig.toJsonString(
        sections,
      );
      final rows = HomeRowsSettings.decode(jsonEncode(styles));
      if (rows != null) values[UserPreferences.homeRows] = rows.encode();
    }
    // Resolve every key before the first await. Even a profile switch during
    // disk I/O cannot redirect later writes to a different account.
    final scoped = <Preference<dynamic>, Object>{};
    for (final entry in values.entries) {
      final key = _prefs.getEffectivePreference(entry.key);
      if (key.key != entry.key.key) scoped[key] = entry.value;
    }
    await _prefs.batchNotifications(() async {
      for (final entry in scoped.entries) {
        await _prefs.set(entry.key, entry.value);
      }
    });
    if (_prefs.activeProfileScopeSuffix() == scope) {
      NavigationLayout.positionNotifier.value =
          NavigationLayout.sanitizeNavbarPosition(
            _prefs.get(UserPreferences.navbarPosition),
          );
    }
  }
}
