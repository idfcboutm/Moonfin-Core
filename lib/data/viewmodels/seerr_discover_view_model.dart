import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart' show ImageApi;

import '../../auth/services/tasterr_session.dart';
import '../../l10n/current_app_localizations.dart';
import '../../preference/home_section_config.dart';
import '../../preference/preference_constants.dart';
import '../../preference/seerr_preferences.dart';
import '../../preference/user_preferences.dart';
import '../../ui/screens/home/home_row_source.dart';
import '../../ui/screens/home/home_view_model.dart';
import '../../ui/screens/home/seerr_row_loader.dart';
import '../../ui/util/home_row_title_localizer.dart';
import '../../ui/widgets/seerr/seerr_shortcuts.dart';
import '../../util/trace.dart';
import '../models/home_row.dart';
import '../repositories/seerr_repository.dart';
import '../services/seerr/seerr_discover_sliders.dart';
import '../services/seerr/tasterr_feed.dart';
import '../utils/bounded_concurrency.dart';

/// Seerr Discover's rows: the ones picked in its settings, then every admin
/// slider Seerr's discover page has. They load and page like Home's Seerr rows
/// and always take All rows' look.
class SeerrDiscoverViewModel extends ChangeNotifier implements HomeRowSource {
  final SeerrRepository _repo;
  final SeerrPreferences _prefs;
  final SeerrRowLoader _loader;

  final TasterrSession? tasterr;
  SeerrDiscoverViewModel(
    this._repo,
    this._prefs,
    UserPreferences userPrefs, {
    this.tasterr,
  }) : _loader = SeerrRowLoader(userPrefs) {
    tasterr?.status.addListener(_sessionChanged);
  }

  @override
  void dispose() {
    _generation++;
    tasterr?.status.removeListener(_sessionChanged);
    super.dispose();
  }

  static final _tasteIds = SeerrRowType.values
      .where((t) => t.isTasterr)
      .map(SeerrRowLoader.rowIdFor)
      .toSet();

  void _sessionChanged() {
    if (_generation == 0) return;
    if (tasterr?.status.value == TasterrStatus.connected) {
      if (_repo.isAvailable) unawaited(_loadTaste(_generation));
    } else {
      _rows = _rows.where((r) => !_tasteIds.contains(r.id)).toList();
      notifyListeners();
    }
  }

  // Never occupy a Seerr loader slot or insert speculative focus targets.
  Future<void> _loadTaste(int generation) async {
    final session = tasterr;
    if (session == null ||
        session.status.value != TasterrStatus.connected ||
        !_loadedTypes.any((t) => t.isTasterr)) {
      return;
    }
    final profile = session.generation;
    final locale = currentAppLocale();
    final code = locale.languageCode;
    final country =
        locale.countryCode ??
        const {
          'en': 'US',
          'ja': 'JP',
          'ko': 'KR',
          'zh': 'CN',
          'pt': 'BR',
          'uk': 'UA',
          'cs': 'CZ',
          'sv': 'SE',
          'da': 'DK',
          'nb': 'NO',
        }[code] ??
        code.toUpperCase();
    Map<SeerrRowType, TasterrRail> feed;
    try {
      feed = await loadTasterrFeed(
        session,
        _loadedTypes,
        '$code-$country',
        _prefs.fetchLimit.limit,
      );
    } catch (_) {
      feed = {};
    }
    if (generation != _generation || profile != session.generation) return;
    final byId = {
      for (final row in _rows)
        if (!_tasteIds.contains(row.id)) row.id: row,
    };
    for (final entry in feed.entries) {
      final row = _loader.tasterrRow(
        entry.key,
        tasterrTitle(entry.key, code, entry.value.source),
        entry.value.items,
        _prefs.blockNsfw,
      );
      if (row != null) byId[row.id] = row;
    }
    _arrange(byId);
  }

  List<HomeRow> _rows = [];
  @override
  List<HomeRow> get rows => _rows;

  bool _isLoading = false;
  @override
  bool get isLoading => _isLoading;

  Object? _error;
  Object? get error => _error;

  /// The row types the last load asked for, so a settings change can tell a
  /// new row from a reorder.
  List<SeerrRowType> _loadedTypes = const [];
  bool? _loadedFilter;
  String? _loadedLocale;
  DateTime? _lastLoad;

  /// Bumped by every load, so a load that was overtaken drops its results.
  int _generation = 0;
  final Set<String> _pagingRowIds = {};

  Future<void> load() => traceAsync('mf.seerr.discover', _load);

  Future<void> _load() async {
    final generation = ++_generation;
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _repo.ensureInitialized(force: true);
      if (generation != _generation) return;
      if (!_repo.isAvailable) {
        _rows = [];
        _error = _repo.serverReportsEnabled
            ? 'Sign in to Seerr to see recommendations'
            : 'Seerr is not configured or unavailable';
        return;
      }

      final types = _prefs.activeRows;
      final sliders = await _loadSliders();
      if (generation != _generation) return;
      final l10n = currentAppLocalizations();
      final loads = <HomeRow, Future<List<HomeRow>> Function()>{
        for (final type in types.where((t) => !t.isTasterr))
          (type == SeerrRowType.shortcuts
              ? _loader.shortcutsRow(
                  l10n,
                  shortcuts: SeerrShortcut.withoutDiscover,
                )
              : HomeRow(
                  id: SeerrRowLoader.rowIdFor(type),
                  title: localizeSeerrRowTitle(type, l10n),
                  rowType: HomeRowType.pluginDynamic,
                  isLoading: true,
                )): () => _loader.load(
            type,
            l10n,
            shortcuts: SeerrShortcut.withoutDiscover,
          ),
        for (final slider in sliders)
          HomeRow(
            id: _sliderSection(slider).stableId,
            title: slider.title,
            rowType: HomeRowType.pluginDynamic,
            isLoading: true,
          ): () =>
              _loader.loadSliderRow(_sliderSection(slider)),
      };

      // A reload keeps what is on screen until each row comes back.
      final shown = {for (final row in _rows) row.id: row};
      _loadedTypes = types;
      _loadedFilter = _prefs.blockNsfw;
      _loadedLocale = l10n.localeName;
      _lastLoad = DateTime.now();
      _rows = [
        for (final row in loads.keys)
          shown[row.id] ?? row.copyWith(followsAllRows: true),
      ];
      notifyListeners();

      unawaited(_loadTaste(generation));
      await mapBounded<
        MapEntry<HomeRow, Future<List<HomeRow>> Function()>,
        void
      >(loads.entries.toList(), 2, (entry) async {
        final loaded = await entry.value();
        if (generation == _generation) _settle(entry.key.id, loaded);
      });
    } catch (e) {
      if (generation == _generation) _error = e;
      debugPrint('[SeerrDiscover] Failed to load: $e');
    } finally {
      if (generation == _generation) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  static HomeSectionConfig _sliderSection(SeerrDiscoverSlider slider) =>
      seerrSliderSection(slider, serverId: '');

  /// Puts a loaded row in its placeholder's place, or drops the placeholder
  /// when the row came back empty, as Home does.
  void _settle(String rowId, List<HomeRow> loaded) {
    final index = _rows.indexWhere((r) => r.id == rowId);
    if (index < 0) return;
    final row = loaded.firstOrNull;
    _rows = List.of(_rows);
    if (row == null || row.items.isEmpty) {
      _rows.removeAt(index);
    } else {
      _rows[index] = row.copyWith(followsAllRows: true);
    }
    notifyListeners();
  }

  @override
  Future<void> refresh({
    bool preserveExisting = true,
    bool newMediaBar = false,
  }) {
    if (!preserveExisting) {
      _rows = [];
      notifyListeners();
    }
    return load();
  }

  /// The admin sliders set up on Seerr's discover page, after Moonfin's own
  /// rows. Failing to read them leaves just the built-in rows.
  Future<List<SeerrDiscoverSlider>> _loadSliders() async {
    try {
      final sliders = await _repo.getDiscoverSliders(force: true);
      return sliders.where((s) => s.isSupported).toList();
    } catch (e) {
      debugPrint('[SeerrDiscover] Failed to load discover sliders: $e');
      return const [];
    }
  }

  /// Follows a change to the rows picked in Seerr's settings. A new row needs
  /// a reload, while a reorder or a removal only moves what is there.
  Future<void> applyRowConfig({bool returning = false}) async {
    if (_generation == 0) return;
    if (_lastLoad != null && !_isLoading) {
      if (_loadedFilter != _prefs.blockNsfw ||
          _loadedLocale != currentAppLocalizations().localeName) {
        return refresh(preserveExisting: false);
      }
      if (returning &&
          _loadedTypes.any((t) => t.isTasterr) &&
          DateTime.now().difference(_lastLoad!) >= const Duration(minutes: 5)) {
        return refresh();
      }
    }
    final types = _prefs.activeRows;
    if (listEquals(types, _loadedTypes)) return;
    if (types.any((t) => !_loadedTypes.contains(t))) return refresh();
    _loadedTypes = types;
    _arrange({for (final row in _rows) row.id: row});
  }

  void _arrange(Map<String, HomeRow> byId) {
    final typeIds = {
      for (final type in SeerrRowType.values) SeerrRowLoader.rowIdFor(type),
    };
    _rows = [
      for (final type in _loadedTypes) ?byId[SeerrRowLoader.rowIdFor(type)],
      ..._rows.where((row) => !typeIds.contains(row.id)),
    ];
    notifyListeners();
  }

  @override
  Future<void> loadMoreForRow(int rowIndex) async {
    if (rowIndex < 0 || rowIndex >= _rows.length) return;
    final row = _rows[rowIndex];
    if (!row.hasMore || !_pagingRowIds.add(row.id)) return;
    final generation = _generation;
    try {
      final paged = await _loader.loadMore(row);
      if (paged == null || generation != _generation) return;
      final index = _rows.indexWhere((r) => r.id == row.id);
      if (index < 0) return;
      _rows = List.of(_rows)..[index] = paged;
      notifyListeners();
    } catch (e) {
      debugPrint('[SeerrDiscover] Failed to load more for ${row.id}: $e');
    } finally {
      _pagingRowIds.remove(row.id);
    }
  }

  /// Seerr's cards carry their own artwork, so any server's image API will do.
  @override
  ImageApi imageApiForServer(String serverId) =>
      GetIt.instance<HomeViewModel>().imageApiForServer(serverId);

  @override
  bool get hasDeferredSections => false;

  @override
  void loadSectionsNear(Iterable<HomeRow> nearRows) {}
}
