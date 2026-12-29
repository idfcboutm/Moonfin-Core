import 'package:server_core/server_core.dart';

import '../../preference/home_rows.dart';
import 'aggregated_item.dart';
import 'media_category.dart';

enum HomeRowType {
  resume,
  resumeAudio,
  nextUp,
  latestMedia,
  recentlyReleased,
  favorites,
  collections,
  genres,
  studios,
  libraryTiles,
  libraryTilesSmall,
  playlists,
  audioArtists,
  audioAlbums,
  audioPlaylists,
  liveTv,
  liveTvOnNow,
  activeRecordings,
  mediaBar,
  pluginDynamic,
  liveTvFavorites,

  /// Watch Parties, shown first while rooms exist. Not a layout section.
  watchParties,
}

class HomeRow {
  static const brandBarId = 'category_brands';
  bool get isBrandBar => categoryLayout != null && id == brandBarId;

  final String id;
  final String title;
  final String? subtitle;
  final List<AggregatedItem> items;
  final HomeRowType rowType;
  final bool isLoading;
  final int totalCount;
  final bool isAudio;

  /// The server's own row (Silo's home section) this row shows, kept so its
  /// title follows the app's language when that changes after the row loaded.
  final ServerHomeSection? serverSection;

  /// Takes All rows' look whatever its own row settings say, as Seerr
  /// Discover's rows do.
  final bool followsAllRows;
  final CategoryLayout? categoryLayout;
  final MediaCategory? categoryTarget;

  const HomeRow({
    required this.id,
    required this.title,
    this.subtitle,
    this.items = const [],
    required this.rowType,
    this.isLoading = false,
    this.totalCount = 0,
    this.isAudio = false,
    this.serverSection,
    this.followsAllRows = false,
    this.categoryLayout,
    this.categoryTarget,
  });

  HomeRow copyWith({
    String? id,
    String? title,
    String? subtitle,
    List<AggregatedItem>? items,
    HomeRowType? rowType,
    bool? isLoading,
    int? totalCount,
    bool? isAudio,
    ServerHomeSection? serverSection,
    bool? followsAllRows,
    CategoryLayout? categoryLayout,
    MediaCategory? categoryTarget,
  }) =>
      HomeRow(
        id: id ?? this.id,
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        items: items ?? this.items,
        rowType: rowType ?? this.rowType,
        isLoading: isLoading ?? this.isLoading,
        totalCount: totalCount ?? this.totalCount,
        isAudio: isAudio ?? this.isAudio,
        serverSection: serverSection ?? this.serverSection,
        followsAllRows: followsAllRows ?? this.followsAllRows,
        categoryLayout: categoryLayout ?? this.categoryLayout,
        categoryTarget: categoryTarget ?? this.categoryTarget,
      );

  bool get isEmpty => items.isEmpty && !isLoading;
  bool get hasMore => items.length < totalCount;
}
