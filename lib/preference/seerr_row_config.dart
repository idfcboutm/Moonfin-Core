import 'dart:convert';

import 'preference_constants.dart';

class SeerrRowConfig {
  final SeerrRowType type;
  final bool enabled;
  final int order;

  const SeerrRowConfig({
    required this.type,
    this.enabled = true,
    this.order = 0,
  });

  factory SeerrRowConfig.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'] as String? ?? 'trending';
    return SeerrRowConfig(
      type: SeerrRowType.fromSerialized(typeName),
      enabled: json['enabled'] as bool? ?? true,
      order: json['order'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type.serializedName,
    'enabled': enabled,
    'order': order,
  };

  SeerrRowConfig copyWith({SeerrRowType? type, bool? enabled, int? order}) =>
      SeerrRowConfig(
        type: type ?? this.type,
        enabled: enabled ?? this.enabled,
        order: order ?? this.order,
      );

  static List<SeerrRowConfig> defaults() => [
    for (final (index, type) in const [
      SeerrRowType.shortcuts,
      SeerrRowType.tasterrRecommended,
      SeerrRowType.trending,
      SeerrRowType.tasterrWatched,
      SeerrRowType.popularMovies,
      SeerrRowType.popularSeries,
      SeerrRowType.tasterrUnexpected,
      SeerrRowType.tasterrMovies,
      SeerrRowType.tasterrTv,
      SeerrRowType.movieGenres,
      SeerrRowType.seriesGenres,
      SeerrRowType.tasterrSimilar,
      SeerrRowType.recentRequests,
      SeerrRowType.yourWatchlist,
      SeerrRowType.recentlyAdded,
      SeerrRowType.upcomingMovies,
      SeerrRowType.studios,
      SeerrRowType.upcomingSeries,
      SeerrRowType.networks,
    ].indexed)
      SeerrRowConfig(type: type, order: index),
  ];

  // Older plugins only retain enabled Seerr rows. Keep disabled slots
  // and client-only rows intact when applying such a payload.
  static List<SeerrRowConfig> mergeSync(
    List<SeerrRowConfig> local,
    Map<String, dynamic> data,
  ) {
    final raw = data['rowOrder'];
    if (raw is! List) return local;
    final names = {for (final t in SeerrRowType.values) t.serializedName: t};
    final active = <SeerrRowType>{for (final name in raw) ?names[name]};
    final layout = data['moonfinLayout'];
    if (layout is List &&
        layout.isNotEmpty &&
        layout.every(
          (item) => item is Map && names.containsKey(item['type']),
        )) {
      final rows = fromJsonString(jsonEncode(layout));
      if (rows.map((r) => r.type).toSet().length == rows.length) local = rows;
    } else if (active.isEmpty) {
      return local;
    }
    final sorted = List.of(local)..sort((a, b) => a.order.compareTo(b.order));
    final queue = active.where((t) => !t.isTasterr).iterator;
    return [
      for (final row in sorted)
        if (row.type.isTasterr)
          row
        else if (active.contains(row.type) && queue.moveNext())
          SeerrRowConfig(type: queue.current, order: row.order)
        else
          row.copyWith(enabled: false),
    ];
  }

  static List<SeerrRowConfig> fromJsonString(String jsonString) {
    if (jsonString.isEmpty) return defaults();
    try {
      final list = jsonDecode(jsonString) as List;
      final parsed = list
          .map((e) => SeerrRowConfig.fromJson(e as Map<String, dynamic>))
          .toList();
      return _appendMissingDefaults(parsed);
    } catch (_) {
      return defaults();
    }
  }

  /// Adds any default rows missing from a user's saved config, like the
  /// watchlist row, so they show up without needing a reset. New rows go at
  /// the end to keep the user's existing order.
  static List<SeerrRowConfig> _appendMissingDefaults(
    List<SeerrRowConfig> parsed,
  ) {
    final present = parsed.map((c) => c.type).toSet();
    final merged = List<SeerrRowConfig>.of(parsed);
    var order = parsed.fold<int>(-1, (m, c) => c.order > m ? c.order : m) + 1;
    for (final def in defaults()) {
      if (!present.contains(def.type)) {
        merged.add(def.copyWith(order: order++));
      }
    }
    return merged;
  }

  static String toJsonString(List<SeerrRowConfig> configs) =>
      jsonEncode(configs.map((c) => c.toJson()).toList());
}
