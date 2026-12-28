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
import '../../../data/models/media_category.dart';
import '../../../data/repositories/seerr_repository.dart';
import '../../../data/services/category_catalog.dart';
import '../../../data/services/plugin_sync_service.dart';
import '../../../data/services/row_data_source.dart';
import '../../../data/services/seerr/seerr_api_models.dart';
import '../../../data/services/seerr/tasterr_feed.dart';
import '../../../data/viewmodels/category_home_view_model.dart';
import '../../../data/viewmodels/seerr_media_detail_view_model.dart';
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
import '../../widgets/seerr/seerr_request_dialog.dart';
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
  });
  final MediaCategory category;
  final Uri uri;
  final Widget grid;

  static Widget? settingsTile(BuildContext context) {
    final state = context.findAncestorStateOfType<_CategoryEntryState>();
    if (state == null || !state.supported) return null;
    return Builder(
      builder: (dialog) => ListTile(
        leading: const Icon(Icons.dashboard_customize_outlined),
        title: Text(AppLocalizations.of(dialog).categoryViews),
        onTap: () {
          Navigator.of(dialog).pop();
          state.settings();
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
  MediaCategory get category => widget.category;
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
          categoryKey: category.key,
          name: category.name,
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
              category.key,
            );
        if (!supported ||
            widget.uri.queryParameters['grid'] == '1' ||
            layout.enabled(CategoryOption.grid)) {
          return KeyedSubtree(
            key: ValueKey(prefs.get(UserPreferences.blockedParentalRatings)),
            child: widget.grid,
          );
        }
        return _CategoryHome(
          key: ValueKey(
            '${category.key}:${jsonEncode(layout.toJson())}:${prefs.get(UserPreferences.blockedParentalRatings)}',
          ),
          category: category,
          layout: layout,
          onSettings: settings,
          onAll: () => context.push(
            widget.uri
                .replace(
                  queryParameters: {...widget.uri.queryParameters, 'grid': '1'},
                )
                .toString(),
            extra: category.logo,
          ),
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
    required this.onAll,
  });
  final MediaCategory category;
  final CategoryLayout layout;
  final VoidCallback onSettings, onAll;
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
  final _details = FocusNode(debugLabel: 'categoryDetails');
  late final _selection = HomeRowSelection(
    isOnTop: () => mounted && (ModalRoute.isCurrentOf(context) ?? true),
  );
  CategoryHomeViewModel? _model;
  SeerrRepository? _repo;
  bool _busy = false;
  bool _failed = false;
  bool _initialized = false;
  bool _selected = false;
  bool _allowed = false;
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
    Future<SeerrUser>? viewer;
    if (!category.local) {
      try {
        final repo = await GetIt.I.getAsync<SeerrRepository>();
        await repo.ensureInitialized();
        if (!repo.isAvailable) throw StateError('Seerr unavailable');
        _repo = repo;
        if (!_active) return;
        viewer = repo.getCurrentUser();
        unawaited(_permission(viewer));
      } catch (_) {
        if (mounted) setState(() => _failed = true);
        return;
      }
    }
    if (!_active) return;
    final model = CategoryHomeViewModel(
      () => CategoryCatalog(
        category: category,
        client: client,
        library: GetIt.I<RowDataSource>(),
        seerr: _repo,
        viewer: viewer,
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
      ),
      widget.layout,
      l.railTitle,
    );
    model.addListener(_selectFirst);
    setState(() {
      _model = model;
      _failed = false;
    });
    await model.refresh();
  }

  Future<void> _permission(Future<SeerrUser> viewer) async {
    try {
      final user = await viewer;
      if (!_active) return;
      setState(() => _allowed = _mayRequest(user, widget.category.tv));
    } catch (_) {}
  }

  bool _mayRequest(SeerrUser user, bool tv) =>
      user.hasPermission(SeerrPermission.request) ||
      user.hasPermission(
        tv ? SeerrPermission.requestTv : SeerrPermission.requestMovie,
      );

  void _selectFirst() {
    final model = _model!;
    if (model.rows.isEmpty) {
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
    if (_selected) return;
    _selected = true;
    _selection.select(
      model.rows.first.items.first,
      preserveBackground: !widget.layout.enabled(CategoryOption.background),
    );
  }

  Future<void> _request(AggregatedItem item) async {
    if (_busy || !_active || _repo == null) return;
    setState(() => _busy = true);
    final vm = SeerrMediaDetailViewModel(_repo!, seerrPrefs);
    try {
      final tv = item.type == 'Series';
      await vm.load(item.id, tv ? 'tv' : 'movie');
      if (!mounted || !_active || ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      final state = vm.state;
      if (state.tmdbId.toString() != item.id ||
          state.isTv != tv ||
          state.currentUser == null ||
          !_mayRequest(state.currentUser!, tv) ||
          state.isAvailableAnyQuality ||
          state.allActiveRequests.isNotEmpty ||
          state.hd.hasAnyState ||
          state.uhd.hasAnyState) {
        if (state.tmdbId.toString() == item.id) {
          _updateStatus(item, state.mediaInfo);
        }
        if (mounted) unawaited(_open(item));
        return;
      }
      await showSeerrRequestDialog(context: context, vm: vm, is4k: false);
      if (vm.state.isRequesting) {
        final finished = Completer<void>();
        void check() {
          if (!vm.state.isRequesting && !finished.isCompleted) {
            finished.complete();
          }
        }

        vm.addListener(check);
        await finished.future.timeout(
          const Duration(seconds: 60),
          onTimeout: () {},
        );
        vm.removeListener(check);
      }
      if (!_active) return;
      if (vm.state.requestSuccess != null) {
        _updateStatus(item, vm.state.mediaInfo, submitted: true);
      } else if (vm.state.requestError != null || vm.state.isRequesting) {
        if (mounted) unawaited(_open(item));
      }
    } finally {
      vm.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  void _updateStatus(
    AggregatedItem item,
    SeerrMediaInfo? info, {
    bool submitted = false,
  }) {
    if (info?.status == SeerrMediaStatus.blocklisted ||
        info?.status4k == SeerrMediaStatus.blocklisted) {
      unawaited(_model?.refresh());
      return;
    }
    var status = SeerrRowLoader.homeStatus(info);
    if (submitted && status == SeerrMediaStatus.notRequested) {
      status = SeerrMediaStatus.pending;
    }
    _patch(item, {'SeerrStatus': status});
  }

  void _patch(AggregatedItem item, Map<String, dynamic> changes) {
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
    _model?.dispose();
    _selection.dispose();
    _top.dispose();
    _paused.dispose();
    _all.dispose();
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = _model;
    final l = AppLocalizations.of(context);
    final layout = widget.layout;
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
      padding: EdgeInsetsDirectional.only(start: side ? 84 : 20, end: 16),
      child: ValueListenableBuilder<AggregatedItem?>(
        valueListenable: _selection.item,
        builder: (context, item, _) => CategoryHeader(
          name: widget.category.name,
          logo: widget.category.logo,
          layout: layout,
          item: item,
          allFocus: _all,
          detailsFocus: _details,
          busy: _busy,
          onAll: widget.onAll,
          onSettings: widget.onSettings,
          onDown: () => _rows.currentState?.focusRows(),
          onDetails: item == null ? null : () => _open(item),
          onPlay:
              item == null ||
                  item.serverId == 'seerr' ||
                  item.rawData['PlayAccess'] == 'None'
              ? null
              : () => _open(item, autoPlay: true),
          onRequest:
              item != null &&
                  item.serverId == 'seerr' &&
                  item.seerrStatus == SeerrMediaStatus.notRequested &&
                  _allowed
              ? () => _request(item)
              : null,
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
                  builder: (context, url, _) => HomeBackdrop(
                    url: url,
                    blurAmount: prefs
                        .get(UserPreferences.browsingBackgroundBlurAmount)
                        .toDouble(),
                    style: PlatformDetection.useMobileUi
                        ? UserPreferences.homeBackdropFullScreen
                        : backdrop,
                  ),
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
                              onPressed: widget.onAll,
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
                  onItemSelected: (item, {preserveBackground = false}) {
                    _selection.select(
                      item,
                      preserveBackground:
                          preserveBackground ||
                          !layout.enabled(CategoryOption.background),
                    );
                  },
                  isHoverPausedNotifier: _paused,
                  isScrolledToTopNotifier: _top,
                  hostRoute: switch (widget.category.kind) {
                    CategoryKind.libraryGenre => Destinations.genreBrowse,
                    CategoryKind.libraryStudio => Destinations.studioBrowse,
                    _ => Destinations.seerrBrowse,
                  },
                  onUpFromTop: () =>
                      (_details.context == null ? _all : _details)
                          .requestFocus(),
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
                          : Text(l.noResults),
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
