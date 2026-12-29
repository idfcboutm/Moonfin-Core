import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:server_core/server_core.dart';

import '../../preference/home_rows.dart';
import '../../ui/screens/home/home_row_source.dart';
import '../models/aggregated_item.dart';
import '../models/category_brand.dart';
import '../models/home_row.dart';
import '../services/category_catalog.dart';

/// The row grid continues the same cursor. Rapid focus, wheel and touch
/// events share one read and cannot append a page twice.
class CategoryCursor {
  CategoryCursor(this.catalog, this.rail, {this.previewBrand});

  final CategoryBrand? previewBrand;
  String get key => previewBrand?.rowKey ?? rail.name;

  final CategoryCatalog catalog;
  final CategoryRail rail;
  final items = <AggregatedItem>[];
  final keys = <String>{};
  bool more = true;
  int _number = 1;
  Future<void>? _reading;
  bool failed = false;
  int _kept = 0;
  int _continuation = 1;

  /// Keep the route and its scroll position intact during detail pushes.
  /// Only shrink a deep result set after the user closes the row's grid.
  void releaseGrid() {
    if (_reading case final future?) {
      unawaited(future.then((_) => releaseGrid()));
      return;
    }
    if (items.length <= _kept) return;
    items.removeRange(_kept, items.length);
    keys
      ..clear()
      ..addAll(items.map(categoryItemKey));
    _number = _continuation;
    more = true;
    failed = false;
  }

  Future<void> read() =>
      _reading ??= _read().whenComplete(() => _reading = null);

  Future<void> _read() async {
    failed = false;
    final start = items.length;
    try {
      for (var n = 0; more && n < 3 && catalog.current; n++) {
        final page = await catalog.page(rail, _number);
        if (!catalog.current) return;
        _number++;
        more = page.more;
        for (final item in page.items) {
          if (keys.add(categoryItemKey(item))) items.add(item);
        }
        if (items.length <= 120 || _kept == 0) {
          _kept = items.length;
          _continuation = _number;
        }
        if (items.length - start >= 8) break;
      }
    } catch (_) {
      failed = true;
    }
  }
}

typedef CategoryTitle = String Function(CategoryRail rail, String? qualifier);

class CategoryHomeViewModel extends ChangeNotifier implements HomeRowSource {
  CategoryHomeViewModel(
    this.createCatalog,
    this.layout,
    this.title, {
    this.brandsTitle = 'Brands',
  });
  final String brandsTitle;
  final CategoryCatalog Function() createCatalog;
  final CategoryLayout layout;
  final CategoryTitle title;
  CategoryCatalog? _catalog;
  final _cursors = <String, CategoryCursor>{};
  final _pending = <String>[];
  final _loading = <String>{};
  List<String> _order = const [];
  final _brands = <String, CategoryBrand>{};
  List<AggregatedItem> _logos = const [];

  CategoryCatalog? get catalog => _catalog;
  CategoryCatalog? brandCatalog(CategoryBrand brand) =>
      _catalog?.forBrand(brand);
  bool _disposed = false;
  int _generation = 0;
  bool get failed => _cursors.values.any((cursor) => cursor.failed);
  @override
  List<HomeRow> rows = const [];
  @override
  bool get isLoading => _loading.isNotEmpty;
  @override
  bool get hasDeferredSections => _pending.isNotEmpty;
  @override
  ImageApi imageApiForServer(String serverId) => _catalog!.client.imageApi;

  CategoryCursor? cursor(HomeRow row) => _cursors[row.id];

  AggregatedItem? updateItem(
    AggregatedItem item,
    Map<String, dynamic> changes,
  ) {
    if (_disposed) return null;
    final key = categoryItemKey(item);
    AggregatedItem? changed;
    AggregatedItem update(AggregatedItem card) {
      if (categoryItemKey(card) != key ||
          (changes.containsKey('UserData') &&
              (card.id != item.id || card.serverId != item.serverId))) {
        return card;
      }
      return changed = AggregatedItem(
        id: card.id,
        serverId: card.serverId,
        rawData: {...card.rawData, ...changes},
      );
    }

    for (final cursor in _cursors.values) {
      for (var i = 0; i < cursor.items.length; i++) {
        cursor.items[i] = update(cursor.items[i]);
      }
    }
    rows = [
      for (final row in rows)
        if (row.items.any((card) => categoryItemKey(card) == key))
          row.copyWith(items: row.items.map(update).toList())
        else
          row,
    ];
    if (changed != null) notifyListeners();
    return changed;
  }

  @override
  Future<void> loadMoreForRow(int rowIndex) async {
    // The preview has a fixed end tile. Only its grid pages past that tile.
  }

  @override
  Future<void> refresh({
    bool preserveExisting = true,
    bool newMediaBar = false,
  }) async {
    _generation++;
    _catalog?.close();
    _catalog = createCatalog();
    _cursors.clear();
    _loading.clear();
    final catalog = _catalog!;
    final category = catalog.category;
    final brands = category.brands;
    _brands
      ..clear()
      ..addEntries(
        brands
            .where((b) => b.supports(category.tv))
            .map((b) => MapEntry(b.rowKey, b)),
      );
    _logos = [
      for (final b in layout.logos(brands))
        if (_brands.containsKey(b.rowKey) &&
            layout.hiddenLogos?.contains(b.name) != true)
          AggregatedItem(
            id: b.rowKey,
            serverId: 'seerr',
            rawData: {
              'Id': b.rowKey,
              'Name': b.label,
              'Type': 'CategoryBrand',
              'Brand': b.name,
            },
          ),
    ];
    _order = layout.rowsFor(brands);
    final enabled = {
      for (final r in layout.visible.where(catalog.supports)) r.name,
      if (_logos.isNotEmpty) CategoryLayout.brandBar,
      ..._brands.keys,
    };
    _pending
      ..clear()
      ..addAll(
        _order.where((id) => enabled.contains(id) && !layout.isHidden(id)),
      );
    rows = const [];
    await _batch();
  }

  int get _room => (layout.limit ?? _order.length) - rows.length;

  Future<void> _batch() async {
    final catalog = _catalog!;
    final generation = _generation;
    if (_disposed || !catalog.current || isLoading) return;
    if (_room <= 0) _pending.clear();
    // The popular page already backs resume and library. Expose it even
    // while those rows are scanning for matches in a sparse library.
    final sharedPage =
        !catalog.category.local &&
        _pending.length >= 4 &&
        _pending[3] == CategoryRail.popular.name &&
        _pending.take(3).contains(CategoryRail.library.name);
    final selected = _pending.take(_room.clamp(0, sharedPage ? 4 : 3)).toList();
    _pending.removeRange(0, selected.length);
    if (selected.remove(CategoryLayout.brandBar)) {
      rows = [
        ...rows,
        HomeRow(
          id: HomeRow.brandBarId,
          title: brandsTitle,
          items: _logos,
          categoryLayout: layout,
          rowType: HomeRowType.pluginDynamic,
          followsAllRows: true,
        ),
      ];
    }
    _loading.addAll(selected);
    if (_room <= 0) _pending.clear();
    notifyListeners();
    if (selected.isEmpty) return;
    final cursors = [
      for (final key in selected)
        if (_brands[key] case final brand?)
          CategoryCursor(
            catalog.forBrand(brand),
            CategoryRail.popular,
            previewBrand: brand,
          )
        else
          CategoryCursor(catalog, CategoryRail.values.byName(key)),
    ];
    final ready = <CategoryCursor>{};
    bool valid() => !_disposed && generation == _generation && catalog.current;
    // Keep fast responses in one frame. Don't let a slow optional feed
    // hold the whole screen on the initial skeleton.
    var progressive = false;
    final reveal = Timer(const Duration(milliseconds: 300), () {
      progressive = true;
      if (valid() && ready.isNotEmpty) _publish(ready);
    });
    try {
      await Future.wait(
        cursors.map((cursor) async {
          await cursor.read();
          if (!valid()) return;
          ready.add(cursor);
          if (progressive && ready.length < cursors.length) _publish(ready);
        }),
      );
    } finally {
      reveal.cancel();
    }
    if (!valid()) return;
    _loading.clear();
    _publish(cursors, notify: false);
    if (_room <= 0) _pending.clear();
    if (rows.length < 4 && hasDeferredSections) {
      await _batch();
    } else {
      notifyListeners();
    }
  }

  void _publish(Iterable<CategoryCursor> cursors, {bool notify = true}) {
    final catalog = _catalog!;
    int position(HomeRow row) => _order.indexOf(
      row.isBrandBar ? CategoryLayout.brandBar : _cursors[row.id]!.key,
    );
    final next = [...rows];
    var logosChanged = false;
    final ordered = cursors.toList()
      ..sort((a, b) => _order.indexOf(a.key).compareTo(_order.indexOf(b.key)));
    for (final cursor in ordered) {
      final rail = cursor.rail;
      final id = 'category_${cursor.key}';
      if (_cursors.containsKey(id)) continue;
      _cursors[id] = cursor;
      // Exact company lookups already include an optional logo. Enrich
      // the matching tile without blocking the strip or fetching details.
      if (cursor.catalog.companyLogo case final path?) {
        _logos = [
          for (final item in _logos)
            if (item.id == cursor.key)
              AggregatedItem(
                id: item.id,
                serverId: item.serverId,
                rawData: {...item.rawData, 'BrandLogo': path},
              )
            else
              item,
        ];
        logosChanged = true;
      }
      if (cursor.items.isEmpty) continue;
      final personal =
          rail == CategoryRail.recommended || rail == CategoryRail.similar;
      final seen = {
        for (final row in next)
          if (!row.isBrandBar && position(row) < _order.indexOf(cursor.key))
            ...row.items.map(categoryItemKey),
      };
      final fresh = cursor.items
          .where((i) => !seen.contains(categoryItemKey(i)))
          .toList();
      if (cursor.previewBrand == null &&
          next.any(
            (row) =>
                !row.isBrandBar &&
                _cursors[row.id]!.previewBrand == null &&
                setEquals(_cursors[row.id]!.keys, cursor.keys),
          )) {
        continue;
      }
      if (personal && fresh.isEmpty) continue;
      final preview = personal ? fresh : cursor.items;
      final qualifier = rail == CategoryRail.relatedGenre
          ? catalog.relatedName
          : rail == CategoryRail.similar
          ? catalog.seed
          : null;
      next.add(
        HomeRow(
          id: id,
          title: cursor.previewBrand?.label ?? title(rail, qualifier),
          items: preview.take(16).toList(),
          categoryLayout: layout,
          rowType: rail == CategoryRail.resume
              ? HomeRowType.resume
              : HomeRowType.pluginDynamic,
          followsAllRows: true,
        ),
      );
    }
    final bar = next.indexWhere((row) => row.isBrandBar);
    if (logosChanged && bar >= 0) {
      next[bar] = next[bar].copyWith(items: _logos);
    } else if (next.length == rows.length) {
      return;
    }
    rows = next..sort((a, b) => position(a).compareTo(position(b)));
    if (notify) notifyListeners();
  }

  @override
  void loadSectionsNear(Iterable<HomeRow> nearRows) {
    if (isLoading || rows.isEmpty || !hasDeferredSections) return;
    if (nearRows.any(
      (row) =>
          row == rows.last || (rows.length > 1 && row == rows[rows.length - 2]),
    )) {
      scheduleMicrotask(() {
        if (!_disposed && !isLoading) unawaited(_batch());
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _catalog?.close();
    super.dispose();
  }
}
