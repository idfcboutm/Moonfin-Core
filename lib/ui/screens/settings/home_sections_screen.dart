import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:server_core/server_core.dart';

import '../../../data/models/aggregated_item.dart';
import '../../../data/repositories/multi_server_repository.dart';
import '../../../data/repositories/seerr_repository.dart';
import '../../../data/services/seerr/seerr_discover_sliders.dart';
import '../../../data/utils/playlist_utils.dart';
import '../../../data/services/plugin_sync_service.dart';
import '../../../preference/home_rows.dart';
import '../../../preference/home_section_config.dart';
import '../../../preference/preference_constants.dart';
import '../../../preference/user_preferences.dart';
import '../../../preference/seerr_preferences.dart';
import '../../../util/focus/scroll_utils.dart';
import '../../../util/platform_detection.dart';
import '../../../util/server_section_title.dart';
import '../../../util/home_row_server.dart';
import '../../../util/server_url.dart';
import '../../util/home_row_title_localizer.dart';
import '../../widgets/skeleton/skeleton_shimmer.dart';
import '../../widgets/settings/clean_settings_typography.dart';
import '../../widgets/settings/preference_tiles.dart';
import '../../widgets/settings/settings_panel.dart';
import '../../widgets/settings/settings_preview_scope.dart';
import 'live_preview/preview_row_options_home.dart';
import '../../../l10n/app_localizations.dart';
import '../../../util/signed_in_server_features.dart';
import 'home_row_settings_screen.dart';
import 'settings_app_bar.dart';

const double _kHomeSectionTileRadius = 16;
const EdgeInsets _kHomeSectionTileContentPadding = EdgeInsets.symmetric(
  horizontal: 16,
  vertical: 8,
);
const EdgeInsets _kHomeSectionTileOuterPadding = EdgeInsets.fromLTRB(
  12,
  4,
  12,
  4,
);

BoxDecoration _homeSectionTileDecoration(
  BuildContext context, {
  required bool focused,
  HomeSectionType? type,
  bool mergeEnabled = false,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  final borderTokens = ThemeRegistry.active.borders;
  final baseBorder = borderTokens.cardBorder.color;
  final unfocusedBorderColor = baseBorder.a == 0
      ? AppColorScheme.onSurface.withValues(alpha: 0.16)
      : baseBorder.withValues(alpha: 0.55);

  return BoxDecoration(
    color: focused
        ? AppColorScheme.onSurface
        : colorScheme.surfaceContainerLow.withValues(alpha: 0.82),
    borderRadius: AppRadius.circular(_kHomeSectionTileRadius),
    border: Border.fromBorderSide(
      (focused ? borderTokens.focusBorder : borderTokens.cardBorder).copyWith(
        color: focused
            ? AppColorScheme.accent.withValues(alpha: 0.72)
            : unfocusedBorderColor,
        width: 1.0,
      ),
    ),
    boxShadow: focused
        ? (borderTokens.focusGlow.isNotEmpty
              ? borderTokens.focusGlow
              : [
                  BoxShadow(
                    color: AppColorScheme.accent.withValues(alpha: 0.22),
                    blurRadius: 14,
                    spreadRadius: 0.5,
                  ),
                ])
        : null,
  );
}

String manageHomeRowsLabel(AppLocalizations l10n) => l10n.settingsBrowseRows;

class HomeSectionsScreen extends StatefulWidget {
  const HomeSectionsScreen({super.key});

  @override
  State<HomeSectionsScreen> createState() => _HomeSectionsScreenState();
}

class _HomeSectionsScreenState extends State<HomeSectionsScreen> {
  final _prefs = GetIt.instance<UserPreferences>();
  late List<HomeSectionConfig> _sections;
  HomeSectionConfig? _mediaBarConfig;
  final _focusNodes = <FocusNode>[];
  final Map<String, FocusNode> _focusNodesByStableId = {};
  bool _isLoading = true;
  bool _showOverlay = true;

  /// Arrange Rows on TV. While it's on, Select turns rows on and off and
  /// Left and Right move them instead of opening a row's page.
  bool _arranging = false;

  final Set<String> _emptySectionIds = {};

  /// Turns false once the server answers with no Live TV channels, which hides
  /// the rows that need Live TV.
  bool _serverHasLiveTv = true;

  /// Read once: who is signed in doesn't change while this screen is open.
  final bool _liveTvOnAnyServer = liveTvOnAnySignedInServer();
  final bool _musicOnAnyServer = musicOnAnySignedInServer();
  final bool _playlistsOnAnyServer = playlistsOnAnySignedInServer();

  /// Seerr slider rows whose slider Seerr still has but this client can't
  /// show, so they stay in the layout without being offered.
  Set<String> _unshownSeerrSliderIds = const {};

  /// The names of the other servers signed in on this device, by address, so
  /// a collection picked from one of them says where it's from.
  Map<String, String> _otherServerNames = const {};

  String? _otherServerName(HomeSectionConfig section) =>
      _otherServerNames[normalizeServerBaseUrl(section.serverId ?? '')];

  static FavoriteTypeFilter _favoriteFilterForSection(HomeSectionType type) {
    return switch (type) {
      HomeSectionType.favoriteMovies => FavoriteTypeFilter.movie,
      HomeSectionType.favoriteSeries => FavoriteTypeFilter.series,
      HomeSectionType.favoriteEpisodes => FavoriteTypeFilter.episode,
      HomeSectionType.favoritePeople => FavoriteTypeFilter.person,
      HomeSectionType.favoriteArtists => FavoriteTypeFilter.musicArtist,
      HomeSectionType.favoriteMusicVideos => FavoriteTypeFilter.musicVideo,
      HomeSectionType.favoriteAlbums => FavoriteTypeFilter.musicAlbum,
      HomeSectionType.favoriteSongs => FavoriteTypeFilter.audio,
      _ => FavoriteTypeFilter.all,
    };
  }

  Future<void> _checkEmptyStates() async {
    if (!mounted) return;

    final client = GetIt.instance<MediaServerClient>();
    final userId = client.userId;

    final tasks = <Future<void>>[];

    final newEmptyIds = <String>{};
    var hasLiveTv = true;
    void setEmpty(String stableId, bool isEmpty) {
      if (isEmpty) {
        newEmptyIds.add(stableId);
      } else {
        newEmptyIds.remove(stableId);
      }
    }

    for (final section in _sections) {
      final stableId = section.stableId;
      if (section.isBuiltin) {
        switch (section.type) {
          case HomeSectionType.resume:
            // Skip Continue Watching as it populates/removes as needed
            break;
          case HomeSectionType.resumeAudio:
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getResumeItems(
                  mediaTypes: 'Audio',
                  limit: 1,
                );
                final items = response['Items'] as List? ?? [];
                setEmpty(stableId, items.isEmpty);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.resumeBook:
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getResumeItems(
                  includeItemTypes: const ['Book'],
                  limit: 1,
                );
                final items = response['Items'] as List? ?? [];
                setEmpty(stableId, items.isEmpty);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.nextUp:
            // Skip Next Up as it's a core empty state fallback/always selectable
            break;
          case HomeSectionType.playlists:
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getItems(
                  includeItemTypes: const ['Playlist'],
                  limit: 1,
                  recursive: true,
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                setEmpty(stableId, total == 0);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.favoriteMovies:
          case HomeSectionType.favoriteSeries:
          case HomeSectionType.favoriteEpisodes:
          case HomeSectionType.favoritePeople:
          case HomeSectionType.favoriteArtists:
          case HomeSectionType.favoriteMusicVideos:
          case HomeSectionType.favoriteAlbums:
          case HomeSectionType.favoriteSongs:
            final filter = _favoriteFilterForSection(section.type);
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getItems(
                  isFavorite: true,
                  includeItemTypes: filter.itemTypes,
                  limit: 1,
                  recursive: true,
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                setEmpty(stableId, total == 0);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.collections:
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getItems(
                  includeItemTypes: const ['BoxSet'],
                  limit: 1,
                  recursive: true,
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                setEmpty(stableId, total == 0);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.genres:
            tasks.add(() async {
              try {
                final includeItemTypes = _prefs
                    .get(UserPreferences.genresRowItemFilter)
                    .includeItemTypes;
                final response = await client.itemsApi.getGenres(
                  userId: userId,
                  recursive: true,
                  limit: 1,
                  includeItemTypes: includeItemTypes,
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                setEmpty(stableId, total == 0);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.studios:
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getStudios(
                  userId: userId,
                  recursive: true,
                  limit: 1,
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                setEmpty(stableId, total == 0);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.audioArtists:
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getItems(
                  includeItemTypes: const ['MusicArtist'],
                  limit: 1,
                  recursive: true,
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                final items = response['Items'] as List? ?? [];
                setEmpty(stableId, total == 0 && items.isEmpty);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.audioAlbums:
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getItems(
                  includeItemTypes: const ['MusicAlbum'],
                  limit: 1,
                  recursive: true,
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                final items = response['Items'] as List? ?? [];
                setEmpty(stableId, total == 0 && items.isEmpty);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.audioPlaylists:
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getItems(
                  includeItemTypes: const ['Playlist'],
                  recursive: true,
                  fields: 'ChildCount,RecursiveItemCount',
                );
                final rawItems = response['Items'] as List? ?? [];
                final parsedItems = rawItems.map((item) {
                  final data = item as Map<String, dynamic>;
                  return AggregatedItem(
                    id: data['Id']?.toString() ?? '',
                    serverId: '',
                    rawData: data,
                  );
                }).toList();
                final filtered = await filterBrowsablePlaylists(
                  client,
                  parsedItems,
                  mediaType: 'Audio',
                );
                setEmpty(stableId, filtered.isEmpty);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.activeRecordings:
            tasks.add(() async {
              try {
                final response = await client.liveTvApi.getRecordings(limit: 1);
                final items = response['Items'] as List? ?? [];
                setEmpty(stableId, items.isEmpty);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.liveTv:
            tasks.add(() async {
              try {
                final response = await client.liveTvApi.getChannels(
                  userId: userId,
                  limit: 1,
                );
                final items = response['Items'] as List? ?? [];
                setEmpty(stableId, items.isEmpty);
                hasLiveTv = items.isNotEmpty;
              } catch (_) {}
            }());
            break;
          case HomeSectionType.onNow:
            tasks.add(() async {
              try {
                final response = await client.liveTvApi.getRecommendedPrograms(
                  limit: 1,
                  isAiring: true,
                );
                final items = response['Items'] as List? ?? [];
                setEmpty(stableId, items.isEmpty);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.libraryTilesSmall:
          case HomeSectionType.libraryButtons:
            tasks.add(() async {
              try {
                final response = await client.userViewsApi.getUserViews();
                final items = response['Items'] as List? ?? [];
                setEmpty(stableId, items.isEmpty);
              } catch (_) {}
            }());
            break;
          case HomeSectionType.latestMedia:
            // Skip Latest Media as it's a core empty state fallback/always selectable
            break;
          case HomeSectionType.recentlyReleased:
            // Skip Recently Released as it's a core empty state fallback/always selectable
            break;
          default:
            break;
        }
      } else if (section.isPluginDynamic) {
        if (section.pluginSource == HomeSectionPluginSource.collections) {
          final collectionId = section.pluginAdditionalData;
          if (collectionId != null && collectionId.isNotEmpty) {
            tasks.add(() async {
              try {
                final response = await client.itemsApi.getItems(
                  parentId: collectionId,
                  limit: 1,
                  recursive: true,
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                setEmpty(stableId, total == 0);
              } catch (_) {}
            }());
          }
        } else if (section.pluginSource == HomeSectionPluginSource.genres) {
          final genreId = section.pluginAdditionalData;
          if (genreId != null && genreId.isNotEmpty) {
            tasks.add(() async {
              try {
                final includeItemTypes = _prefs
                    .get(UserPreferences.genresRowItemFilter)
                    .includeItemTypes;
                final response = await client.itemsApi.getItems(
                  genreIds: [genreId],
                  limit: 1,
                  recursive: true,
                  includeItemTypes: includeItemTypes,
                  excludeItemTypes: const ['Episode'],
                );
                final total = response['TotalRecordCount'] as int? ?? 0;
                setEmpty(stableId, total == 0);
              } catch (_) {}
            }());
          }
        }
      }
    }

    await Future.wait(tasks);

    if (mounted) {
      setState(() {
        _emptySectionIds
          ..clear()
          ..addAll(newEmptyIds);
        _serverHasLiveTv = hasLiveTv;
      });
    }
  }

  bool _isFavoriteSectionType(HomeSectionType type) {
    return switch (type) {
      HomeSectionType.favoriteMovies ||
      HomeSectionType.favoriteSeries ||
      HomeSectionType.favoriteEpisodes ||
      HomeSectionType.favoritePeople ||
      HomeSectionType.favoriteArtists ||
      HomeSectionType.favoriteMusicVideos ||
      HomeSectionType.favoriteAlbums ||
      HomeSectionType.favoriteSongs => true,
      _ => false,
    };
  }

  bool _isAudioSectionType(HomeSectionType type) {
    return type == HomeSectionType.audioArtists ||
        type == HomeSectionType.audioAlbums ||
        type == HomeSectionType.audioPlaylists;
  }

  /// Every music section, the audio rows and the music favorites alike.
  static bool _isMusicSectionType(HomeSectionType type) => const {
    HomeSectionType.resumeAudio,
    HomeSectionType.audioArtists,
    HomeSectionType.audioAlbums,
    HomeSectionType.audioPlaylists,
    HomeSectionType.favoriteArtists,
    HomeSectionType.favoriteMusicVideos,
    HomeSectionType.favoriteAlbums,
    HomeSectionType.favoriteSongs,
  }.contains(type);

  bool _isSinceYouWatchedSectionType(HomeSectionType type) {
    return type == HomeSectionType.sinceYouWatched1 ||
        type == HomeSectionType.sinceYouWatched2 ||
        type == HomeSectionType.sinceYouWatched3 ||
        type == HomeSectionType.sinceYouWatched4 ||
        type == HomeSectionType.sinceYouWatched5;
  }

  int _getSinceYouWatchedIndex(HomeSectionType type) {
    switch (type) {
      case HomeSectionType.sinceYouWatched1:
        return 1;
      case HomeSectionType.sinceYouWatched2:
        return 2;
      case HomeSectionType.sinceYouWatched3:
        return 3;
      case HomeSectionType.sinceYouWatched4:
        return 4;
      case HomeSectionType.sinceYouWatched5:
        return 5;
      default:
        return 0;
    }
  }

  bool _isCollectionsSectionType(HomeSectionType type) {
    return type == HomeSectionType.collections;
  }

  bool _isGenresSectionType(HomeSectionType type) {
    return type == HomeSectionType.genres;
  }

  bool _isPlaylistsSectionType(HomeSectionType type) {
    return type == HomeSectionType.playlists;
  }

  // Never insert newly discovered rows between existing slots.
  void _addSection(HomeSectionConfig cfg) => _sections.add(cfg);

  bool _isImdbSectionType(HomeSectionType type) {
    return type == HomeSectionType.imdbTop250Movies ||
        type == HomeSectionType.imdbTop250TvShows ||
        type == HomeSectionType.imdbMostPopularMovies ||
        type == HomeSectionType.imdbMostPopularTvShows ||
        type == HomeSectionType.imdbLowestRatedMovies;
  }

  bool _isTmdbSectionType(HomeSectionType type) =>
      UserPreferences.isTmdbSectionType(type);

  bool _isHiddenByRowVisibilityGates(HomeSectionConfig section) {
    final showFavoritesRows = _prefs.get(UserPreferences.displayFavoritesRows);
    final showCollectionsRows = _prefs.get(
      UserPreferences.displayCollectionsRows,
    );
    final showGenresRows = _prefs.get(UserPreferences.displayGenresRows);
    final showPlaylistsRows = _prefs.get(UserPreferences.displayPlaylistsRows);
    final showSeerrRows = GetIt.instance<PluginSyncService>().seerrAvailable;

    final hiddenByFavorites =
        !showFavoritesRows && _isFavoriteSectionType(section.type);
    final hiddenByCollections =
        !showCollectionsRows &&
        ((section.isBuiltin && _isCollectionsSectionType(section.type)) ||
            (section.isPluginDynamic &&
                section.pluginSource == HomeSectionPluginSource.collections));
    final hiddenByServer =
        section.pluginSource == HomeSectionPluginSource.collections &&
        _otherServerName(section) != null &&
        !_prefs.get(UserPreferences.enableMultiServerLibraries);
    final hiddenByGenres =
        !showGenresRows &&
        ((section.isBuiltin && _isGenresSectionType(section.type)) ||
            (section.isPluginDynamic &&
                section.pluginSource == HomeSectionPluginSource.genres));
    final hiddenByPlaylists =
        !showPlaylistsRows &&
        ((section.isBuiltin && _isPlaylistsSectionType(section.type)) ||
            (section.isPluginDynamic &&
                section.pluginSource == HomeSectionPluginSource.playlists));
    final hiddenByStudios =
        section.type == HomeSectionType.studios &&
        !_prefs.get(UserPreferences.displayStudiosRows);
    // Also hidden when every signed-in server lacks Live TV (all Silo, say),
    // since the rows could never show anything.
    final hiddenByLiveTv =
        (!_serverHasLiveTv || !_liveTvOnAnyServer) &&
        (section.type == HomeSectionType.liveTv ||
            section.type == HomeSectionType.onNow ||
            section.type == HomeSectionType.activeRecordings);
    final hiddenBySeerr =
        (section.type.seerrRowType != null && !showSeerrRows) ||
        (isSeerrSliderSection(section) &&
            (!showSeerrRows ||
                _unshownSeerrSliderIds.contains(section.stableId)));
    final hiddenByExternal =
        GetIt.instance<PluginSyncService>().externalRowAvailable(
          section.type,
          serverBuildsSeasonal: () =>
              GetIt.instance<MediaServerClient>().itemsApi
                  is ServerHomeSectionsApi,
        ) ==
        false;

    final showAudioRows = _prefs.get(UserPreferences.displayAudioRows);
    final hiddenByAudio = !showAudioRows && _isAudioSectionType(section.type);

    final showSinceYouWatched = _prefs.get(
      UserPreferences.displaySinceYouWatchedRows,
    );
    final sinceYouWatchedNum = _prefs
        .get(UserPreferences.sinceYouWatchedNumRows)
        .value;

    final hiddenBySinceYouWatched =
        _isSinceYouWatchedSectionType(section.type) &&
        (!showSinceYouWatched ||
            _getSinceYouWatchedIndex(section.type) > sinceYouWatchedNum);

    // Every signed-in server lacks music (all Silo, say): its rows could never
    // show anything.
    final hiddenByMusic =
        _isMusicSectionType(section.type) && !_musicOnAnyServer;

    final hiddenByPlaylistSupport =
        section.type == HomeSectionType.playlists && !_playlistsOnAnyServer;

    return hiddenByFavorites ||
        hiddenByCollections ||
        hiddenByServer ||
        hiddenByGenres ||
        hiddenByPlaylists ||
        hiddenByStudios ||
        hiddenByLiveTv ||
        hiddenBySeerr ||
        hiddenByExternal ||
        hiddenByAudio ||
        hiddenBySinceYouWatched ||
        hiddenByMusic ||
        hiddenByPlaylistSupport;
  }

  List<int> _visibleSectionIndices() {
    final visible = <int>[];
    final mergeEnabled = _prefs.get(
      UserPreferences.mergeContinueWatchingNextUp,
    );
    final mergeCalendarsEnabled = _prefs.get(
      UserPreferences.mergeRadarrSonarrCalendars,
    );
    for (var i = 0; i < _sections.length; i++) {
      if (_isHiddenByRowVisibilityGates(_sections[i])) continue;
      if (mergeEnabled && _sections[i].type == HomeSectionType.nextUp) {
        continue;
      }
      if (mergeCalendarsEnabled &&
          _sections[i].type == HomeSectionType.sonarrCalendar) {
        continue;
      }
      visible.add(i);
    }
    return visible;
  }

  @override
  void initState() {
    super.initState();
    _homeRowsShown = _prefs.homeRowsSettings;
    _prefs.addListener(_homeRowsChanged);
    final all = _prefs.homeSectionsConfig;
    _mediaBarConfig = all
        .where((s) => s.type == HomeSectionType.mediaBar)
        .firstOrNull;
    _sections = all.where((s) => s.type != HomeSectionType.mediaBar).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final addedBuiltins = _ensureBuiltinSectionsPresent();
    _mergeDiscoveredPluginSections();

    _rebuildFocusNodes();
    if (addedBuiltins) {
      _persistSections(pushSync: false);
    }
    _refreshPluginSections();
  }

  bool _ensureBuiltinSectionsPresent() {
    final existingTypes = _sections
        .where((s) => s.isBuiltin)
        .map((s) => s.type)
        .toSet();
    var nextOrder = _sections.length;
    var changed = false;

    for (final type in HomeSectionType.values) {
      if (type == HomeSectionType.none || type == HomeSectionType.mediaBar) {
        continue;
      }
      if (existingTypes.contains(type)) continue;

      _addSection(
        HomeSectionConfig(type: type, enabled: false, order: nextOrder++),
      );
      changed = true;
    }

    return changed;
  }

  /// Probes for newly discovered plugin sections in the background and
  /// re-merges the result into the visible list.
  Future<void> _refreshPluginSections() async {
    final scope = _prefs.activeProfileScopeSuffix();
    setState(() {
      _isLoading = true;
      _showOverlay = true;
    });
    try {
      final collectionsFuture = _fetchCollectionsPerServer();
      final genresFuture = _fetchGenresForHomeSections();
      final playlistsFuture = _fetchPlaylistsForHomeSections();
      final seerrSlidersFuture = _fetchSeerrSlidersForHomeSections().timeout(
        const Duration(seconds: 2),
        onTimeout: () => null,
      );
      final serverSectionsFuture = _fetchServerSectionsForHomeSections();
      final discoveredCollections = await collectionsFuture;
      final discoveredGenres = await genresFuture;
      final discoveredPlaylists = await playlistsFuture;
      final discoveredSeerrSliders = await seerrSlidersFuture;
      final discoveredServerSections = await serverSectionsFuture;
      if (!mounted || scope != _prefs.activeProfileScopeSuffix()) return;
      var changed = false;
      setState(() {
        final mergedPluginSections = _mergeDiscoveredPluginSections();
        final mergedCollectionSections = [
          for (final MapEntry(key: serverId, value: collections)
              in discoveredCollections.entries)
            _mergeCollectionSections(serverId, collections),
        ].contains(true);
        final mergedGenreSections =
            discoveredGenres != null && _mergeGenreSections(discoveredGenres);
        final mergedPlaylistSections =
            discoveredPlaylists != null &&
            _mergePlaylistSections(discoveredPlaylists);
        final mergedSeerrSliderSections =
            discoveredSeerrSliders != null &&
            _mergeSeerrSliderSections(discoveredSeerrSliders);
        final mergedServerSections =
            discoveredServerSections != null &&
            _mergeServerSections(discoveredServerSections);

        changed =
            mergedPluginSections ||
            mergedCollectionSections ||
            mergedGenreSections ||
            mergedPlaylistSections ||
            mergedSeerrSliderSections ||
            mergedServerSections;
        _rebuildFocusNodes();
      });
      if (changed) {
        _persistSections(pushSync: false);
      }
      // The empty checks send a request per row, so the rows open without
      // waiting and the empty ones gray out as the answers come back.
      unawaited(_checkEmptyStates());
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        if (PlatformDetection.isTV) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            // The rows can't take focus while they load, so Settings parks it
            // on the reset button on the way in. The first row takes it over.
            final focused = FocusManager.instance.primaryFocus;
            if (focused != null && _focusNodes.contains(focused)) return;
            final first = _visibleSectionIndices().firstOrNull;
            if (first != null) _focusSectionAndEnsureVisible(first);
          });
        }
      }
    }
  }

  bool _mergeDiscoveredPluginSections() {
    return false;
  }

  /// This server's collections and, with multi-server libraries on, every
  /// other signed-in server's, by the address their rows are stamped with. A
  /// server that couldn't be reached is left out, so its rows are kept.
  Future<Map<String, List<_DiscoveredCollectionRow>>>
  _fetchCollectionsPerServer() async {
    final active = GetIt.instance<MediaServerClient>();
    var others = const <ServerUserSession>[];
    try {
      others = [
        for (final session
            in await GetIt.instance<MultiServerRepository>()
                .getLoggedInServers())
          if (normalizeServerBaseUrl(session.client.baseUrl) !=
              normalizeServerBaseUrl(active.baseUrl))
            session,
      ];
    } catch (_) {}
    _otherServerNames = {
      for (final session in others)
        normalizeServerBaseUrl(session.client.baseUrl): session.server.name,
    };

    final clients = [
      active,
      if (_prefs.get(UserPreferences.enableMultiServerLibraries))
        for (final session in others) session.client,
    ];
    final found = await Future.wait(
      clients.map(_fetchCollectionsForHomeSections),
    );
    return {
      for (var i = 0; i < clients.length; i++) clients[i].baseUrl: ?found[i],
    };
  }

  Future<List<_DiscoveredCollectionRow>?> _fetchCollectionsForHomeSections(
    MediaServerClient client,
  ) async {
    final showCollectionsRows = _prefs.get(
      UserPreferences.displayCollectionsRows,
    );
    if (!showCollectionsRows) return null;

    try {
      const pageSize = 250;
      var startIndex = 0;
      int? total;
      final all = <_DiscoveredCollectionRow>[];

      while (true) {
        final response = await client.itemsApi.getItems(
          includeItemTypes: const ['BoxSet'],
          sortBy: 'SortName',
          sortOrder: 'Ascending',
          recursive: true,
          startIndex: startIndex,
          limit: pageSize,
        );

        total ??= response['TotalRecordCount'] as int?;
        final items = (response['Items'] as List?) ?? const [];
        if (items.isEmpty) break;

        all.addAll(
          items
              .whereType<Map<String, dynamic>>()
              .where(
                (item) =>
                    (item['Id']?.toString() ?? '').isNotEmpty &&
                    (item['Name']?.toString() ?? '').isNotEmpty,
              )
              .map(
                (item) => _DiscoveredCollectionRow(
                  id: item['Id'].toString(),
                  name: item['Name'].toString(),
                ),
              ),
        );

        startIndex += items.length;
        if (items.length < pageSize) break;
        if (total != null && startIndex >= total) break;
      }

      return all;
    } catch (_) {
      return null;
    }
  }

  /// Whether a row stamped with [rowServerId] is on the server at
  /// [serverId], spelled the same way or not. A row of the active server's
  /// may also be stamped with an address no other saved server has
  /// ([isActiveServerRow]), so [otherServers] widens the match for it.
  bool _isRowOnServer(
    String? rowServerId,
    String serverId, {
    Set<String>? otherServers,
  }) {
    final active = GetIt.instance<MediaServerClient>().baseUrl;
    if (otherServers != null &&
        normalizeServerBaseUrl(serverId) == normalizeServerBaseUrl(active)) {
      return isActiveServerRow(rowServerId, active, otherServers);
    }
    return normalizeServerBaseUrl(rowServerId ?? '') ==
        normalizeServerBaseUrl(serverId);
  }

  /// Picks the row of [matches] to keep and adds the copies to drop to
  /// [folded]. A switched-on row under another address may belong to a server
  /// this device hasn't saved that shares the item id, so it's kept first and
  /// never dropped.
  int _keepOneOf(List<int> matches, String serverId, Set<String> folded) {
    bool foreignOn(int i) =>
        _sections[i].enabled &&
        !_isRowOnServer(_sections[i].serverId, serverId);
    final keep =
        matches.where(foreignOn).firstOrNull ??
        matches.where((i) => _sections[i].enabled).firstOrNull ??
        matches.first;
    for (final i in matches) {
      if (i != keep && !foreignOn(i)) folded.add(_sections[i].stableId);
    }
    return keep;
  }

  /// Lists [items] as [source] rows of [section] for the server at
  /// [serverId]: keeps the rows already there (a row Moonbase saved under
  /// another address of this server's included) with their names kept
  /// current, adds the new ones switched off, and drops the ones the server
  /// no longer has. Copies of a row left by older versions that missed the
  /// match are folded away ([_keepOneOf]). Only rows stamped with the server's
  /// own address are ever dropped as gone, so a row of a server that isn't
  /// signed in now is left alone.
  bool _mergePickedRows({
    required String serverId,
    required HomeSectionPluginSource source,
    required String section,
    required List<({String id, String name})> items,
  }) {
    var changed = false;
    final otherServers = otherSavedServerAddresses(
      GetIt.instance<MediaServerClient>().baseUrl,
    );
    final byItem = <String, List<int>>{};
    for (final (i, s) in _sections.indexed) {
      if (s.isPluginDynamic &&
          s.pluginSource == source &&
          s.pluginSection == section &&
          _isRowOnServer(s.serverId, serverId, otherServers: otherServers)) {
        (byItem[s.pluginAdditionalData ?? ''] ??= []).add(i);
      }
    }

    final keptIds = <String>{};
    final folded = <String>{};
    final added = <HomeSectionConfig>[];
    var nextOrder = _sections.length;
    final seen = <String>{};
    for (final item in items) {
      // Paging while the library changes can list an item twice.
      if (!seen.add(item.id)) continue;
      final matches = byItem[item.id];
      if (matches == null) {
        final cfg = HomeSectionConfig.pluginDynamic(
          serverId: serverId,
          pluginSection: section,
          pluginAdditionalData: item.id,
          pluginDisplayText: item.name,
          pluginSource: source,
          enabled: false,
          order: nextOrder++,
        );
        keptIds.add(cfg.stableId);
        added.add(cfg);
        continue;
      }
      final keep = _keepOneOf(matches, serverId, folded);
      if (_sections[keep].pluginDisplayText != item.name) {
        _sections[keep] = _sections[keep].copyWith(
          pluginDisplayText: item.name,
        );
        changed = true;
      }
      keptIds.add(_sections[keep].stableId);
    }
    for (final cfg in added) {
      _addSection(cfg);
      changed = true;
    }

    final before = _sections.length;
    _sections.removeWhere(
      (s) =>
          !keptIds.contains(s.stableId) &&
          (folded.contains(s.stableId) ||
              (s.isPluginDynamic &&
                  s.pluginSource == source &&
                  _isRowOnServer(s.serverId, serverId))),
    );
    if (_sections.length != before) changed = true;

    return changed;
  }

  bool _mergeCollectionSections(
    String serverId,
    List<_DiscoveredCollectionRow> discovered,
  ) => _mergePickedRows(
    serverId: serverId,
    source: HomeSectionPluginSource.collections,
    section: 'collection',
    items: [for (final c in discovered) (id: c.id, name: c.name)],
  );

  /// Null when the genres can't be read, so a failed read leaves the rows in
  /// place instead of reading as every genre having been deleted.
  Future<List<_DiscoveredGenreRow>?> _fetchGenresForHomeSections() async {
    final showGenresRows = _prefs.get(UserPreferences.displayGenresRows);
    if (!showGenresRows) return null;

    try {
      final client = GetIt.instance<MediaServerClient>();
      final includeItemTypes = _prefs
          .get(UserPreferences.genresRowItemFilter)
          .includeItemTypes;
      const pageSize = 250;
      var startIndex = 0;
      int? total;
      final all = <_DiscoveredGenreRow>[];

      while (true) {
        final response = await client.itemsApi.getGenres(
          sortBy: 'SortName',
          sortOrder: 'Ascending',
          recursive: true,
          startIndex: startIndex,
          limit: pageSize,
          fields: 'ItemCounts',
          includeItemTypes: includeItemTypes,
        );
        total ??= response['TotalRecordCount'] as int?;
        final items = (response['Items'] as List?) ?? const [];
        if (items.isEmpty) break;

        all.addAll(
          items
              .whereType<Map<String, dynamic>>()
              .where(
                (item) =>
                    (item['Id']?.toString() ?? '').isNotEmpty &&
                    (item['Name']?.toString() ?? '').isNotEmpty,
              )
              .map(
                (item) => _DiscoveredGenreRow(
                  id: item['Id'].toString(),
                  name: item['Name'].toString(),
                ),
              ),
        );

        startIndex += items.length;
        if (items.length < pageSize) break;
        if (total != null && startIndex >= total) break;
      }

      return all;
    } catch (_) {
      return null;
    }
  }

  /// Null when the playlists can't be read, so the rows stay in place.
  Future<List<_DiscoveredPlaylistRow>?> _fetchPlaylistsForHomeSections() async {
    final showPlaylistsRows = _prefs.get(UserPreferences.displayPlaylistsRows);
    if (!showPlaylistsRows) return null;

    try {
      final client = GetIt.instance<MediaServerClient>();
      const pageSize = 250;
      var startIndex = 0;
      int? total;
      final all = <_DiscoveredPlaylistRow>[];

      while (true) {
        final response = await client.itemsApi.getItems(
          includeItemTypes: const ['Playlist'],
          sortBy: 'SortName',
          sortOrder: 'Ascending',
          recursive: true,
          startIndex: startIndex,
          limit: pageSize,
        );

        total ??= response['TotalRecordCount'] as int?;
        final items = (response['Items'] as List?) ?? const [];
        if (items.isEmpty) break;

        all.addAll(
          items
              .whereType<Map<String, dynamic>>()
              .where(
                (item) =>
                    (item['Id']?.toString() ?? '').isNotEmpty &&
                    (item['Name']?.toString() ?? '').isNotEmpty,
              )
              .map(
                (item) => _DiscoveredPlaylistRow(
                  id: item['Id'].toString(),
                  name: item['Name'].toString(),
                ),
              ),
        );

        startIndex += items.length;
        if (items.length < pageSize) break;
        if (total != null && startIndex >= total) break;
      }

      return all;
    } catch (_) {
      return null;
    }
  }

  bool _mergePlaylistSections(List<_DiscoveredPlaylistRow> discovered) =>
      _mergePickedRows(
        serverId: GetIt.instance<MediaServerClient>().baseUrl,
        source: HomeSectionPluginSource.playlists,
        section: 'playlist',
        items: [for (final p in discovered) (id: p.id, name: p.name)],
      );

  bool _mergeGenreSections(List<_DiscoveredGenreRow> discovered) =>
      _mergePickedRows(
        serverId: GetIt.instance<MediaServerClient>().baseUrl,
        source: HomeSectionPluginSource.genres,
        section: 'genre',
        items: [for (final g in discovered) (id: g.id, name: g.name)],
      );

  /// The rows the active server curates itself (Silo's home sections), or
  /// null when it has none to offer or they couldn't be read, in which case
  /// the rows already listed are left as they are.
  Future<List<ServerHomeSection>?> _fetchServerSectionsForHomeSections() async {
    try {
      final api = GetIt.instance<MediaServerClient>().itemsApi;
      if (api is! ServerHomeSectionsApi) return null;
      return await (api as ServerHomeSectionsApi).getServerHomeSections();
    } catch (_) {
      return null;
    }
  }

  /// Lists the server's own rows as entries the user can switch on (off
  /// until then), keeps their titles current and drops the ones the server
  /// no longer has. Only this server's entries are touched.
  bool _mergeServerSections(List<ServerHomeSection> discovered) {
    final serverId = GetIt.instance<MediaServerClient>().baseUrl;
    var changed = false;
    _serverSections.clear();

    // Only rows stamped with this server's own address are dropped as gone;
    // one Moonbase saved under another of its addresses is still matched.
    final otherServers = otherSavedServerAddresses(serverId);
    bool isOwn(HomeSectionConfig s, {bool widened = false}) =>
        s.isPluginDynamic &&
        s.pluginSource == HomeSectionPluginSource.server &&
        _isRowOnServer(
          s.serverId,
          serverId,
          otherServers: widened ? otherServers : null,
        );

    // A row Moonbase's admin defaults added by type ("type:<kind>") already
    // stands for this server's first row of that kind, so only that one
    // isn't listed again.
    bool isType(HomeSectionConfig s) =>
        s.isPluginDynamic &&
        s.pluginSource == HomeSectionPluginSource.server &&
        (s.pluginSection ?? '').startsWith('type:');
    final byType = {
      for (final s in _sections)
        if (isType(s) &&
            ((s.serverId ?? '').isEmpty ||
                _isRowOnServer(
                  s.serverId,
                  serverId,
                  otherServers: otherServers,
                )))
          s.pluginSection,
    };

    final freshIds = <String>{};
    final folded = <String>{};
    var nextOrder = _sections.length;
    for (final section in discovered) {
      final standsIn = byType.remove('type:${section.kind}');
      // A "type:<kind>" row from Moonbase's defaults shows this section. It
      // takes the section's label while its name is the section's own title,
      // ignoring case as Home does, not a name the admin gave it.
      if (standsIn) {
        for (final s in _sections) {
          if (isType(s) &&
              s.pluginSection == 'type:${section.kind}' &&
              ((s.serverId ?? '').isEmpty ||
                  _isRowOnServer(
                    s.serverId,
                    serverId,
                    otherServers: otherServers,
                  )) &&
              (s.pluginDisplayText ?? '').toLowerCase() ==
                  section.title.toLowerCase()) {
            _serverSections[s.stableId] = section;
          }
        }
      }
      final cfg = HomeSectionConfig.pluginDynamic(
        serverId: serverId,
        pluginSection: section.id,
        pluginDisplayText: section.title,
        pluginSource: HomeSectionPluginSource.server,
        enabled: false,
        order: nextOrder++,
      );
      // A row Moonbase saved under another address of this server's is the
      // same row.
      final matches = [
        for (final (i, s) in _sections.indexed)
          if (isOwn(s, widened: true) && s.pluginSection == section.id) i,
      ];
      if (matches.isNotEmpty) {
        final idx = _keepOneOf(matches, serverId, folded);
        if (_sections[idx].pluginDisplayText != section.title) {
          _sections[idx] = _sections[idx].copyWith(
            pluginDisplayText: section.title,
          );
          changed = true;
        }
        freshIds.add(_sections[idx].stableId);
        _serverSections[_sections[idx].stableId] = section;
      } else {
        freshIds.add(cfg.stableId);
        _serverSections[cfg.stableId] = section;
        if (!standsIn) {
          _addSection(cfg);
          changed = true;
        }
      }
    }

    final before = _sections.length;
    _sections.removeWhere(
      (s) =>
          !freshIds.contains(s.stableId) &&
          (folded.contains(s.stableId) || (isOwn(s) && !isType(s))),
    );
    if (_sections.length != before) changed = true;

    return changed;
  }

  /// Every slider on Seerr's discover page. Null when Seerr can't be reached,
  /// so a failed read leaves the rows in place instead of reading as every
  /// slider having been deleted.
  Future<List<SeerrDiscoverSlider>?> _fetchSeerrSlidersForHomeSections() async {
    if (!GetIt.instance<PluginSyncService>().seerrAvailable) return null;
    try {
      final repo = await GetIt.instance.getAsync<SeerrRepository>();
      await repo.ensureInitialized();
      if (!repo.isAvailable) return null;
      return await repo.getDiscoverSliders();
    } catch (_) {
      return null;
    }
  }

  /// Keep the slider's slot even when temporarily absent or disabled.
  bool _mergeSeerrSliderSections(List<SeerrDiscoverSlider> sliders) {
    final serverId = GetIt.instance<MediaServerClient>().baseUrl;
    var changed = false;

    // Another server's Seerr may number its sliders the same way, so only
    // this server's rows are matched against the list.
    bool isOwnSlider(HomeSectionConfig s) =>
        isSeerrSliderSection(s) && _isRowOnServer(s.serverId, serverId);

    for (var i = 0; i < _sections.length; i++) {
      if (!isOwnSlider(_sections[i])) continue;
      final slider = findSeerrSliderFor(_sections[i], sliders);
      if (slider == null) continue;
      if (_sections[i].pluginDisplayText != slider.title) {
        _sections[i] = _sections[i].copyWith(pluginDisplayText: slider.title);
        changed = true;
      }
    }

    for (final slider in sliders.where((s) => s.isSupported)) {
      if (_sections.any(
        (s) => isOwnSlider(s) && findSeerrSliderFor(s, [slider]) != null,
      )) {
        continue;
      }
      _addSection(
        seerrSliderSection(
          slider,
          serverId: serverId,
        ).copyWith(order: _sections.length),
      );
      changed = true;
    }
    _unshownSeerrSliderIds = {
      for (final s in _sections.where(isOwnSlider))
        if (findSeerrSliderFor(s, sliders)?.isSupported != true) s.stableId,
    };

    return changed;
  }

  void _rebuildFocusNodes() {
    final activeIds = _sections.map((s) => s.stableId).toSet();

    final inactiveIds = _focusNodesByStableId.keys
        .where((id) => !activeIds.contains(id))
        .toList();
    for (final id in inactiveIds) {
      _focusNodesByStableId[id]?.dispose();
      _focusNodesByStableId.remove(id);
    }

    for (final section in _sections) {
      if (!_focusNodesByStableId.containsKey(section.stableId)) {
        _focusNodesByStableId[section.stableId] = FocusNode(
          debugLabel: 'section_${section.stableId}',
        );
      }
    }

    _focusNodes.clear();
    for (final section in _sections) {
      _focusNodes.add(_focusNodesByStableId[section.stableId]!);
    }
  }

  /// The rows' type lines read All rows, so they follow its changes.
  late HomeRowsSettings _homeRowsShown;

  void _homeRowsChanged() {
    final rows = _prefs.homeRowsSettings;
    if (rows == _homeRowsShown || !mounted) return;
    setState(() => _homeRowsShown = rows);
  }

  @override
  void dispose() {
    _prefs.removeListener(_homeRowsChanged);
    for (final n in _focusNodesByStableId.values) {
      n.dispose();
    }
    _focusNodesByStableId.clear();
    _focusNodes.clear();
    super.dispose();
  }

  void _pushSyncSettings() {
    final syncService = GetIt.instance<PluginSyncService>();
    if (syncService.pluginAvailable) {
      final client = GetIt.instance<MediaServerClient>();
      syncService.pushSettings(client);
    }
  }

  void _persistSections({required bool pushSync}) {
    for (var i = 0; i < _sections.length; i++) {
      _sections[i] = _sections[i].copyWith(order: i);
    }
    final toSave = [..._sections];
    if (_mediaBarConfig != null) toSave.add(_mediaBarConfig!);
    _prefs.setHomeSectionsConfig(toSave);
    if (pushSync) {
      _pushSyncSettings();
    }
  }

  // Older app versions still show or hide these rows by their own switches,
  // so each switch keeps following its row.
  void _syncIndividualPreferences() {
    Preference<bool>? mapToPref(HomeSectionType type) {
      final tmdb = UserPreferences.tmdbSectionEnabled[type];
      if (tmdb != null) return tmdb;
      return switch (type) {
        HomeSectionType.imdbTop250Movies =>
          UserPreferences.imdbTop250MoviesEnabled,
        HomeSectionType.imdbTop250TvShows =>
          UserPreferences.imdbTop250TvShowsEnabled,
        HomeSectionType.imdbMostPopularMovies =>
          UserPreferences.imdbMostPopularMoviesEnabled,
        HomeSectionType.imdbMostPopularTvShows =>
          UserPreferences.imdbMostPopularTvShowsEnabled,
        HomeSectionType.imdbLowestRatedMovies =>
          UserPreferences.imdbLowestRatedMoviesEnabled,
        HomeSectionType.rewatch => UserPreferences.displayRewatchRow,
        HomeSectionType.seasonal => UserPreferences.seasonalRowEnabled,
        HomeSectionType.sinceYouWatched1 =>
          UserPreferences.sinceYouWatched1Enabled,
        HomeSectionType.sinceYouWatched2 =>
          UserPreferences.sinceYouWatched2Enabled,
        HomeSectionType.sinceYouWatched3 =>
          UserPreferences.sinceYouWatched3Enabled,
        HomeSectionType.sinceYouWatched4 =>
          UserPreferences.sinceYouWatched4Enabled,
        HomeSectionType.sinceYouWatched5 =>
          UserPreferences.sinceYouWatched5Enabled,
        HomeSectionType.mdblistWatchingNow =>
          UserPreferences.mdblistWatchingNowEnabled,
        HomeSectionType.radarrCalendar => UserPreferences.enableRadarrCalendar,
        HomeSectionType.sonarrCalendar => UserPreferences.enableSonarrCalendar,
        _ => null,
      };
    }

    for (final section in _sections) {
      final prefKey = mapToPref(section.type);
      if (prefKey != null && _prefs.get(prefKey) != section.enabled) {
        _prefs.set(prefKey, section.enabled);
      }
    }
  }

  void _save() {
    _syncIndividualPreferences();
    _persistSections(pushSync: true);
  }

  void _focusSectionAndEnsureVisible(int index) {
    focusItemAndEnsureVisible(
      isMounted: () => mounted,
      focusNodes: _focusNodes,
      index: index,
    );
  }

  void _toggleSection(int index, bool enabled) {
    setState(() {
      _sections[index] = _sections[index].copyWith(enabled: enabled);
    });
    _save();
  }

  void _moveSection(int fromIndex, int toIndex) {
    if (fromIndex == toIndex || toIndex < 0 || toIndex >= _sections.length) {
      return;
    }
    final id = _sections[fromIndex].stableId;
    setState(() {
      final moved = _sections.removeAt(fromIndex);
      _sections.insert(toIndex, moved);
      _rebuildFocusNodes();
    });
    _save();
    if (PlatformDetection.isTV) {
      final target = _sections.indexWhere((s) => s.stableId == id);
      if (target >= 0) _focusSectionAndEnsureVisible(target);
    }
  }

  void _resetOrder() {
    final current = {for (final row in _sections) row.stableId: row};
    setState(() {
      _sections = [
        for (final row in HomeSectionConfig.defaults())
          current.remove(row.stableId) ?? row,
        ...current.values,
      ];
      _rebuildFocusNodes();
    });
    _save();
  }

  Future<void> _restorePrevious() async {
    final scope = _prefs.activeProfileScopeSuffix();
    await _prefs.restoreHome();
    if (!mounted || scope != _prefs.activeProfileScopeSuffix()) return;
    setState(() {
      final restored = _prefs.homeSectionsConfig;
      _mediaBarConfig = restored
          .where((r) => r.type == HomeSectionType.mediaBar)
          .firstOrNull;
      _sections = restored
          .where((r) => r.type != HomeSectionType.mediaBar)
          .toList();
      _ensureBuiltinSectionsPresent();
      _rebuildFocusNodes();
    });
    _save();
    await _refreshPluginSections();
  }

  /// The server's own rows as last read, by their entry's stable id, so their
  /// labels show in the app's language while the entry keeps the server's
  /// English title.
  final Map<String, ServerHomeSection> _serverSections = {};

  String _labelFor(HomeSectionConfig cfg, AppLocalizations l10n) {
    if (_serverSections[cfg.stableId] case final section?) {
      return localizeServerSectionTitle(section, l10n);
    }
    if (cfg.isPluginDynamic) {
      return cfg.pluginDisplayText?.isNotEmpty == true
          ? cfg.pluginDisplayText!
          : (cfg.pluginSection ?? l10n.none);
    }
    final label = homeSectionTypeLabel(cfg.type, l10n);
    // The subtitle names the source, so IMDb rows drop a leading
    // "IMDb ". A translation that puts the name elsewhere keeps it.
    return _isImdbSectionType(cfg.type) && label.startsWith('IMDb ')
        ? label.substring(5)
        : label;
  }

  Widget _buildLoadingOverlay(BuildContext context) {
    final theme = Theme.of(context);
    return Positioned.fill(
      child: AnimatedOpacity(
        opacity: _isLoading ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        onEnd: () {
          if (!_isLoading && mounted) {
            setState(() {
              _showOverlay = false;
            });
          }
        },
        child: Container(
          color: theme.scaffoldBackgroundColor,
          child: SkeletonShimmer(
            child: ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.only(top: 8, bottom: 32),
              children: [
                for (int i = 0; i < 9; i++)
                  Padding(
                    padding: _kHomeSectionTileOuterPadding,
                    child: Container(
                      height: 64,
                      padding: _kHomeSectionTileContentPadding,
                      decoration: _homeSectionTileDecoration(
                        context,
                        focused: false,
                      ),
                      child: Row(
                        children: [
                          const SkeletonBox(
                            width: 32,
                            height: 32,
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SkeletonBox(
                                  width: 120.0 + ((i * 17) % 80),
                                  height: 15,
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(4),
                                  ),
                                ),
                                if (i % 3 != 0) ...[
                                  const SizedBox(height: 6),
                                  SkeletonBox(
                                    width: 80.0 + ((i * 13) % 50),
                                    height: 11,
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(4),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SkeletonBox(
                            width: 28,
                            height: 28,
                            borderRadius: BorderRadius.all(Radius.circular(14)),
                          ),
                          const SizedBox(width: 8),
                          const SkeletonBox(
                            width: 28,
                            height: 28,
                            borderRadius: BorderRadius.all(Radius.circular(14)),
                          ),
                          const SizedBox(width: 12),
                          const SkeletonBox(
                            width: 44,
                            height: 24,
                            borderRadius: BorderRadius.all(Radius.circular(12)),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return withCleanSettingsTypography(
      context,
      Scaffold(
        appBar: buildSettingsAppBar(
          context,
          Text(
            _arranging ? l10n.settingsArrangeActive : manageHomeRowsLabel(l10n),
          ),
          actions: [
            if (_prefs.canRestoreHome)
              IconButton(
                icon: const Icon(Icons.history),
                tooltip: l10n.settingsRowsRestore,
                onPressed: _restorePrevious,
              ),
            IconButton(
              icon: const Icon(Icons.restore),
              tooltip: l10n.resetToDefaults,
              onPressed: _resetOrder,
            ),
          ],
        ),
        body: SettingsPreviewReporter(
          // Reports after a row's own reporter, so it names that row too.
          describe: () =>
              _focusedRowEntry(l10n) ??
              SettingsPreviewEntry(
                title: l10n.homeRows,
                prefKey: UserPreferences.homeSectionsJson.key,
              ),
          child: ExcludeFocus(
            excluding: _isLoading,
            child: IgnorePointer(
              ignoring: _isLoading,
              child: Stack(
                children: [
                  PlatformDetection.isTV
                      ? _buildTvList(l10n)
                      : _buildReorderableList(l10n),
                  if (_showOverlay) _buildLoadingOverlay(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReorderableList(AppLocalizations l10n) {
    final indices = _visibleSectionIndices();
    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(child: HomeRowsAllTiles()),
        SliverReorderableList(
          itemCount: indices.length,
          onReorderItem: (oldIndex, newIndex) =>
              _moveSection(indices[oldIndex], indices[newIndex]),
          itemBuilder: (context, index) {
            final row = _reportRow(
              _sections[indices[index]],
              _buildTouchRow(context, l10n, indices[index], dragIndex: index),
              l10n,
            );
            return PlatformDetection.useMobileUi
                ? ReorderableDelayedDragStartListener(
                    key: row.key,
                    index: index,
                    child: row,
                  )
                : row;
          },
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: 16 + MediaQuery.paddingOf(context).bottom),
        ),
      ],
    );
  }

  /// A mouse drags a row by its handle straight away. On a phone the whole row
  /// takes a long press instead, so a swipe over the handle still scrolls.
  Widget _dragHandle(int index, Widget icon) => PlatformDetection.useMobileUi
      ? icon
      : ReorderableDragStartListener(index: index, child: icon);

  Widget _buildTouchRow(
    BuildContext context,
    AppLocalizations l10n,
    int sectionIndex, {
    int? dragIndex,
  }) {
    final section = _sections[sectionIndex];
    final isEmpty = _emptySectionIds.contains(section.stableId);

    final mergeEnabled = _prefs.get(
      UserPreferences.mergeContinueWatchingNextUp,
    );
    final isMergedResume =
        mergeEnabled && section.type == HomeSectionType.resume;

    if (isMergedResume) {
      final nextUpIndex = _sections.indexWhere(
        (s) => s.type == HomeSectionType.nextUp,
      );
      if (nextUpIndex >= 0) {
        final nextUpSection = _sections[nextUpIndex];
        final isNextUpEmpty = _emptySectionIds.contains(nextUpSection.stableId);

        return Padding(
          key: const ValueKey('merged_resume_nextup'),
          padding: _kHomeSectionTileOuterPadding,
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow
                  .withValues(alpha: 0.82),
              borderRadius: AppRadius.circular(_kHomeSectionTileRadius),
              border: Border.all(
                color: AppColorScheme.accentSecondary,
                width: 1.5,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // 1. Continue Watching Tile
                        Opacity(
                          opacity: isEmpty ? 0.45 : 1.0,
                          child: ListTile(
                            focusColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            contentPadding: const EdgeInsets.only(
                              left: 16,
                              right: 8,
                              top: 4,
                              bottom: 4,
                            ),
                            minLeadingWidth: 44,
                            horizontalTitleGap: 14,
                            title: Text(
                              _labelFor(section, l10n),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                fontFamily: kCleanSettingsFontFamily,
                              ),
                            ),
                            subtitle: Text(
                              _subtitleFor(section, l10n) ?? '',
                              style: TextStyle(
                                fontSize: 14,
                                fontFamily: kCleanSettingsFontFamily,
                                color: AppColorScheme.onSurface.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                            ),
                            onTap: _touchTap(section, sectionIndex, isEmpty),
                            trailing: _touchTrailing(
                              section,
                              sectionIndex,
                              isEmpty,
                            ),
                          ),
                        ),
                        Divider(
                          height: 1,
                          color: AppColorScheme.accentSecondary,
                          indent: 16,
                          endIndent: 16,
                        ),
                        // 2. Next Up Tile
                        Opacity(
                          opacity: isNextUpEmpty ? 0.45 : 1.0,
                          child: ListTile(
                            focusColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            contentPadding: const EdgeInsets.only(
                              left: 16,
                              right: 8,
                              top: 4,
                              bottom: 4,
                            ),
                            minLeadingWidth: 44,
                            horizontalTitleGap: 14,
                            title: Text(
                              _labelFor(nextUpSection, l10n),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                fontFamily: kCleanSettingsFontFamily,
                              ),
                            ),
                            subtitle: Text(
                              _subtitleFor(nextUpSection, l10n) ?? '',
                              style: TextStyle(
                                fontSize: 14,
                                fontFamily: kCleanSettingsFontFamily,
                                color: AppColorScheme.onSurface.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                            ),
                            onTap: _touchTap(
                              nextUpSection,
                              nextUpIndex,
                              isNextUpEmpty,
                            ),
                            trailing: _touchTrailing(
                              nextUpSection,
                              nextUpIndex,
                              isNextUpEmpty,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Centered unified drag handle
                  if (dragIndex != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: _dragHandle(
                        dragIndex,
                        Icon(
                          Icons.drag_handle,
                          color: AppColorScheme.accentSecondary,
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

    final mergeCalendarsEnabled = _prefs.get(
      UserPreferences.mergeRadarrSonarrCalendars,
    );
    final isMergedCalendars =
        mergeCalendarsEnabled && section.type == HomeSectionType.radarrCalendar;

    if (isMergedCalendars) {
      final sonarrIndex = _sections.indexWhere(
        (s) => s.type == HomeSectionType.sonarrCalendar,
      );
      if (sonarrIndex >= 0) {
        final sonarrSection = _sections[sonarrIndex];
        final isSonarrEmpty = _emptySectionIds.contains(sonarrSection.stableId);

        return Padding(
          key: const ValueKey('merged_radarr_sonarr_calendars'),
          padding: _kHomeSectionTileOuterPadding,
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow
                  .withValues(alpha: 0.82),
              borderRadius: AppRadius.circular(_kHomeSectionTileRadius),
              border: Border.all(
                color: AppColorScheme.accentSecondary,
                width: 1.5,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // 1. Radarr Calendar Tile
                        Opacity(
                          opacity: isEmpty ? 0.45 : 1.0,
                          child: ListTile(
                            focusColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            contentPadding: const EdgeInsets.only(
                              left: 16,
                              right: 8,
                              top: 4,
                              bottom: 4,
                            ),
                            minLeadingWidth: 44,
                            horizontalTitleGap: 14,
                            title: Text(
                              _labelFor(section, l10n),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                fontFamily: kCleanSettingsFontFamily,
                              ),
                            ),
                            subtitle: Text(
                              _subtitleFor(section, l10n) ?? '',
                              style: TextStyle(
                                fontSize: 14,
                                fontFamily: kCleanSettingsFontFamily,
                                color: AppColorScheme.onSurface.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                            ),
                            onTap: _touchTap(section, sectionIndex, isEmpty),
                            trailing: _touchTrailing(
                              section,
                              sectionIndex,
                              isEmpty,
                            ),
                          ),
                        ),
                        Divider(
                          height: 1,
                          color: AppColorScheme.accentSecondary,
                          indent: 16,
                          endIndent: 16,
                        ),
                        // 2. Sonarr Calendar Tile
                        Opacity(
                          opacity: isSonarrEmpty ? 0.45 : 1.0,
                          child: ListTile(
                            focusColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            contentPadding: const EdgeInsets.only(
                              left: 16,
                              right: 8,
                              top: 4,
                              bottom: 4,
                            ),
                            minLeadingWidth: 44,
                            horizontalTitleGap: 14,
                            title: Text(
                              _labelFor(sonarrSection, l10n),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                fontFamily: kCleanSettingsFontFamily,
                              ),
                            ),
                            subtitle: Text(
                              _subtitleFor(sonarrSection, l10n) ?? '',
                              style: TextStyle(
                                fontSize: 14,
                                fontFamily: kCleanSettingsFontFamily,
                                color: AppColorScheme.onSurface.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                            ),
                            onTap: _touchTap(
                              sonarrSection,
                              sonarrIndex,
                              isSonarrEmpty,
                            ),
                            trailing: _touchTrailing(
                              sonarrSection,
                              sonarrIndex,
                              isSonarrEmpty,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Centered unified drag handle
                  if (dragIndex != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: _dragHandle(
                        dragIndex,
                        Icon(
                          Icons.drag_handle,
                          color: AppColorScheme.accentSecondary,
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

    return Padding(
      key: ValueKey(section.stableId),
      padding: _kHomeSectionTileOuterPadding,
      child: Opacity(
        opacity: isEmpty ? 0.45 : 1.0,
        child: Container(
          decoration: _homeSectionTileDecoration(context, focused: false),
          child: Material(
            type: MaterialType.transparency,
            child: ListTile(
              focusColor: Colors.transparent,
              hoverColor: Colors.transparent,
              contentPadding: _kHomeSectionTileContentPadding,
              minLeadingWidth: 44,
              horizontalTitleGap: 14,
              title: Row(
                children: [
                  Text(
                    _labelFor(section, l10n),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      fontFamily: kCleanSettingsFontFamily,
                    ),
                  ),
                  if (isEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.15),
                        borderRadius: AppRadius.circular(4),
                        border: Border.all(
                          color: Colors.red.withValues(alpha: 0.5),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        l10n.empty,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                          fontFamily: kCleanSettingsFontFamily,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              subtitle: switch (_subtitleFor(section, l10n)) {
                final subtitle? => Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 14,
                    fontFamily: kCleanSettingsFontFamily,
                    color: AppColorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
                null => null,
              },
              onTap: _touchTap(section, sectionIndex, isEmpty),
              trailing: _touchTrailing(
                section,
                sectionIndex,
                isEmpty,
                dragHandle: dragIndex == null
                    ? null
                    : _dragHandle(
                        dragIndex,
                        Icon(
                          Icons.drag_handle,
                          color: AppColorScheme.onSurface.withValues(
                            alpha: 0.7,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTvList(AppLocalizations l10n) {
    final indices = _visibleSectionIndices();
    final positions = <Key, int>{
      for (final (position, i) in indices.indexed)
        ValueKey(_sections[i].stableId): position,
    };

    Widget buildTile(BuildContext context, int sectionIndex, {int? position}) {
      final section = _sections[sectionIndex];
      final isEmpty = _emptySectionIds.contains(section.stableId);
      // Rows only move while Arrange Rows is on.
      final isFirst = !_arranging || position == null || position == 0;
      final isLast =
          !_arranging || position == null || position == indices.length - 1;
      final autofocus = position == 0;
      final mergeEnabled = _prefs.get(
        UserPreferences.mergeContinueWatchingNextUp,
      );
      final mergeCalendarsEnabled = _prefs.get(
        UserPreferences.mergeRadarrSonarrCalendars,
      );

      if (mergeEnabled && section.type == HomeSectionType.resume) {
        final nextUpIndex = _sections.indexWhere(
          (s) => s.type == HomeSectionType.nextUp,
        );
        if (nextUpIndex >= 0) {
          return _buildMergedTvTile(
            context,
            sectionIndex,
            nextUpIndex,
            l10n,
            isFirst,
            isLast,
            autofocus: autofocus,
          );
        }
      }

      if (mergeCalendarsEnabled &&
          section.type == HomeSectionType.radarrCalendar) {
        final sonarrIndex = _sections.indexWhere(
          (s) => s.type == HomeSectionType.sonarrCalendar,
        );
        if (sonarrIndex >= 0) {
          return _buildMergedTvTile(
            context,
            sectionIndex,
            sonarrIndex,
            l10n,
            isFirst,
            isLast,
            autofocus: autofocus,
          );
        }
      }

      return _HomeSectionTile(
        key: ValueKey(section.stableId),
        focusNode: _focusNodes[sectionIndex],
        type: section.type,
        autofocus: autofocus,
        label: _labelFor(section, l10n),
        subtitle: _subtitleFor(section, l10n),
        onOpen: _opensPage(section)
            ? () => _openRowPage(section, isEmpty: isEmpty)
            : null,
        enabled: section.enabled,
        isFirst: isFirst,
        isLast: isLast,
        isEmpty: isEmpty,
        onToggle: (enabled) => _toggleSection(sectionIndex, enabled),
        onMoveUp: () {
          if (isFirst) return;
          _moveSection(sectionIndex, indices[position - 1]);
        },
        onMoveDown: () {
          if (isLast) return;
          _moveSection(sectionIndex, indices[position + 1]);
        },
      );
    }

    Widget buildRow(BuildContext context, int sectionIndex, {int? position}) =>
        _reportRow(
          _sections[sectionIndex],
          buildTile(context, sectionIndex, position: position),
          l10n,
        );

    return CustomScrollView(
      cacheExtent: 3000.0,
      slivers: [
        const SliverToBoxAdapter(child: HomeRowsAllTiles()),
        SliverToBoxAdapter(child: _buildArrangeToggle(l10n)),
        // Keep the live element and focus node attached during a move.
        SliverList.builder(
          itemCount: indices.length,
          findChildIndexCallback: (key) => positions[key],
          itemBuilder: (context, index) =>
              buildRow(context, indices[index], position: index),
        ),
      ],
    );
  }

  Widget _buildMergedTvTile(
    BuildContext context,
    int resumeSectionIndex,
    int nextUpSectionIndex,
    AppLocalizations l10n,
    bool isFirst,
    bool isLast, {
    required bool autofocus,
  }) {
    final resumeSection = _sections[resumeSectionIndex];
    final nextUpSection = _sections[nextUpSectionIndex];
    final isResumeEmpty = _emptySectionIds.contains(resumeSection.stableId);
    final isNextUpEmpty = _emptySectionIds.contains(nextUpSection.stableId);

    final resumeNode = _focusNodes[resumeSectionIndex];
    final nextUpNode = _focusNodes[nextUpSectionIndex];

    return AnimatedBuilder(
      key: ValueKey(resumeSection.stableId),
      animation: Listenable.merge([resumeNode, nextUpNode]),
      builder: (context, _) {
        final resumeFocused = resumeNode.hasFocus;
        final nextUpFocused = nextUpNode.hasFocus;
        final anyFocused = resumeFocused || nextUpFocused;

        final colorScheme = Theme.of(context).colorScheme;
        final borderTokens = ThemeRegistry.active.borders;
        final baseBorder = borderTokens.cardBorder.color;
        final unfocusedBorderColor = baseBorder.a == 0
            ? AppColorScheme.onSurface.withValues(alpha: 0.16)
            : baseBorder.withValues(alpha: 0.55);

        final borderColor = anyFocused
            ? AppColorScheme.accent.withValues(alpha: 0.72)
            : unfocusedBorderColor;
        final borderWidth = 1.0;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Container(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow.withValues(alpha: 0.82),
              borderRadius: AppRadius.circular(_kHomeSectionTileRadius),
              border: Border.all(color: borderColor, width: borderWidth),
              boxShadow: anyFocused
                  ? [
                      BoxShadow(
                        color: AppColorScheme.accent.withValues(alpha: 0.22),
                        blurRadius: 14,
                        spreadRadius: 0.5,
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTvTileInner(
                  context,
                  focusNode: resumeNode,
                  section: resumeSection,
                  label: _labelFor(resumeSection, l10n),
                  focused: resumeFocused,
                  isEmpty: isResumeEmpty,
                  isFirst: isFirst,
                  isLast: isLast,
                  autofocus: autofocus,
                  showArrows:
                      resumeFocused || (!resumeFocused && !nextUpFocused),
                  onToggle: (enabled) =>
                      _toggleSection(resumeSectionIndex, enabled),
                  onMoveUp: () {
                    if (isFirst) return;
                    final visibleIndices = _visibleSectionIndices();
                    final currentIdx = visibleIndices.indexOf(
                      resumeSectionIndex,
                    );
                    _moveSection(
                      resumeSectionIndex,
                      visibleIndices[currentIdx - 1],
                    );
                  },
                  onMoveDown: () {
                    if (isLast) return;
                    final visibleIndices = _visibleSectionIndices();
                    final currentIdx = visibleIndices.indexOf(
                      resumeSectionIndex,
                    );
                    if (currentIdx >= visibleIndices.length - 1) return;
                    _moveSection(
                      resumeSectionIndex,
                      visibleIndices[currentIdx + 1],
                    );
                  },
                ),
                Divider(
                  height: 1,
                  color: AppColorScheme.accentSecondary.withValues(alpha: 0.4),
                  indent: 16,
                  endIndent: 16,
                ),
                _buildTvTileInner(
                  context,
                  focusNode: nextUpNode,
                  section: nextUpSection,
                  label: _labelFor(nextUpSection, l10n),
                  focused: nextUpFocused,
                  isEmpty: isNextUpEmpty,
                  isFirst: isFirst,
                  isLast: isLast,
                  showArrows: nextUpFocused,
                  onToggle: (enabled) =>
                      _toggleSection(nextUpSectionIndex, enabled),
                  onMoveUp: () {
                    if (isFirst) return;
                    final visibleIndices = _visibleSectionIndices();
                    final currentIdx = visibleIndices.indexOf(
                      resumeSectionIndex,
                    );
                    _moveSection(
                      resumeSectionIndex,
                      visibleIndices[currentIdx - 1],
                    );
                  },
                  onMoveDown: () {
                    if (isLast) return;
                    final visibleIndices = _visibleSectionIndices();
                    final currentIdx = visibleIndices.indexOf(
                      resumeSectionIndex,
                    );
                    if (currentIdx >= visibleIndices.length - 1) return;
                    _moveSection(
                      resumeSectionIndex,
                      visibleIndices[currentIdx + 1],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTvTileInner(
    BuildContext context, {
    required FocusNode focusNode,
    required HomeSectionConfig section,
    required String label,
    required bool focused,
    required bool isEmpty,
    required bool isFirst,
    required bool isLast,
    required VoidCallback onMoveUp,
    required VoidCallback onMoveDown,
    required ValueChanged<bool> onToggle,
    bool autofocus = false,
    bool showArrows = true,
  }) {
    final l10n = AppLocalizations.of(context);
    return Focus(
      focusNode: focusNode,
      autofocus: autofocus,
      canRequestFocus: true,
      onFocusChange: (f) {
        if (f) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!focusNode.hasFocus) return;
            Scrollable.ensureVisible(
              context,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              alignment: 0.2,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
          });
        }
      },
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          onMoveUp();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          onMoveDown();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter) {
          if (_opensPage(section)) {
            _openRowPage(section, isEmpty: isEmpty);
          } else {
            onToggle(!section.enabled);
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Opacity(
        opacity: isEmpty ? 0.45 : 1.0,
        child: Container(
          decoration: BoxDecoration(
            color: focused ? AppColorScheme.onSurface : Colors.transparent,
            borderRadius: AppRadius.circular(12),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: ListTile(
              focusColor: Colors.transparent,
              hoverColor: Colors.transparent,
              contentPadding: _kHomeSectionTileContentPadding,
              minLeadingWidth: 44,
              horizontalTitleGap: 14,
              leading: buildSettingsLeadingIconShell(
                context,
                icon: Icon(
                  (section.enabled)
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                ),
                focused: focused,
                iconColor: focused
                    ? settingsFocusInk.withValues(alpha: .78)
                    : AppColorScheme.onSurface.withValues(alpha: 0.78),
              ),
              title: Row(
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      fontFamily: kCleanSettingsFontFamily,
                      color: focused
                          ? settingsFocusInk
                          : AppColorScheme.onSurface,
                    ),
                  ),
                  if (isEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.15),
                        borderRadius: AppRadius.circular(4),
                        border: Border.all(
                          color: Colors.red.withValues(alpha: 0.5),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        l10n.empty,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                          fontFamily: kCleanSettingsFontFamily,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              subtitle: switch (_subtitleFor(section, l10n)) {
                final subtitle? => Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 14,
                    fontFamily: kCleanSettingsFontFamily,
                    color: focused
                        ? settingsFocusInk.withValues(alpha: .78)
                        : AppColorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
                null => null,
              },
              onTap: _opensPage(section)
                  ? () => _openRowPage(section, isEmpty: isEmpty)
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showArrows) ...[
                    if (!isFirst)
                      Icon(
                        Icons.arrow_left,
                        size: 18,
                        color: focused
                            ? settingsFocusInk.withValues(alpha: .78)
                            : AppColorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    if (!isLast)
                      Icon(
                        Icons.arrow_right,
                        size: 18,
                        color: focused
                            ? settingsFocusInk.withValues(alpha: .78)
                            : AppColorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                  ],
                  if (_opensPage(section))
                    Icon(
                      Icons.chevron_right,
                      color: focused
                          ? settingsFocusInk.withValues(alpha: .78)
                          : AppColorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The media bar has no page, and neither does Continue Reading, which
  /// never gets a row on Home in this app.
  bool _hasRowPage(HomeSectionConfig section) =>
      section.isPluginDynamic ||
      (section.type != HomeSectionType.mediaBar &&
          section.type != HomeSectionType.resumeBook &&
          section.type != HomeSectionType.none);

  /// Whether selecting [section] opens its page rather than turning it on or
  /// off, which it does while Arrange Rows is on.
  bool _opensPage(HomeSectionConfig section) =>
      !_arranging && _hasRowPage(section);

  SettingsPreviewEntry _arrangeEntry(AppLocalizations l10n) =>
      SettingsPreviewEntry(
        prefKey: UserPreferences.homeSectionsJson.key,
        icon: Icons.swap_vert,
        title: _arranging ? l10n.settingsArrangeActive : l10n.arrangeRows,
        description: _arranging
            ? l10n.settingsArrangeHelp
            : l10n.arrangeRowsSubtitle,
      );

  Widget _buildArrangeToggle(AppLocalizations l10n) => SettingsPreviewReporter(
    describe: () => _arrangeEntry(l10n),
    child: TvFocusHighlight(
      builder: (context, focused) => SwitchListTile.adaptive(
        secondary: buildSettingsLeadingIconShell(
          context,
          icon: const Icon(Icons.swap_vert),
          focused: focused,
          iconColor: focused && settingsTileInvertsOnFocus
              ? settingsFocusInk.withValues(alpha: .78)
              : AppColorScheme.onSurface.withValues(alpha: 0.78),
        ),
        title: Text(_arranging ? l10n.settingsArrangeActive : l10n.arrangeRows),
        subtitle: Text(
          _arranging ? l10n.settingsArrangeHelp : l10n.arrangeRowsSubtitle,
        ),
        value: _arranging,
        onChanged: (value) {
          setState(() => _arranging = value);
          final preview = SettingsPreviewScope.maybeOf(context);
          preview?.focus(
            _focusedRowEntry(l10n) ?? _arrangeEntry(l10n),
            path: preview.focusedPath,
          );
        },
      ),
    ),
  );

  /// Where the row comes from, then its type, such as "IMDb List · Follow
  /// All rows (Carousel)".
  String? _subtitleFor(HomeSectionConfig section, AppLocalizations l10n) {
    final source = section.isPluginDynamic
        ? _pluginSubtitle(section)
        : _isAudioSectionType(section.type)
        ? l10n.homeRowKindAudio
        : section.type.seerrRowType?.isTasterr == true
        ? 'Tasterr'
        : section.type.seerrRowType != null
        ? seerrBrand(l10n.seerr)
        : _isImdbSectionType(section.type)
        ? 'IMDb List'
        : _isTmdbSectionType(section.type) ||
              externalCharts.containsKey(section.type)
        ? externalCharts[section.type]?.label ?? 'TMDB Lists'
        : section.type == HomeSectionType.mdblistWatchingNow
        ? 'MDBList'
        : switch (GetIt.instance<MediaServerClient>().serverType) {
            ServerType.emby => 'Emby',
            ServerType.plex => 'Plex',
            ServerType.silo => 'Silo',
            _ => 'Jellyfin',
          };
    if (!_hasRowPage(section)) return source;
    final line = homeRowTypeLine(section, _prefs.homeRowsSettings, l10n);
    return '$source · $line';
  }

  /// What a row reports, so the live preview focuses that row on Home.
  SettingsPreviewEntry _rowEntry(
    HomeSectionConfig section,
    AppLocalizations l10n,
  ) => SettingsPreviewEntry(
    title: _labelFor(section, l10n),
    prefKey: homeRowsPreviewKey(section),
    description: PlatformDetection.isTV
        ? (_arranging ? l10n.settingsArrangeHelp : l10n.settingsRowHelp)
        : _subtitleFor(section, l10n),
  );

  /// The entry of the row whose tile has focus, if it has a page. A merged
  /// tile reports its first row, which Home takes the look from.
  SettingsPreviewEntry? _focusedRowEntry(AppLocalizations l10n) {
    for (var i = 0; i < _sections.length && i < _focusNodes.length; i++) {
      if (!_focusNodes[i].hasFocus) continue;
      var section = _sections[i];
      final resume = _sections.indexWhere(
        (s) => s.type == HomeSectionType.resume,
      );
      if (section.type == HomeSectionType.nextUp &&
          resume >= 0 &&
          _prefs.get(UserPreferences.mergeContinueWatchingNextUp)) {
        section = _sections[resume];
      }
      return _hasRowPage(section) ? _rowEntry(section, l10n) : null;
    }
    return null;
  }

  /// [tile] reports its row while the pointer is over it or it has focus.
  Widget _reportRow(
    HomeSectionConfig section,
    Widget tile,
    AppLocalizations l10n,
  ) {
    if (!_hasRowPage(section)) return tile;
    return KeyedSubtree(
      key: tile.key,
      child: SettingsPreviewReporter(
        describe: () => _rowEntry(section, l10n),
        child: tile,
      ),
    );
  }

  /// Opens [section]'s page. A TV list opens it on select, so the page has
  /// the switch that turns the row on or off there.
  void _openRowPage(HomeSectionConfig section, {required bool isEmpty}) {
    final l10n = AppLocalizations.of(context);
    final tv = PlatformDetection.isTV;
    final title = _labelFor(section, l10n);
    context.pushSettingsScreen(
      previewPath: [...SettingsPreviewPath.of(context), title],
      HomeRowSettingsScreen(
        section: section,
        title: title,
        shownOnHome: tv ? section.enabled : null,
        onShownOnHomeChanged: tv
            ? (enabled) {
                final index = _sections.indexWhere(
                  (s) => s.stableId == section.stableId,
                );
                if (index >= 0) _toggleSection(index, enabled);
              }
            : null,
      ),
    );
  }

  /// A touch row's switch, and the chevron to its page.
  Widget _touchTrailing(
    HomeSectionConfig section,
    int sectionIndex,
    bool isEmpty, {
    Widget? dragHandle,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The tile opens the page, so the switch names its row itself.
        Semantics(
          label: _labelFor(section, AppLocalizations.of(context)),
          child: Switch.adaptive(
            value: section.enabled,
            onChanged: (enabled) => _toggleSection(sectionIndex, enabled),
          ),
        ),
        if (_hasRowPage(section))
          Icon(
            Icons.chevron_right,
            color: AppColorScheme.onSurface.withValues(alpha: 0.7),
          ),
        ?dragHandle,
      ],
    );
  }

  /// What tapping a touch row does: open its page, or turn a row without
  /// one on or off.
  VoidCallback? _touchTap(
    HomeSectionConfig section,
    int sectionIndex,
    bool isEmpty,
  ) {
    if (_hasRowPage(section)) {
      return () => _openRowPage(section, isEmpty: isEmpty);
    }
    return () => _toggleSection(sectionIndex, !section.enabled);
  }

  String _pluginSubtitle(HomeSectionConfig section) {
    return switch (section.pluginSource) {
      HomeSectionPluginSource.collections => switch (_otherServerName(
        section,
      )) {
        final server? => AppLocalizations.of(
          context,
        ).homeRowKindCollectionsFrom(server),
        null => AppLocalizations.of(context).homeRowKindCollections,
      },
      HomeSectionPluginSource.genres => AppLocalizations.of(
        context,
      ).homeRowKindGenres,
      HomeSectionPluginSource.playlists => AppLocalizations.of(
        context,
      ).homeRowKindPlaylists,
      HomeSectionPluginSource.seerr => AppLocalizations.of(
        context,
      ).seerrDiscoveryRows,
      HomeSectionPluginSource.server => AppLocalizations.of(
        context,
      ).siloServerRowSubtitle,
      HomeSectionPluginSource.custom => (() {
        Map<String, dynamic> rowConfig = {};
        try {
          rowConfig = jsonDecode(
            section.pluginAdditionalData ?? '{}',
          ) as Map<String, dynamic>;
        } catch (_) {}
        final source = rowConfig['source'] as String? ?? 'imdb';
        final type = rowConfig['type'] as String? ?? 'user_list';
        final sourceLabel = switch (source) {
          'imdb' => 'IMDb',
          'tmdb' => 'TMDB',
          'letterboxd' => 'Letterboxd',
          'mdblist' => 'MDBList',
          _ => source.toUpperCase(),
        };
        final typeLabel = switch (type) {
          'user_list' => 'Custom List',
          'watchlist' => 'Watchlist',
          'films' => 'Films',
          'awards_events' => 'Awards/Events',
          'movie_collection' => 'Movie Collection',
          _ => type,
        };
        return '$sourceLabel $typeLabel';
      })(),
    };
  }
}

class _DiscoveredCollectionRow {
  final String id;
  final String name;

  const _DiscoveredCollectionRow({required this.id, required this.name});
}

class _DiscoveredGenreRow {
  final String id;
  final String name;

  const _DiscoveredGenreRow({required this.id, required this.name});
}

class _DiscoveredPlaylistRow {
  final String id;
  final String name;

  const _DiscoveredPlaylistRow({required this.id, required this.name});
}

class _HomeSectionTile extends StatefulWidget {
  final FocusNode focusNode;
  final HomeSectionType type;
  final String label;
  final String? subtitle;
  final bool enabled;
  final bool isFirst;
  final bool isLast;
  final bool autofocus;
  final bool isEmpty;
  final ValueChanged<bool> onToggle;

  /// Opens the row's page. Null for a row without one, which select turns
  /// on or off.
  final VoidCallback? onOpen;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  const _HomeSectionTile({
    super.key,
    required this.focusNode,
    required this.type,
    required this.label,
    this.subtitle,
    required this.enabled,
    required this.isFirst,
    required this.isLast,
    this.autofocus = false,
    this.isEmpty = false,
    required this.onToggle,
    this.onOpen,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  @override
  State<_HomeSectionTile> createState() => _HomeSectionTileState();
}

class _HomeSectionTileState extends State<_HomeSectionTile> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focused = widget.focusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant _HomeSectionTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hasFocus = widget.focusNode.hasFocus;
    if (_focused != hasFocus) {
      _focused = hasFocus;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      canRequestFocus: true,
      onFocusChange: (f) {
        if (_focused != f && mounted) {
          setState(() => _focused = f);
        }
        if (f) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_focused) return;
            Scrollable.ensureVisible(
              context,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              alignment: 0.2,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
          });
        }
      },
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            !widget.isFirst) {
          widget.onMoveUp();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
            !widget.isLast) {
          widget.onMoveDown();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter) {
          if (widget.onOpen case final open?) {
            open();
          } else {
            widget.onToggle(!widget.enabled);
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Padding(
        padding: _kHomeSectionTileOuterPadding,
        child: Opacity(
          opacity: widget.isEmpty ? 0.45 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
            decoration: _homeSectionTileDecoration(
              context,
              focused: _focused,
              type: widget.type,
              mergeEnabled: GetIt.instance<UserPreferences>().get(
                UserPreferences.mergeContinueWatchingNextUp,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: ListTile(
                // The select key handled this alone, so a pointer could reach
                // a row but never turn it on.
                onTap: widget.onOpen ?? () => widget.onToggle(!widget.enabled),
                focusColor: Colors.transparent,
                hoverColor: Colors.transparent,
                contentPadding: _kHomeSectionTileContentPadding,
                minLeadingWidth: 44,
                horizontalTitleGap: 14,
                leading: buildSettingsLeadingIconShell(
                  context,
                  icon: Icon(
                    (widget.enabled)
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                  ),
                  focused: _focused,
                  iconColor: _focused
                      ? settingsFocusInk.withValues(alpha: .78)
                      : AppColorScheme.onSurface.withValues(alpha: 0.78),
                ),
                title: Row(
                  children: [
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontFamily: kCleanSettingsFontFamily,
                        color: _focused
                            ? settingsFocusInk
                            : AppColorScheme.onSurface,
                      ),
                    ),
                    if (widget.isEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.15),
                          borderRadius: AppRadius.circular(4),
                          border: Border.all(
                            color: Colors.red.withValues(alpha: 0.5),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          l10n.empty,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.red,
                            fontWeight: FontWeight.bold,
                            fontFamily: kCleanSettingsFontFamily,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: widget.subtitle != null
                    ? Text(
                        widget.subtitle!,
                        style: TextStyle(
                          fontSize: 14,
                          fontFamily: kCleanSettingsFontFamily,
                          color: _focused
                              ? settingsFocusInk.withValues(alpha: .78)
                              : AppColorScheme.onSurface.withValues(alpha: 0.7),
                        ),
                      )
                    : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!widget.isFirst)
                      Icon(
                        Icons.arrow_left,
                        size: 18,
                        color: _focused
                            ? settingsFocusInk.withValues(alpha: .78)
                            : AppColorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    if (!widget.isLast)
                      Icon(
                        Icons.arrow_right,
                        size: 18,
                        color: _focused
                            ? settingsFocusInk.withValues(alpha: .78)
                            : AppColorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    if (widget.onOpen != null)
                      Icon(
                        Icons.chevron_right,
                        color: _focused
                            ? settingsFocusInk.withValues(alpha: .78)
                            : AppColorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The name a built-in home row goes by in settings.
String homeSectionTypeLabel(HomeSectionType type, AppLocalizations l10n) =>
    switch (type) {
      HomeSectionType.mediaBar => l10n.mediaBar,
      HomeSectionType.latestMedia => l10n.latestMedia,
      HomeSectionType.latestMovies => l10n.latestLibraryName(l10n.movies),
      HomeSectionType.latestSeries => l10n.latestLibraryName(l10n.series),
      HomeSectionType.tasterrRecommended ||
      HomeSectionType.tasterrWatched ||
      HomeSectionType.tasterrSimilar ||
      HomeSectionType.tasterrUnexpected ||
      HomeSectionType.tasterrMovies ||
      HomeSectionType.tasterrTv => localizeSeerrRowTitle(
        type.seerrRowType!,
        l10n,
      ),
      HomeSectionType.recentlyReleased => l10n.recentlyReleased,
      HomeSectionType.libraryTilesSmall => l10n.myMedia,
      HomeSectionType.libraryButtons => l10n.myMediaSmall,
      HomeSectionType.resume => l10n.continueWatching,
      HomeSectionType.resumeAudio => l10n.resumeAudio,
      HomeSectionType.resumeBook => l10n.resumeBooks,
      HomeSectionType.activeRecordings => l10n.activeRecordings,
      HomeSectionType.nextUp => l10n.nextUp,
      HomeSectionType.playlists => l10n.playlists,
      HomeSectionType.audioArtists => l10n.artists,
      HomeSectionType.audioAlbums => l10n.albums,
      HomeSectionType.audioPlaylists => l10n.audioPlaylists,
      HomeSectionType.favoriteMovies => l10n.favoriteMoviesRow,
      HomeSectionType.favoriteSeries => l10n.favoriteSeriesRow,
      HomeSectionType.favoriteEpisodes => l10n.favoriteEpisodesRow,
      HomeSectionType.favoritePeople => l10n.favoritePeopleRow,
      HomeSectionType.favoriteArtists => l10n.favoriteArtistsRow,
      HomeSectionType.favoriteMusicVideos => l10n.favoriteMusicVideosRow,
      HomeSectionType.favoriteAlbums => l10n.favoriteAlbumsRow,
      HomeSectionType.favoriteSongs => l10n.favoriteSongsRow,
      HomeSectionType.collections => l10n.collections,
      HomeSectionType.genres => l10n.genres,
      HomeSectionType.studios => l10n.studios,
      HomeSectionType.liveTv => l10n.liveTV,
      HomeSectionType.onNow => l10n.onNow,
      HomeSectionType.seerrShortcuts => seerrBrand(l10n.seerrShortcutsRow),
      HomeSectionType.seerrRecentRequests => l10n.recentRequests,
      HomeSectionType.seerrWatchlist => l10n.yourWatchlist,
      HomeSectionType.seerrRecentlyAdded => l10n.recentlyAdded,
      HomeSectionType.seerrPopularMovies => l10n.popularMovies,
      HomeSectionType.seerrUpcomingMovies => l10n.upcomingMovies,
      HomeSectionType.seerrPopularSeries => l10n.popularSeries,
      HomeSectionType.seerrUpcomingSeries => l10n.upcomingSeries,
      HomeSectionType.seerrTrending => l10n.trending,
      HomeSectionType.seerrMovieGenres => l10n.movieGenres,
      HomeSectionType.seerrStudios => l10n.studios,
      HomeSectionType.seerrSeriesGenres => l10n.seriesGenres,
      HomeSectionType.seerrNetworks => l10n.networks,
      HomeSectionType.radarrCalendar => 'Upcoming Movies (Radarr)',
      HomeSectionType.sonarrCalendar => 'Upcoming TV Shows (Sonarr)',
      HomeSectionType.imdbTop250Movies => l10n.imdbTop250Movies,
      HomeSectionType.imdbTop250TvShows => l10n.imdbTop250TvShows,
      HomeSectionType.imdbMostPopularMovies => l10n.imdbMostPopularMovies,
      HomeSectionType.imdbMostPopularTvShows => l10n.imdbMostPopularTvShows,
      HomeSectionType.imdbLowestRatedMovies => l10n.imdbLowestRatedMovies,
      HomeSectionType.tmdbPopularMovies => 'Popular Movies',
      HomeSectionType.tmdbTopRatedMovies => 'Top Rated Movies',
      HomeSectionType.tmdbNowPlayingMovies => 'Now Playing Movies',
      HomeSectionType.tmdbUpcomingMovies => 'Upcoming Movies',
      HomeSectionType.tmdbPopularTv => 'Popular TV',
      HomeSectionType.tmdbTopRatedTv => 'Top Rated TV',
      HomeSectionType.tmdbAiringTodayTv => 'Airing Today TV',
      HomeSectionType.tmdbOnTheAirTv => 'On The Air TV',
      HomeSectionType.tmdbTrendingMovieDaily => 'Trending Movies (Daily)',
      HomeSectionType.tmdbTrendingMovieWeekly => 'Trending Movies (Weekly)',
      HomeSectionType.tmdbTrendingTvDaily => 'Trending TV (Daily)',
      HomeSectionType.tmdbTrendingTvWeekly => 'Trending TV (Weekly)',
      HomeSectionType.tmdbTrendingAllWeekly => 'Trending All (Weekly)',
      HomeSectionType.mdblistWatchingNow => l10n.mdblistWatchingNow,
      HomeSectionType.mdblistMostWatchedWeekMovies ||
      HomeSectionType.mdblistMostWatchedWeekShows ||
      HomeSectionType.mdblistMostWatchedYearMovies ||
      HomeSectionType.mdblistMostWatchedYearShows ||
      HomeSectionType.mdblistAnticipatedMovies ||
      HomeSectionType.mdblistAnticipatedShows ||
      HomeSectionType.mdblistStreamingChartsMovies ||
      HomeSectionType.mdblistStreamingChartsShows ||
      HomeSectionType.justwatchTopMovies ||
      HomeSectionType.justwatchTopShows ||
      HomeSectionType.tmdbTrendingAllDaily ||
      HomeSectionType.tmdbKoreanDramas ||
      HomeSectionType.tmdbAnime ||
      HomeSectionType.tmdbNewDigitalMovies ||
      HomeSectionType.tmdbHiddenGems ||
      HomeSectionType.tmdbNetflix ||
      HomeSectionType.tmdbPrimeVideo ||
      HomeSectionType.tmdbDisneyPlus ||
      HomeSectionType.tmdbHboMax ||
      HomeSectionType.tmdbAppleTv ||
      HomeSectionType.tmdbParamountPlus => externalCharts[type]!.title,
      HomeSectionType.sinceYouWatched1 => l10n.sinceYouWatchedRowNumber(1),
      HomeSectionType.sinceYouWatched2 => l10n.sinceYouWatchedRowNumber(2),
      HomeSectionType.sinceYouWatched3 => l10n.sinceYouWatchedRowNumber(3),
      HomeSectionType.sinceYouWatched4 => l10n.sinceYouWatchedRowNumber(4),
      HomeSectionType.sinceYouWatched5 => l10n.sinceYouWatchedRowNumber(5),
      HomeSectionType.rewatch => l10n.rewatchRowTitle,
      HomeSectionType.seasonal => l10n.seasonalRow,
      HomeSectionType.none => l10n.none,
    };
