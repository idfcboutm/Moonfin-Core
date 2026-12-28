part of 'home_rows.dart';

enum CategoryRail {
  recommended,
  resume,
  library,
  popular,
  added,
  recent,
  rated,
  upcoming,
  similar,
  favorites,
  unseen,
  requested,
  watchlist,
  classics,
  relatedGenre,
}

enum CategoryOption {
  grid,
  hero,
  logo,
  background,
  personalized,
  information,
  ratings,
  status,
}

/// Sparse overrides inherit later global changes. Only a deliberate reorder
/// or visibility change overrides the respective list.
class CategoryLayout {
  const CategoryLayout({
    this.flags = const {},
    this.kind,
    this.size,
    this.limit,
    this.order,
    this.hidden,
  });

  final Map<CategoryOption, bool> flags;
  final HomeRowKind? kind;
  final int? size;
  final int? limit;
  final List<CategoryRail>? order;
  final Set<CategoryRail>? hidden;

  bool enabled(CategoryOption option) =>
      flags[option] ?? option != CategoryOption.grid;

  List<CategoryRail> get visible => [
    for (final row in order ?? CategoryRail.values)
      if (hidden?.contains(row) != true &&
          (enabled(CategoryOption.personalized) ||
              (row != CategoryRail.recommended && row != CategoryRail.similar)))
        row,
  ];

  CategoryLayout over(CategoryLayout base) => CategoryLayout(
    flags: {...base.flags, ...flags},
    kind: kind ?? base.kind,
    size: size ?? base.size,
    limit: limit ?? base.limit,
    order: order ?? base.order,
    hidden: hidden ?? base.hidden,
  );

  Map<String, Object> toJson() => {
    for (final e in flags.entries) e.key.name: e.value,
    'kind': ?kind?.name,
    'size': ?size,
    'limit': ?limit,
    'order': ?order?.map((e) => e.name).toList(),
    'hidden': ?hidden?.map((e) => e.name).toList(),
  };

  static CategoryLayout parse(Object? raw) {
    if (raw is! Map) return const CategoryLayout();
    Set<CategoryRail>? read(String key) {
      final values = raw[key];
      if (values is! List) return null;
      final names = CategoryRail.values.asNameMap();
      return {for (final value in values) ?names[value]};
    }

    final order = read('order');
    return CategoryLayout(
      flags: {
        for (final key in CategoryOption.values)
          if (raw[key.name] case final bool value) key: value,
      },
      kind: HomeRowKind.values.asNameMap()[raw['kind']],
      size: switch (raw['size']) {
        final int n when HomeRowEntry.tileSizes.contains(n) => n,
        _ => null,
      },
      limit: switch (raw['limit']) {
        final int n => n.clamp(1, CategoryRail.values.length),
        _ => null,
      },
      order: order == null ? null : {...order, ...CategoryRail.values}.toList(),
      hidden: read('hidden'),
    );
  }
}

/// Presets and profile sync store only opaque category keys, never names,
/// server URLs, movie selections or recommendations.
class CategoryViews {
  const CategoryViews({
    this.defaults = const CategoryLayout(),
    this.individual = const {},
  });
  final CategoryLayout defaults;
  final Map<String, CategoryLayout> individual;

  CategoryLayout forKey(String? key) =>
      individual[key]?.over(defaults) ?? defaults;

  CategoryViews update(String? key, CategoryLayout? layout) {
    if (key == null) {
      return CategoryViews(
        defaults: layout ?? const CategoryLayout(),
        individual: individual,
      );
    }
    final next = Map.of(individual);
    if (layout == null || layout.toJson().isEmpty) {
      next.remove(key);
    } else {
      next[key] = layout;
    }
    return CategoryViews(defaults: defaults, individual: next);
  }

  Map<String, Object> toJson() => {
    'default': defaults.toJson(),
    for (final entry in individual.entries) entry.key: entry.value.toJson(),
  };

  static CategoryViews? parse(Object? raw) {
    if (raw is! Map) return null;
    final opaque = RegExp(r'^[0-9a-f]{64}$');
    return CategoryViews(
      defaults: CategoryLayout.parse(raw['default']),
      individual: {
        for (final key in raw.keys.whereType<String>())
          if (opaque.hasMatch(key)) key: CategoryLayout.parse(raw[key]),
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CategoryViews &&
      const DeepCollectionEquality().equals(toJson(), other.toJson());

  @override
  int get hashCode => const DeepCollectionEquality().hash(toJson());
}
