part of 'plugin_sync_service.dart';

String _rowKey(String id) => sha256.convert(utf8.encode(id)).toString();

class PresetNameTaken implements Exception {
  const PresetNameTaken();
}

extension AppearancePresets on PluginSyncService {
  static const marker = 'moonfinAppearanceV1';

  Future<void> refreshAppearancePresets(MediaServerClient client) =>
      _refreshCustomThemes(client, requireResponse: true);

  Map<String, dynamic> captureAppearance(ThemeSpec base, String name) {
    if (_prefs.activeProfileScopeSuffix() == null || name.trim().isEmpty) {
      throw StateError('A profile and theme name are required');
    }
    final sections = _prefs.homeSectionsConfig;
    final rows = _prefs.homeRowsSettings;
    return {
      ...base.toJson(),
      'id': 'mf-${const Uuid().v4()}',
      'displayName': name.trim(),
      marker: {
        'settingsVersion': 2,
        'revision': const Uuid().v4(),
        'extra': _captureFields(_extraProfileFields),
        if (GetIt.instance.isRegistered<SeerrPreferences>())
          'seerrRows': [for (final row in _seerrPrefs.rowsConfig) row.toJson()],
        'appearance': {
          for (final field in syncedFields)
            if (_profileKeys.contains(field.serverKey) &&
                _prefs.getEffectivePreference(field.pref).key != field.pref.key)
              field.serverKey: _encodeSyncedField(field),
          'mediaBarMode': _prefs.get(UserPreferences.mediaBarMode),
        },
        'order': _prefs.get(UserPreferences.tvSidebarOrder),
        'perRow': _prefs.get(UserPreferences.detailButtonsPerRowTv),
        'screens': _prefs.get(UserPreferences.themeScreenLayouts),
        'mediaBar': _prefs.get(UserPreferences.themeMediaBarLayout),
        'ratingOrders': {
          for (final pref in _ratingOrders) pref.key: _prefs.get(pref),
        },
        'homeVersion': 2,
        'rows': {
          for (final row in sections)
            _rowKey(row.stableId): {
              'enabled': row.enabled,
              'order': row.order,
              'style': ?rows.rows[row.stableId]?.toJson(),
            },
        },
        'all': {
          ...(jsonDecode(rows.encode()) as Map)[HomeRowsSettings.allKey] as Map,
          'categories': (rows.categories ?? const CategoryViews()).toJson(),
        },
      },
    };
  }

  String _requireScope([String? expected]) {
    final current = _prefs.activeProfileScopeSuffix();
    if (current == null || (expected != null && expected != current)) {
      throw StateError('Active profile changed');
    }
    return current;
  }

  String _localKey(String scope, String id) =>
      'localTheme_${_rowKey('$scope:$id')}';

  // This companion is never part of the uploaded JSON. A revision prevents
  // loading stale device settings after an overwrite on another device.
  Map? _localData(ThemeSpec theme, String scope) {
    final preset = theme.sourceJson?[marker];
    if (preset is! Map ||
        preset['settingsVersion'] != 2 ||
        preset['revision'] is! String) {
      return null;
    }
    final raw = _store.getString(_localKey(scope, theme.id));
    if (raw == null) return null;
    try {
      final local = jsonDecode(raw);
      if (local is Map && local['revision'] == preset['revision']) return local;
    } on FormatException {
      // The public part of the theme remains usable.
    }
    return null;
  }

  bool hasDeviceSettings(ThemeSpec theme) {
    final scope = _prefs.activeProfileScopeSuffix();
    return scope != null && _localData(theme, scope)?['device'] is Map;
  }

  Map<String, Object?> _captureFields(
    List<Preference<dynamic>> fields, {
    bool device = false,
  }) {
    return {
      for (final pref in fields)
        if ((_prefs.getEffectivePreference(pref).key == pref.key) == device)
          // Missing versus explicitly set matters for automatic passthrough.
          pref.key: device && !_store.containsKey(pref.key)
              ? null
              : _encodePreference(_prefs.get(pref) as Object),
    };
  }

  Future<void> saveAppearancePreset(
    MediaServerClient client,
    ThemeSpec base,
    String name,
  ) => _saveCurrent(client, base, name);

  Future<void> overwriteAppearancePreset(
    MediaServerClient client,
    ThemeSpec target,
    ThemeSpec base,
  ) => _saveCurrent(client, base, target.displayName, target: target);

  Future<void> _saveCurrent(
    MediaServerClient client,
    ThemeSpec base,
    String name, {
    ThemeSpec? target,
  }) async {
    final scope = _requireScope();
    final payload = captureAppearance(base, name);
    if (target != null) payload['id'] = target.id;
    final local = jsonEncode({
      'revision': payload[marker]['revision'],
      'personal': _captureFields(_personalFields),
      'device': _captureFields(_deviceFields, device: true),
    });
    await _writePreset(client, scope, payload, target);
    await _store.setString(_localKey(scope, payload['id'] as String), local);
  }

  Future<void> renameAppearancePreset(
    MediaServerClient client,
    ThemeSpec target,
    String name,
  ) {
    // A rename must preserve the saved values, including unknown fields.
    return _writePreset(client, _requireScope(), {
      ...target.toStoredJson(),
      'displayName': name.trim(),
    }, target);
  }

  Future<void> _checkCatalog(
    MediaServerClient client,
    String scope,
    ThemeSpec? target,
  ) async {
    await refreshAppearancePresets(client);
    _requireScope(scope);
    if (target == null) return;
    final current = ThemeRegistry.customThemes
        .where((t) => t.id == target.id)
        .firstOrNull;
    if (current == null ||
        !isSavedPreset(current) ||
        jsonEncode(current.toStoredJson()) !=
            jsonEncode(target.toStoredJson())) {
      throw StateError('Preset changed or is no longer available');
    }
  }

  static bool isSavedPreset(ThemeSpec theme) {
    final data = theme.sourceJson?[marker];
    return theme.id.startsWith('mf-') &&
        !ThemeRegistry.builtInIds.contains(theme.id) &&
        data is Map &&
        data['appearance'] is Map;
  }

  static bool hasProfileSettings(ThemeSpec theme) {
    final data = theme.sourceJson?[marker];
    return data is Map && data['settingsVersion'] == 2;
  }

  Future<void> _writePreset(
    MediaServerClient client,
    String scope,
    Map<String, dynamic> payload,
    ThemeSpec? target,
  ) async {
    final name = payload['displayName'] as String;
    if (name.isEmpty) throw ArgumentError('Empty theme name');
    await _checkCatalog(client, scope, target);
    if (ThemeRegistry.customThemes.any(
      (t) =>
          t.id != target?.id &&
          t.displayName.trim().toLowerCase() == name.toLowerCase(),
    )) {
      throw const PresetNameTaken();
    }
    final ep = await moonbaseEndpoint(client, _dio);
    _requireScope(scope);
    if (ep == null) throw StateError('No active server');
    await _dio.post(
      '${ep.base}/Moonfin/Admin/Themes',
      data: payload,
      options: Options(headers: ep.headers),
    );
    _requireScope(scope);
    await refreshAppearancePresets(client);
    _requireScope(scope);
    if (!ThemeRegistry.customThemes.any((t) {
      final data = t.sourceJson?[marker];
      return t.id == payload['id'] &&
          t.displayName == name &&
          data is Map &&
          data['revision'] == payload[marker]['revision'];
    })) {
      throw StateError('Server did not return the saved preset');
    }
  }

  Future<void> deleteAppearancePreset(
    MediaServerClient client,
    ThemeSpec target,
  ) async {
    final scope = _requireScope();
    await _checkCatalog(client, scope, target);
    final ep = await moonbaseEndpoint(client, _dio);
    _requireScope(scope);
    if (ep == null) throw StateError('No active server');
    await _dio.delete(
      '${ep.base}/Moonfin/Admin/Themes/${Uri.encodeComponent(target.id)}',
      options: Options(headers: ep.headers),
    );
    _requireScope(scope);
    if (_prefs.get(UserPreferences.customThemeId) == target.id) {
      await _prefs.set(UserPreferences.customThemeId, '');
    }
    _requireScope(scope);
    await refreshAppearancePresets(client);
    _requireScope(scope);
    if (ThemeRegistry.customThemes.any((t) => t.id == target.id)) {
      throw StateError('Server still lists the deleted preset');
    }
    await _store.remove(_localKey(scope, target.id));
  }

  Future<void> applyAppearancePreset(
    ThemeSpec theme, {
    bool includeDevice = false,
  }) async {
    final scope = _prefs.activeProfileScopeSuffix();
    final data = theme.sourceJson?[marker];
    if (scope == null || data is! Map || data['appearance'] is! Map) {
      throw StateError('No active profile or invalid preset');
    }
    final appearance = data['appearance'] as Map;
    final full = hasProfileSettings(theme);
    final local = _localData(theme, scope);
    final values = _readLayout({
      for (final key in full ? _profileKeys : _appearanceKeys)
        if (appearance[key] case final Object value
            when value is! List || value.every((v) => v is String))
          key: value,
    });
    void readProfile(List<Preference<dynamic>> fields, Object? source) {
      if (source is! Map) return;
      for (final pref in fields) {
        final value = _decodePreference(pref, source[pref.key]);
        if (value != null) values[pref] = value;
      }
    }

    if (full) readProfile(_extraProfileFields, data['extra']);
    readProfile(_personalFields, local?['personal']);
    final device = <Preference<dynamic>, Object?>{};
    if (includeDevice && local?['device'] is Map) {
      final stored = local!['device'] as Map;
      for (final pref in _deviceFields) {
        if (!stored.containsKey(pref.key) ||
            _prefs.getEffectivePreference(pref).key != pref.key) {
          continue;
        }
        final raw = stored[pref.key];
        final value = _decodePreference(pref, raw);
        if (raw == null || value != null) device[pref] = value;
      }
    }
    values[UserPreferences.customThemeId] = theme.id;
    if (data['order'] case final String order) {
      values[UserPreferences.tvSidebarOrder] = order;
    }
    if (data['hiddenLibraries'] case final String ids when !full) {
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
    if (data['ratingOrders'] case final Map orders) {
      for (final pref in _ratingOrders) {
        if (orders[pref.key] case final String csv) values[pref] = csv;
      }
    }
    final saved = data['rows'];
    if (saved is Map) {
      final styles = <String, dynamic>{HomeRowsSettings.allKey: data['all']};
      final missing = <HomeSectionConfig>[];
      final sections = <HomeSectionConfig>[];
      // A server preset can only match existing rows by hash. On the saving
      // profile also recover removed dynamic rows without publishing URLs.
      final source = {
        for (final row in _prefs.homeSectionsConfig) row.stableId: row,
      };
      if (values.remove(UserPreferences.homeSectionsJson)
          case final String original) {
        for (final row in HomeSectionConfig.fromJsonString(original)) {
          if (!row.isBuiltin && saved.containsKey(_rowKey(row.stableId))) {
            source[row.stableId] = row;
          }
        }
      }
      for (final row in source.values) {
        final match = saved[_rowKey(row.stableId)];
        if (match is! Map) {
          missing.add(row);
          styles[row.stableId] = _prefs.homeRowsSettings.rows[row.stableId]
              ?.toJson();
          continue;
        }
        styles[row.stableId] = match['style'];
        final updated = row.copyWith(
          enabled: match['enabled'] is bool ? match['enabled'] as bool : null,
          order: match['order'] is int ? match['order'] as int : null,
        );
        sections.add(updated);
        final toggle = _rowEnabledPreference(row.type);
        if (toggle != null) values[toggle] = updated.enabled;
      }
      sections.sort((a, b) => a.order.compareTo(b.order));
      // Older presets covered all library types with a single Latest slot.
      final latest = sections
          .where((r) => r.type == prefs.HomeSectionType.latestMedia)
          .firstOrNull;
      for (final row in missing) {
        if (data['homeVersion'] == null &&
            latest != null &&
            (row.type == prefs.HomeSectionType.latestMovies ||
                row.type == prefs.HomeSectionType.latestSeries)) {
          styles[row.stableId] = styles[latest.stableId];
          sections.add(row.copyWith(enabled: latest.enabled));
        } else {
          sections.add(row);
        }
      }
      values[UserPreferences.homeSectionsJson] = HomeSectionConfig.toJsonString(
        HomeSectionConfig.numbered(sections),
      );
      final rows = HomeRowsSettings.decode(jsonEncode(styles));
      if (rows != null) {
        values[UserPreferences.homeRows] = rows
            .withCategories(
              rows.categories ?? _prefs.homeRowsSettings.categories,
            )
            .encode();
      }
    }
    // Resolve every key before the first await. Even a profile switch during
    // disk I/O cannot redirect later writes to a different account.
    final homeRows = values.remove(UserPreferences.homeRows);
    final scoped = <Preference<dynamic>, Object>{};
    for (final entry in values.entries) {
      final key = _prefs.getEffectivePreference(entry.key);
      if (key.key != entry.key.key && _prefs.get(entry.key) != entry.value) {
        scoped[key] = entry.value;
      }
    }
    await _prefs.batchNotifications(() async {
      if (full &&
          GetIt.instance.isRegistered<SeerrPreferences>() &&
          data['seerrRows'] is List) {
        final rows = data['seerrRows'] as List;
        final names = {
          for (final type in prefs.SeerrRowType.values) type.serializedName,
        };
        if (rows.isNotEmpty &&
            rows.every(
              (row) =>
                  row is Map &&
                  names.remove(row['type']) &&
                  row['enabled'] is bool &&
                  row['order'] is int,
            )) {
          await _seerrPrefs.setRowsConfig(
            SeerrRowConfig.fromJsonString(jsonEncode(rows)),
          );
        }
      }
      for (final entry in scoped.entries) {
        await _prefs.set(entry.key, entry.value);
      }
      // setHomeRows updates the legacy image types used by profile sync too.
      if (homeRows is String && scope == _prefs.activeProfileScopeSuffix()) {
        await _prefs.set(UserPreferences.homeRows, homeRows);
      }
      for (final entry in device.entries) {
        if (scope != _prefs.activeProfileScopeSuffix()) break;
        if (entry.value != null) {
          await _prefs.set(entry.key, entry.value);
        } else if (_store.containsKey(entry.key.key)) {
          await _prefs.removePreference(entry.key);
        }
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

final _ratingOrders = [
  UserPreferences.detailsRatingSourceOrder,
  UserPreferences.homeRowsRatingSourceOrder,
  UserPreferences.mediaBarRatingSourceOrder,
];
