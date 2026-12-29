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
    this.providerOrder,
    this.hiddenBrands,
    this.logoOrder,
    this.hiddenLogos,
  });

  final Map<CategoryOption, bool> flags;
  final HomeRowKind? kind;
  final int? size;
  final int? limit;
  final List<CategoryRail>? order;
  final Set<CategoryRail>? hidden;
  final List<String>? providerOrder, logoOrder;
  final Set<String>? hiddenBrands, hiddenLogos;

  static const brandBar = 'brands';
  static int maxRows(List<CategoryBrand> brands) =>
      CategoryRail.values.length + (brands.isEmpty ? 0 : brands.length + 1);

  List<CategoryBrand> logos(List<CategoryBrand> brands) {
    final byName = {for (final b in brands) b.name: b};
    return [
      for (final name in {...?logoOrder, ...byName.keys}) ?byName[name],
    ];
  }

  /// Keep disabled and currently unavailable brands in the ordered list.
  /// Only filter when displaying it. Legacy layouts keep their rail order.
  List<String> rowsFor(List<CategoryBrand> brands) {
    final normal = (order ?? CategoryRail.values).map((r) => r.name).toList();
    if (brands.isEmpty) return normal;
    final keys = brands.map((b) => b.rowKey).toList();
    final index = normal.indexOf(CategoryRail.recent.name);
    normal.insertAll(index < 0 ? normal.length : index + 1, keys);
    normal.insert(0, brandBar);
    return {
      for (final key in providerOrder ?? const <String>[])
        if (normal.contains(key)) key,
      ...normal,
    }.toList();
  }

  bool isHidden(String key) {
    final rail = CategoryRail.values.asNameMap()[key];
    return rail == null
        ? hiddenBrands?.contains(key) == true
        : hidden?.contains(rail) == true;
  }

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
    providerOrder: providerOrder ?? base.providerOrder,
    hiddenBrands: hiddenBrands ?? base.hiddenBrands,
    logoOrder: logoOrder ?? base.logoOrder,
    hiddenLogos: hiddenLogos ?? base.hiddenLogos,
  );

  Map<String, Object> toJson() => {
    for (final e in flags.entries) e.key.name: e.value,
    'kind': ?kind?.name,
    'size': ?size,
    'limit': ?limit,
    'order': ?order?.map((e) => e.name).toList(),
    'hidden': ?hidden?.map((e) => e.name).toList(),
    'providerOrder': ?providerOrder,
    'hiddenBrands': ?hiddenBrands?.toList(),
    'logoOrder': ?logoOrder,
    'hiddenLogos': ?hiddenLogos?.toList(),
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
    Set<String>? keys(String field, Set<String> allowed) {
      final values = raw[field];
      return values is List
          ? values.whereType<String>().where(allowed.contains).toSet()
          : null;
    }

    final logos = CategoryBrand.values.asNameMap().keys.toSet();
    final brands = {brandBar, for (final b in CategoryBrand.values) b.rowKey};
    final combined = {...brands, ...CategoryRail.values.asNameMap().keys};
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
        final int n => n.clamp(1, maxRows(CategoryBrand.values)),
        _ => null,
      },
      order: order == null ? null : {...order, ...CategoryRail.values}.toList(),
      hidden: read('hidden'),
      providerOrder: keys('providerOrder', combined)?.toList(),
      hiddenBrands: keys('hiddenBrands', brands),
      logoOrder: keys('logoOrder', logos)?.toList(),
      hiddenLogos: keys('hiddenLogos', logos),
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
