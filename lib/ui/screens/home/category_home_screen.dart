import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart'
    show MediaServerClient, ServerType;

import '../../../auth/repositories/session_repository.dart';
import '../../../auth/services/tasterr_session.dart';
import '../../../data/models/aggregated_item.dart';
import '../../../data/models/category_brand.dart';
import '../../../data/models/home_row.dart';
import '../../../data/models/media_category.dart';
import '../../../data/repositories/seerr_repository.dart';
import '../../../data/services/category_catalog.dart';
import '../../../data/services/category_media.dart';
import '../../../data/services/plugin_sync_service.dart';
import '../../../data/services/row_data_source.dart';
import '../../../data/services/seerr/seerr_api_models.dart';
import '../../../data/services/seerr/tasterr_feed.dart';
import '../../../data/viewmodels/category_home_view_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../preference/home_rows.dart';
import '../../../preference/preference_constants.dart';
import '../../../preference/seerr_preferences.dart';
import '../../../preference/user_preferences.dart';
import '../../../util/platform_detection.dart';
import '../../navigation/destinations.dart';
import '../../util/category_labels.dart';
import '../../widgets/navigation_layout.dart';
import '../../widgets/quick_return_wrapper.dart';
import '../settings/home_row_settings_screen.dart';
import 'category_header.dart';
import 'category_row_grid.dart';
import 'home_backdrop.dart';
import 'home_row_selection.dart';
import 'home_screen.dart';
import 'seerr_row_loader.dart';

/// Both entry modes live at the original browse URL. An explicit grid push
/// never redirects back to the dynamic page and keeps its rows mounted.
class CategoryEntry extends StatefulWidget {
  const CategoryEntry({
    super.key,
    required this.category,
    required this.uri,
    required this.grid,
    this.origin,
    this.gridBuilder,
    this.preview,
    this.rowGrid,
  });
  final CategoryCatalog? preview;
  final ({CategoryCursor cursor, Future<void> Function(AggregatedItem) open})?
  rowGrid;
  final MediaCategory category;
  final Uri uri;
  final Widget grid;
  final MediaCategory? origin;
  final Widget Function(MediaCategory, Widget)? gridBuilder;

  static VoidCallback? settingsAction(BuildContext context) {
    final state = context.findAncestorStateOfType<_CategoryEntryState>();
    if (state == null || !state.supported) return null;
    return state.settings;
  }

  static Widget? settingsTile(BuildContext context) {
    final open = settingsAction(context);
    if (open == null) return null;
    return Builder(
      builder: (dialog) => ListTile(
        leading: const Icon(Icons.dashboard_customize_outlined),
        title: Text(AppLocalizations.of(dialog).categoryViews),
        onTap: () {
          Navigator.of(dialog).pop();
          open();
        },
      ),
    );
  }

  @override
  State<CategoryEntry> createState() => _CategoryEntryState();
}

class _CategoryEntryState extends State<CategoryEntry> {
  final prefs = GetIt.I<UserPreferences>();
  late final scope = prefs.activeProfileScopeSuffix();
  MediaCategory get category => widget.origin ?? widget.category;
  MediaCategory get settingsCategory =>
      category.kind != CategoryKind.provider && _current.brands.isNotEmpty
      ? _current
      : category;
  late MediaCategory _current = widget.category;
  String? _pending;

  @override
  void didUpdateWidget(CategoryEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category.key != widget.category.key) {
      _current = widget.category;
    }
  }

  Future<void> _switchMedia(String type) async {
    if (type == _current.mediaType || _pending != null) return;
    final source = category;
    setState(() => _pending = type);
    MediaCategory? target;
    var failed = false;
    try {
      final needsLookup =
          type != source.mediaType &&
          {
            CategoryKind.network,
            CategoryKind.studio,
            CategoryKind.genre,
          }.contains(source.kind);
      final repo = needsLookup
          ? await GetIt.I.getAsync<SeerrRepository>()
          : null;
      await repo?.ensureInitialized();
      if (!mounted || !supported || scope != prefs.activeProfileScopeSuffix()) {
        return;
      }
      target = await CategoryMedia(source).resolve(type, seerr: repo);
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => _pending = null);
    }
    if (!mounted ||
        !supported ||
        scope != prefs.activeProfileScopeSuffix() ||
        category.key != source.key) {
      return;
    }
    if (target == null) {
      final l = AppLocalizations.of(context);
      final message = failed
          ? l.categoryText(
              'Katalog konnte nicht geladen werden.',
              'Could not load catalogue.',
            )
          : type == 'tv'
          ? l.categoryText(
              'Kein passender Serienkatalog verfügbar.',
              'No matching series catalogue available.',
            )
          : l.categoryText(
              'Kein passender Filmkatalog verfügbar.',
              'No matching movie catalogue available.',
            );
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    setState(() => _current = target!);
  }

  void _openGrid() {
    final params = {...widget.uri.queryParameters, 'grid': '1'};
    if (_current.local) {
      if (_current.mediaType != 'both') {
        params['includeType'] = _current.tv ? 'Series' : 'Movie';
      }
    } else {
      params.addAll({
        'filterType': _current.kind.name,
        'filterId': _current.id,
        'filterName': _current.name,
        'mediaType': _current.mediaType,
      });
    }
    context.push(
      widget.uri.replace(queryParameters: params).toString(),
      extra: _current.local || _current.key == category.key
          ? _current.logo
          : category,
    );
  }

  bool get supported {
    final client = GetIt.I<MediaServerClient>();
    if (prefs.get(UserPreferences.kidsModeEnabled) ||
        client.serverType == ServerType.silo) {
      return false;
    }
    if (!category.local) return GetIt.I<PluginSyncService>().seerrAvailable;
    return client.serverType == ServerType.jellyfin &&
        (category.serverId == null ||
            category.serverId == client.baseUrl ||
            category.serverId == GetIt.I<SessionRepository>().activeServerId);
  }

  Future<void> settings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoryViewsSettings(
          categoryKey: settingsCategory.layoutKey,
          name: settingsCategory.heading,
          brands: settingsCategory.brands,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        if (scope != prefs.activeProfileScopeSuffix()) {
          return const SizedBox.shrink();
        }
        if (!category.local &&
            (prefs.get(UserPreferences.kidsModeEnabled) ||
                !GetIt.I<PluginSyncService>().seerrAvailable)) {
          return Scaffold(
            appBar: AppBar(title: Text(category.name)),
            body: Center(child: Text(AppLocalizations.of(context).noResults)),
          );
        }
        final layout =
            (prefs.homeRowsSettings.categories ?? const CategoryViews()).forKey(
              settingsCategory.layoutKey,
            );
        final selector = CategoryMediaSelector(
          selected: _current.mediaType,
          showAll: category.mediaType == 'both',
          pending: _pending,
          onChanged: _switchMedia,
        );
        final enabled = supported;
        final grid =
            widget.uri.queryParameters['grid'] == '1' ||
            layout.enabled(CategoryOption.grid);
        if (!enabled || (grid && _current.brand == null)) {
          return KeyedSubtree(
            key: ValueKey((
              _current.key,
              prefs.get(UserPreferences.blockedParentalRatings),
            )),
            child: enabled && widget.gridBuilder != null
                ? widget.gridBuilder!(_current, selector)
                : widget.grid,
          );
        }
        return _CategoryHome(
          key: ValueKey(
            '${_current.key}:${jsonEncode(layout.toJson())}:${prefs.get(UserPreferences.blockedParentalRatings)}',
          ),
          category: _current,
          layout: layout,
          preview: widget.preview,
          rowGrid: widget.rowGrid,
          gridOnly: grid,
          mediaSelector: selector,
          onSettings: settings,
          onAll: _openGrid,
        );
      },
    );
  }
}

class _CategoryHome extends StatefulWidget {
  const _CategoryHome({
    super.key,
    required this.category,
    required this.layout,
    required this.onSettings,
    required this.mediaSelector,
    required this.onAll,
    required this.gridOnly,
    this.preview,
    this.rowGrid,
  });
  final MediaCategory category;
  final CategoryLayout layout;
  final CategoryCatalog? preview;
  final ({CategoryCursor cursor, Future<void> Function(AggregatedItem) open})?
  rowGrid;
  final bool gridOnly;
  final VoidCallback onSettings, onAll;
  final Widget mediaSelector;
  @override
  State<_CategoryHome> createState() => _CategoryHomeState();
}

class _CategoryHomeState extends State<_CategoryHome> {
  final prefs = GetIt.I<UserPreferences>();
  final client = GetIt.I<MediaServerClient>();
  final seerrPrefs = GetIt.I<SeerrPreferences>();
  final _rows = GlobalKey<HomeRowListState>();
  final _top = ValueNotifier(true);
  final _paused = ValueNotifier(false);
  final _all = FocusNode(debugLabel: 'categoryAll');
  // A new brand or medium starts without the previous route's artwork.
  late final _selection = HomeRowSelection(
    isOnTop: () => mounted && (ModalRoute.isCurrentOf(context) ?? true),
  )..backdropUrl.value = null;
  CategoryHomeViewModel? _model;
  CategoryCursor? _grid;
  SeerrRepository? _repo;
  bool _failed = false;
  bool _initialized = false;
  bool _selected = false;
  AggregatedItem? _focusedBrand;
  late final String? _owner = prefs.activeProfileScopeSuffix();
  bool get _active =>
      mounted &&
      _owner == prefs.activeProfileScopeSuffix() &&
      !prefs.get(UserPreferences.kidsModeEnabled);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final locale = Localizations.localeOf(context);
    final l = AppLocalizations.of(context);
    final category = widget.category;
    final session = GetIt.I<SessionRepository>().tasterr;
    final discovery = GetIt.I<PluginSyncService>().seerrAvailable;
    if (!category.local) {
      try {
        final repo = await GetIt.I.getAsync<SeerrRepository>();
        await repo.ensureInitialized();
        if (!repo.isAvailable) throw StateError('Seerr unavailable');
        _repo = repo;
        if (!_active) return;
      } catch (_) {
        if (mounted) setState(() => _failed = true);
        return;
      }
    }
    if (!_active) return;
    CategoryCatalog createCatalog() => CategoryCatalog(
      preview: widget.preview,
      category: category,
      client: client,
      library: GetIt.I<RowDataSource>(),
      seerr: _repo,
      loader: SeerrRowLoader(prefs, combined: true),
      blockNsfw: seerrPrefs.blockNsfw,
      active: () => _active,
      taste: !discovery || session.status.value != TasterrStatus.connected
          ? null
          : () => loadTasterrFeed(
              session,
              const [
                SeerrRowType.tasterrRecommended,
                SeerrRowType.tasterrWatched,
                SeerrRowType.tasterrSimilar,
              ],
              tasterrLanguage(locale.languageCode, locale.countryCode),
              seerrPrefs.fetchLimit.limit,
              combined: true,
            ),
    );
    if (widget.gridOnly) {
      setState(() {
        _failed = false;
        final seed = widget.rowGrid?.cursor;
        _grid =
            seed != null &&
                seed.catalog.current &&
                seed.catalog.category.key == category.key
            ? seed
            : CategoryCursor(
                createCatalog(),
                seed?.rail ?? CategoryRail.popular,
              );
      });
      return;
    }
    final model = CategoryHomeViewModel(
      createCatalog,
      widget.layout,
      l.railTitle,
      brandsTitle: l.brandWorlds,
    );
    model.addListener(_selectFirst);
    setState(() {
      _model = model;
      _failed = false;
    });
    await model.refresh();
  }

  void _selectFirst() {
    final model = _model!;
    if (model.rows.isEmpty) {
      if (_selected) _select(null);
      _selected = false;
      if (!model.isLoading && !_all.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              model.rows.isEmpty &&
              ModalRoute.isCurrentOf(context) == true) {
            _all.requestFocus();
          }
        });
      }
      return;
    }
    if (_selected) {
      // A focused logo can be ready before its first confirmed title.
      // Refresh only the hero, never move focus to the newly arrived row.
      if (_focusedBrand case final brand?) _select(brand);
      return;
    }
    _selected = true;
    _select(model.rows.first.items.first);
  }

  void _select(AggregatedItem? item, {bool preserveBackground = false}) {
    _focusedBrand = item?.type == 'CategoryBrand' ? item : null;
    final rows = _model?.rows ?? const <HomeRow>[];
    final brand = _focusedBrand;
    final feature = brand == null
        ? null
        : rows
              .where((row) => row.id == 'category_${brand.id}')
              .firstOrNull
              ?.items
              .firstOrNull;
    // Touch has no persistent logo focus. Feature real content as soon as
    // it arrives instead of repeating the first logo in an empty hero.
    final selected =
        feature ??
        (brand != null && PlatformDetection.useMobileUi
            ? rows
                  .where((row) => !row.isBrandBar)
                  .firstOrNull
                  ?.items
                  .firstOrNull
            : null) ??
        item;
    _selection.select(
      selected,
      preserveBackground:
          preserveBackground ||
          !widget.layout.enabled(CategoryOption.background),
    );
  }

  Future<void> _pushBrand(
    MediaCategory brand,
    CategoryCatalog? preview, {
    bool grid = false,
    CategoryCursor? cursor,
  }) async {
    if (!_active || brand.brand == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoryEntry(
          category: brand,
          preview: preview,
          rowGrid: cursor == null ? null : (cursor: cursor, open: _open),
          uri: Uri(
            path: Destinations.seerrBrowse,
            queryParameters: {if (grid) 'grid': '1'},
          ),
          // A brand never falls back to the provider-wide Seerr browse screen.
          grid: const SizedBox.shrink(),
        ),
      ),
    );
    if (!_active) return;
    if (widget.layout.enabled(CategoryOption.background)) {
      _selection.restoreBackground();
    }
    _rows.currentState?.restoreReturnFocus();
  }

  void _updateStatus(AggregatedItem item, SeerrMediaInfo? info) {
    if (info?.status == SeerrMediaStatus.blocklisted ||
        info?.status4k == SeerrMediaStatus.blocklisted) {
      final grid = _grid;
      if (grid != null) {
        setState(() {
          grid.items.removeWhere(
            (i) => categoryItemKey(i) == categoryItemKey(item),
          );
        });
      }
      unawaited(_model?.refresh());
      return;
    }
    _patch(item, {'SeerrStatus': SeerrRowLoader.homeStatus(info)});
  }

  void _patch(AggregatedItem item, Map<String, dynamic> changes) {
    if (_grid case final grid?) {
      final index = grid.items.indexOf(item);
      if (index >= 0) {
        grid.items[index] = AggregatedItem(
          id: item.id,
          serverId: item.serverId,
          rawData: {...item.rawData, ...changes},
        );
      }
      return;
    }
    final updated = _model?.updateItem(item, changes);
    final selected = _selection.item.value;
    if (updated != null &&
        selected != null &&
        selected.serverId == item.serverId &&
        selected.type == item.type &&
        selected.id == item.id) {
      _selection.item.value = updated;
    }
  }

  // Refresh only the opened title. Rebuilding the catalog here would lose
  // cursor positions and could move a focused card to a different row.
  Future<void> _open(AggregatedItem item, {bool autoPlay = false}) async {
    if (!_active) return;
    if (item.type == 'CategoryBrand') {
      final brand = CategoryBrand.values.asNameMap()[item.rawData['Brand']];
      if (brand != null && widget.category.brands.contains(brand)) {
        await _pushBrand(
          widget.category.forBrand(brand),
          _model?.brandCatalog(brand),
        );
      }
      return;
    }
    final external = item.serverId == 'seerr';
    await context.push(
      autoPlay && !external
          ? Destinations.item(item.id, serverId: item.serverId, autoPlay: true)
          : homeDetailDestination(item),
      extra: external || autoPlay ? null : item,
    );
    if (!_active) return;
    if (widget.layout.enabled(CategoryOption.background)) {
      _selection.restoreBackground();
    }
    try {
      if (!external) {
        final data = await client.itemsApi.getItem(item.id, fields: 'UserData');
        if (_active &&
            data['Id'] == item.id &&
            data['UserData'] is Map<String, dynamic>) {
          _patch(item, {'UserData': data['UserData']});
        }
        return;
      }
      final id = int.tryParse(item.id);
      if (id == null || _repo == null) return;
      final tv = item.type == 'Series';
      final series = tv ? await _repo!.getTvDetails(id) : null;
      final movie = tv ? null : await _repo!.getMovieDetails(id);
      final info = series?.mediaInfo ?? movie?.mediaInfo;
      if (!_active ||
          (series?.id ?? movie?.id) != id ||
          (info?.tmdbId ?? id) != id) {
        return;
      }
      _updateStatus(item, info);
    } catch (_) {
      // A failed refresh must leave the last confirmed state visible.
    }
  }

  @override
  void dispose() {
    if (_grid != widget.rowGrid?.cursor) _grid?.catalog.close();
    _model?.dispose();
    _selection.dispose();
    _top.dispose();
    _paused.dispose();
    _all.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = _model;
    final l = AppLocalizations.of(context);
    final layout = widget.layout;
    if (_grid case final cursor?) {
      final seed = widget.rowGrid;
      final title = seed == null || seed.cursor.previewBrand != null
          ? widget.category.heading
          : '${widget.category.name} · ${l.railTitle(cursor.rail, cursor.catalog.relatedName)}';
      return CategoryRowGrid(
        row: HomeRow(
          id: 'category_all',
          title: title,
          rowType: HomeRowType.pluginDynamic,
          categoryLayout: layout,
        ),
        cursor: cursor,
        onOpen: seed != null && cursor == seed.cursor ? seed.open : _open,
        mediaSelector: widget.mediaSelector,
        onSettings: widget.onSettings,
      );
    }
    final size = MediaQuery.sizeOf(context);
    final height = CategoryHeader.extent(
      size,
      layout,
      MediaQuery.textScalerOf(context).scale(1),
    );
    final backdrop = prefs.resolveHomeBackdropStyle();
    final side =
        !PlatformDetection.useMobileUi &&
        prefs.get(UserPreferences.navbarPosition) != NavbarPosition.top;
    final header = Padding(
      padding: EdgeInsetsDirectional.only(
        start: side
            ? 84
            : PlatformDetection.useMobileUi
            ? 16
            : 32,
        top: PlatformDetection.isTV && !side && height >= 160 ? 16 : 0,
        end: 16,
      ),
      child: ValueListenableBuilder<AggregatedItem?>(
        valueListenable: _selection.item,
        builder: (context, item, _) => CategoryHeader(
          name: widget.category.heading,
          logo: widget.category.logo,
          layout: layout,
          item: item,
          allFocus: _all,
          mediaSelector: widget.mediaSelector,
          onAll: widget.category.brand == null
              ? widget.onAll
              : () => _pushBrand(widget.category, model?.catalog, grid: true),
          onSettings: widget.onSettings,
          onDown: () => _rows.currentState?.focusRows(),
          onPlay:
              item == null ||
                  item.type == 'CategoryBrand' ||
                  item.serverId == 'seerr' ||
                  item.rawData['PlayAccess'] == 'None'
              ? null
              : () => _open(item, autoPlay: true),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: AppColorScheme.background,
      body: NavigationLayout(
        activeRoute: widget.category.local
            ? Destinations.home
            : Destinations.seerrDiscover,
        showBackButton: true,
        child: QuickReturnWrapper(
          isAtStart: _top,
          onReturn: () => _rows.currentState?.returnToTop(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (layout.enabled(CategoryOption.background) &&
                  backdrop != UserPreferences.homeBackdropOff)
                ValueListenableBuilder<String?>(
                  valueListenable: _selection.backdropUrl,
                  builder: (context, url, _) {
                    if (url == null) return const SizedBox.shrink();
                    return HomeBackdrop(
                      url: url,
                      blurAmount: prefs
                          .get(UserPreferences.browsingBackgroundBlurAmount)
                          .toDouble(),
                      style: PlatformDetection.useMobileUi
                          ? UserPreferences.homeBackdropFullScreen
                          : backdrop,
                    );
                  },
                ),
              const HomeGradientScrim(),
              if (model == null)
                Center(
                  child: _failed
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(widget.category.name),
                            FilledButton(
                              autofocus: true,
                              onPressed: _load,
                              child: Text(l.retry),
                            ),
                            TextButton(
                              onPressed: widget.category.brand == null
                                  ? widget.onAll
                                  : () => _pushBrand(
                                      widget.category,
                                      null,
                                      grid: true,
                                    ),
                              child: Text(l.allCategoryItems),
                            ),
                          ],
                        )
                      : const CircularProgressIndicator(),
                )
              else
                HomeRowList(
                  key: _rows,
                  viewModel: model,
                  mediaBarViewModel: null,
                  prefs: prefs,
                  selectedItemNotifier: _selection.item,
                  onItemSelected: _select,
                  isHoverPausedNotifier: _paused,
                  isScrolledToTopNotifier: _top,
                  hostRoute: switch (widget.category.kind) {
                    CategoryKind.libraryGenre => Destinations.genreBrowse,
                    CategoryKind.libraryStudio => Destinations.studioBrowse,
                    _ => Destinations.seerrBrowse,
                  },
                  onUpFromTop: _all.requestFocus,
                  topBar: header,
                  topBarExtent: height,
                  categoryLayout: layout,
                  showRowSubtitles: false,
                  focusMemoryPrefix: 'category_${widget.category.key}_',
                  autofocusFirstRow: true,
                  onOpenCategoryItem: _open,
                  onSeeAll: (row) {
                    final cursor = model.cursor(row);
                    if (cursor == null) return;
                    if (cursor.catalog.category.brand != null) {
                      unawaited(
                        _pushBrand(
                          cursor.catalog.category,
                          cursor.catalog,
                          grid: true,
                          cursor: cursor,
                        ),
                      );
                      return;
                    }
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CategoryRowGrid(
                          row: row,
                          cursor: cursor,
                          onOpen: _open,
                        ),
                      ),
                    );
                  },
                  emptyBuilder: (_) => Padding(
                    padding: EdgeInsets.only(top: height),
                    child: Center(
                      child: model.failed
                          ? FilledButton(
                              onPressed: model.refresh,
                              child: Text(l.retry),
                            )
                          : Text(
                              widget.category.brand == null
                                  ? l.noResults
                                  : l.brandEmpty(
                                      widget.category.name,
                                      widget.category.tv,
                                    ),
                              textAlign: TextAlign.center,
                            ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
