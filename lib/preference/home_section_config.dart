import 'dart:convert';
import 'preference_constants.dart';

/// Categorizes a [HomeSectionConfig].
///
/// `builtin` entries map to a [HomeSectionType] handled natively by the app.
/// `pluginDynamic` entries are dynamic rows discovered from a third-party
/// Jellyfin plugin and are scoped to a specific server. The originating
/// plugin is identified by [HomeSectionPluginSource].
enum HomeSectionKind {
  builtin('builtin'),
  pluginDynamic('pluginDynamic');

  const HomeSectionKind(this.serializedName);
  final String serializedName;

  static HomeSectionKind fromSerialized(String? value) {
    for (final v in HomeSectionKind.values) {
      if (v.serializedName == value) return v;
    }
    return HomeSectionKind.builtin;
  }
}

/// Identifies which third-party plugin produced a `pluginDynamic` entry so
/// row loading can dispatch to the correct backend.
enum HomeSectionPluginSource {
  collections('collections'),

  genres('genres'),

  playlists('playlists'),

  custom('custom'),

  /// A slider an admin set up on Seerr's discover page.
  seerr('seerr'),

  /// A row the media server curates itself (Silo's home sections), through
  /// `ServerHomeSectionsApi`. The row's id on the server goes in
  /// `pluginSection`.
  server('server');

  const HomeSectionPluginSource(this.serializedName);
  final String serializedName;

  static HomeSectionPluginSource fromSerialized(String? value) {
    for (final v in HomeSectionPluginSource.values) {
      if (v.serializedName == value) return v;
    }
    return HomeSectionPluginSource.collections;
  }
}

class HomeSectionConfig {
  final HomeSectionKind kind;
  final HomeSectionType type;
  final bool enabled;
  final int order;

  // pluginDynamic-only fields. Always null for builtin entries.
  final String? serverId;
  final String? pluginSection;
  final String? pluginAdditionalData;
  final String? pluginDisplayText;
  final HomeSectionPluginSource pluginSource;

  const HomeSectionConfig({
    this.kind = HomeSectionKind.builtin,
    this.type = HomeSectionType.none,
    this.enabled = true,
    this.order = 0,
    this.serverId,
    this.pluginSection,
    this.pluginAdditionalData,
    this.pluginDisplayText,
    this.pluginSource = HomeSectionPluginSource.collections,
  });

  factory HomeSectionConfig.pluginDynamic({
    required String serverId,
    required String pluginSection,
    String? pluginAdditionalData,
    String? pluginDisplayText,
    bool enabled = true,
    int order = 0,
    HomeSectionPluginSource pluginSource = HomeSectionPluginSource.collections,
  }) => HomeSectionConfig(
    kind: HomeSectionKind.pluginDynamic,
    type: HomeSectionType.none,
    enabled: enabled,
    order: order,
    serverId: serverId,
    pluginSection: pluginSection,
    pluginAdditionalData: pluginAdditionalData,
    pluginDisplayText: pluginDisplayText,
    pluginSource: pluginSource,
  );

  factory HomeSectionConfig.fromJson(Map<String, dynamic> json) {
    final kindRaw = json['kind'] as String?;
    final kind = kindRaw == null
        ? HomeSectionKind.builtin
        : HomeSectionKind.fromSerialized(kindRaw);
    final typeName = json['type'] as String? ?? 'none';
    final pluginSource = HomeSectionPluginSource.fromSerialized(
      json['pluginSource'] as String?,
    );
    return HomeSectionConfig(
      kind: kind,
      type: HomeSectionType.fromSerialized(typeName),
      enabled: json['enabled'] as bool? ?? true,
      order: json['order'] as int? ?? 0,
      serverId: _normalizedServerId(json['serverId']?.toString(), pluginSource),
      pluginSection: json['pluginSection'] as String?,
      pluginAdditionalData: json['pluginAdditionalData'] as String?,
      pluginDisplayText: json['pluginDisplayText'] as String?,
      pluginSource: pluginSource,
    );
  }

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'type': type.serializedName,
      'enabled': enabled,
      'order': order,
    };
    if (kind != HomeSectionKind.builtin) {
      json['kind'] = kind.serializedName;
      json['pluginSource'] = pluginSource.serializedName;
      if (serverId != null) json['serverId'] = serverId;
      if (pluginSection != null) json['pluginSection'] = pluginSection;
      if (pluginAdditionalData != null) {
        json['pluginAdditionalData'] = pluginAdditionalData;
      }
      if (pluginDisplayText != null) {
        json['pluginDisplayText'] = pluginDisplayText;
      }
    }
    return json;
  }

  HomeSectionConfig copyWith({
    HomeSectionKind? kind,
    HomeSectionType? type,
    bool? enabled,
    int? order,
    String? serverId,
    String? pluginSection,
    String? pluginAdditionalData,
    String? pluginDisplayText,
    HomeSectionPluginSource? pluginSource,
  }) => HomeSectionConfig(
    kind: kind ?? this.kind,
    type: type ?? this.type,
    enabled: enabled ?? this.enabled,
    order: order ?? this.order,
    serverId: serverId ?? this.serverId,
    pluginSection: pluginSection ?? this.pluginSection,
    pluginAdditionalData: pluginAdditionalData ?? this.pluginAdditionalData,
    pluginDisplayText: pluginDisplayText ?? this.pluginDisplayText,
    pluginSource: pluginSource ?? this.pluginSource,
  );

  /// Custom rows belong to no server, and an empty serverId coming back from a saved
  /// layout would give the same row a second identity, so both ends use this placeholder.
  static String? _normalizedServerId(
    String? serverId,
    HomeSectionPluginSource source,
  ) =>
      (serverId == null || serverId.isEmpty) &&
              source == HomeSectionPluginSource.custom
          ? 'custom'
          : serverId;

  /// Stable identifier suitable for use as a row id / list key. Plugin
  /// entries combine the originating plugin, server, section and additional
  /// data so multiple instances of the same section can coexist.
  String get stableId {
    if (kind == HomeSectionKind.pluginDynamic) {
      final effectiveServerId =
          _normalizedServerId(serverId, pluginSource) ?? '';
      return 'pluginDynamic:${pluginSource.serializedName}:$effectiveServerId:${pluginSection ?? ''}:${pluginAdditionalData ?? ''}';
    }
    return 'builtin:${type.serializedName}';
  }

  bool get isBuiltin => kind == HomeSectionKind.builtin;
  bool get isPluginDynamic => kind == HomeSectionKind.pluginDynamic;

  static List<HomeSectionConfig> legacyDefaults() => const [
    HomeSectionConfig(
      type: HomeSectionType.libraryTilesSmall,
      enabled: true,
      order: 0,
    ),
    HomeSectionConfig(type: HomeSectionType.resume, enabled: true, order: 1),
    HomeSectionConfig(type: HomeSectionType.nextUp, enabled: true, order: 2),
    HomeSectionConfig(
      type: HomeSectionType.latestMedia,
      enabled: true,
      order: 3,
    ),
    HomeSectionConfig(
      type: HomeSectionType.recentlyReleased,
      enabled: false,
      order: 4,
    ),
    HomeSectionConfig(type: HomeSectionType.liveTv, enabled: false, order: 5),
    HomeSectionConfig(
      type: HomeSectionType.libraryButtons,
      enabled: false,
      order: 6,
    ),
    HomeSectionConfig(
      type: HomeSectionType.resumeAudio,
      enabled: false,
      order: 7,
    ),
    HomeSectionConfig(
      type: HomeSectionType.resumeBook,
      enabled: false,
      order: 8,
    ),
    HomeSectionConfig(
      type: HomeSectionType.activeRecordings,
      enabled: false,
      order: 9,
    ),
    HomeSectionConfig(
      type: HomeSectionType.collections,
      enabled: false,
      order: 10,
    ),
    HomeSectionConfig(
      type: HomeSectionType.favoriteMovies,
      enabled: false,
      order: 11,
    ),
    HomeSectionConfig(
      type: HomeSectionType.favoriteSeries,
      enabled: false,
      order: 12,
    ),
    HomeSectionConfig(
      type: HomeSectionType.favoriteEpisodes,
      enabled: false,
      order: 13,
    ),
    HomeSectionConfig(
      type: HomeSectionType.favoritePeople,
      enabled: false,
      order: 14,
    ),
    HomeSectionConfig(
      type: HomeSectionType.favoriteArtists,
      enabled: false,
      order: 15,
    ),
    HomeSectionConfig(
      type: HomeSectionType.favoriteMusicVideos,
      enabled: false,
      order: 16,
    ),
    HomeSectionConfig(
      type: HomeSectionType.favoriteAlbums,
      enabled: false,
      order: 17,
    ),
    HomeSectionConfig(
      type: HomeSectionType.favoriteSongs,
      enabled: false,
      order: 18,
    ),
    HomeSectionConfig(type: HomeSectionType.genres, enabled: false, order: 19),
    HomeSectionConfig(
      type: HomeSectionType.playlists,
      enabled: false,
      order: 20,
    ),
    HomeSectionConfig(
      type: HomeSectionType.studios,
      enabled: false,
      order: 21,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrShortcuts,
      enabled: false,
      order: 22,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrRecentRequests,
      enabled: false,
      order: 21,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrWatchlist,
      enabled: false,
      order: 22,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrRecentlyAdded,
      enabled: false,
      order: 23,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrPopularMovies,
      enabled: false,
      order: 24,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrUpcomingMovies,
      enabled: false,
      order: 25,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrPopularSeries,
      enabled: false,
      order: 26,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrUpcomingSeries,
      enabled: false,
      order: 27,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrTrending,
      enabled: false,
      order: 28,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrMovieGenres,
      enabled: false,
      order: 29,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrStudios,
      enabled: false,
      order: 30,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrSeriesGenres,
      enabled: false,
      order: 31,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seerrNetworks,
      enabled: false,
      order: 32,
    ),
    HomeSectionConfig(
      type: HomeSectionType.radarrCalendar,
      enabled: false,
      order: 38,
    ),
    HomeSectionConfig(
      type: HomeSectionType.sonarrCalendar,
      enabled: false,
      order: 39,
    ),
    // These carry a toggle preference too, but they still need a section entry.
    // Without one there was nowhere for turning the row off to persist, so the
    // next sync kept bringing it back.
    HomeSectionConfig(
      type: HomeSectionType.sinceYouWatched1,
      enabled: false,
      order: 40,
    ),
    HomeSectionConfig(
      type: HomeSectionType.sinceYouWatched2,
      enabled: false,
      order: 41,
    ),
    HomeSectionConfig(
      type: HomeSectionType.sinceYouWatched3,
      enabled: false,
      order: 42,
    ),
    HomeSectionConfig(
      type: HomeSectionType.sinceYouWatched4,
      enabled: false,
      order: 43,
    ),
    HomeSectionConfig(
      type: HomeSectionType.sinceYouWatched5,
      enabled: false,
      order: 44,
    ),
    HomeSectionConfig(
      type: HomeSectionType.rewatch,
      enabled: false,
      order: 45,
    ),
    HomeSectionConfig(
      type: HomeSectionType.seasonal,
      enabled: false,
      order: 46,
    ),
    HomeSectionConfig(
      type: HomeSectionType.onNow,
      enabled: false,
      order: 47,
    ),
    HomeSectionConfig(
      type: HomeSectionType.mdblistWatchingNow,
      enabled: false,
      order: 48,
    ),
  ];

  static const _leading = [
    HomeSectionType.resume,
    HomeSectionType.tasterrRecommended,
    HomeSectionType.latestMovies,
    HomeSectionType.seerrTrending,
    HomeSectionType.tasterrWatched,
    HomeSectionType.latestSeries,
    HomeSectionType.seerrPopularMovies,
    HomeSectionType.tasterrUnexpected,
    HomeSectionType.seerrPopularSeries,
    HomeSectionType.tasterrMovies,
    HomeSectionType.seerrMovieGenres,
    HomeSectionType.tasterrTv,
    HomeSectionType.seerrSeriesGenres,
    HomeSectionType.tasterrSimilar,
    HomeSectionType.seerrStudios,
    HomeSectionType.seerrNetworks,
    HomeSectionType.seerrShortcuts,
  ];

  static List<HomeSectionConfig> numbered(Iterable<HomeSectionConfig> rows) =>
      [for (final (i, row) in rows.indexed) row.copyWith(order: i)];

  /// Adding from the footer is an explicit move. Rotate the active slots
  /// from the chosen slot onwards, leaving every other disabled slot intact.
  /// Resolve by id against the latest layout in case a profile sync intervened.
  static List<HomeSectionConfig>? appendHidden(
    List<HomeSectionConfig> current,
    String id,
  ) {
    final rows = current.toList()..sort((a, b) => a.order.compareTo(b.order));
    final index = rows.indexWhere((row) => row.stableId == id);
    if (index < 0 || rows[index].enabled ||
        rows[index].type == HomeSectionType.mediaBar ||
        rows.any((row) => row.enabled && row.stableId == id)) {
      return null;
    }
    final added = rows[index].copyWith(enabled: true);
    var slot = index;
    for (var i = index + 1; i < rows.length; i++) {
      if (!rows[i].enabled || rows[i].type == HomeSectionType.mediaBar) continue;
      rows[slot] = rows[i];
      slot = i;
    }
    rows[slot] = added;
    return numbered(rows);
  }

  static List<HomeSectionConfig> defaults() => migrate(legacyDefaults());

  /// Split the old Latest slot once. Existing library and plugin rows retain
  /// their visibility. An untouched, all-off Seerr block was the old default.
  static List<HomeSectionConfig> migrate(
    List<HomeSectionConfig> previous, {
    Map<SeerrRowType, bool> discover = const {},
    bool restore = false,
  }) {
    final old = {for (final row in previous) row.stableId: row};
    final hasSelections = previous.any(
      (row) => row.type.seerrRowType != null && row.enabled,
    );
    final latest = previous.where((r) => r.type == HomeSectionType.latestMedia)
        .firstOrNull?.enabled ?? true;
    final rows = <String, HomeSectionConfig>{};
    void add(HomeSectionConfig row) {
      final original = old[row.stableId];
      var enabled = original?.enabled ?? row.enabled;
      final source = row.type.seerrRowType;
      if (source != null) {
        enabled = restore ? original?.enabled ?? false
            : hasSelections && original != null ? original.enabled
            : discover[source] ?? true;
      } else if (row.type == HomeSectionType.latestMovies ||
          row.type == HomeSectionType.latestSeries) {
        enabled = latest;
      }
      rows.putIfAbsent(row.stableId, () => row.copyWith(enabled: enabled));
    }

    if (!restore) {
      for (final type in _leading) {
        add(HomeSectionConfig(type: type));
      }
    }
    for (final row in previous) {
      add(row);
      if (restore && row.type == HomeSectionType.latestMedia) {
        add(const HomeSectionConfig(type: HomeSectionType.latestMovies));
        add(const HomeSectionConfig(type: HomeSectionType.latestSeries));
      }
    }
    for (final type in SeerrRowType.values) {
      add(HomeSectionConfig(type: type.homeSectionType));
    }
    return numbered(rows.values);
  }

  /// A legacy sync doesn't carry disabled positions or the new row types.
  /// Preserve the slots known only to this client when updating the others.
  static List<HomeSectionConfig> mergeLegacy(
    List<HomeSectionConfig> local, List<HomeSectionConfig> incoming,
  ) {
    final byId = {for (final row in incoming) row.stableId: row};
    return numbered([
      for (final row in local)
        if (byId.remove(row.stableId) case final updated?)
          row.copyWith(enabled: updated.enabled)
        else
          row,
      ...byId.values,
    ]);
  }

  static bool isSupportedJson(Map<String, dynamic> json) {
    if (json['kind'] != HomeSectionKind.pluginDynamic.serializedName) return true;
    final source = json['pluginSource'] as String?;
    return HomeSectionPluginSource.values.any((s) => s.serializedName == source);
  }

  static List<HomeSectionConfig> fromJsonString(String jsonString, {bool legacy = false}) {
    if (jsonString.isEmpty) return legacy ? legacyDefaults() : defaults();
    try {
      final list = jsonDecode(jsonString) as List;
      final parsed = <HomeSectionConfig>[];
      for (final e in list) {
        if (e is Map<String, dynamic> && isSupportedJson(e)) {
          final cfg = HomeSectionConfig.fromJson(e);
          if (cfg.isBuiltin && cfg.type == HomeSectionType.none) {
            continue;
          }
          parsed.add(cfg);
        }
      }
      return _appendMissingBuiltins(parsed, legacy ? legacyDefaults() : defaults());
    } catch (_) {
      return legacy ? legacyDefaults() : defaults();
    }
  }

  /// Adds any built-in sections missing from a user's saved config, like the
  /// Seerr watchlist, so they show up without needing a reset. New sections
  /// keep their default enabled state and go at the end to keep the user's
  /// existing order.
  static List<HomeSectionConfig> _appendMissingBuiltins(
    List<HomeSectionConfig> parsed, List<HomeSectionConfig> catalog,
  ) {
    final presentTypes = parsed
        .where((c) => c.isBuiltin)
        .map((c) => c.type)
        .toSet();
    final merged = List<HomeSectionConfig>.of(parsed);
    var order = parsed.fold<int>(-1, (m, c) => c.order > m ? c.order : m) + 1;
    for (final def in catalog) {
      if (def.isBuiltin && !presentTypes.contains(def.type)) {
        merged.add(def.copyWith(order: order++));
      }
    }
    return merged;
  }

  static String toJsonString(List<HomeSectionConfig> configs) =>
      jsonEncode(configs.map((c) => c.toJson()).toList());
}
