import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:server_core/server_core.dart';

import '../../preference/home_rows.dart';
import '../../ui/screens/home/home_row_source.dart';
import '../models/aggregated_item.dart';
import '../models/home_row.dart';
import '../services/category_catalog.dart';

/// The row grid continues the same cursor. Rapid focus, wheel and touch
/// events share one read and cannot append a page twice.
class CategoryCursor {
  CategoryCursor(this.catalog, this.rail);

  final CategoryCatalog catalog;
  final CategoryRail rail;
  final items = <AggregatedItem>[];
  final keys = <String>{};
  bool more = true;
  int _number = 1;
  Future<void>? _reading;
  bool failed = false;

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
        if (items.length - start >= 8) break;
      }
    } catch (_) {
      failed = true;
    }
  }
}

typedef CategoryTitle = String Function(CategoryRail rail, String? qualifier);

class CategoryHomeViewModel extends ChangeNotifier implements HomeRowSource {
  CategoryHomeViewModel(this.createCatalog, this.layout, this.title);
  final CategoryCatalog Function() createCatalog;
  final CategoryLayout layout;
  final CategoryTitle title;
  CategoryCatalog? _catalog;
  final _cursors = <String, CategoryCursor>{};
  final _pending = <CategoryRail>[];
  final _loading = <CategoryRail>{};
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

  AggregatedItem? updateStatus(AggregatedItem item, int? status) {
    final key = categoryItemKey(item);
    AggregatedItem? changed;
    AggregatedItem update(AggregatedItem card) {
      if (categoryItemKey(card) != key) return card;
      return changed = AggregatedItem(
        id: card.id,
        serverId: card.serverId,
        rawData: {...card.rawData, 'SeerrStatus': status},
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
    _pending
      ..clear()
      ..addAll(layout.visible.where(_catalog!.supports));
    rows = const [];
    await _batch();
  }

  int get _room => (layout.limit ?? CategoryRail.values.length) - rows.length;

  Future<void> _batch() async {
    final catalog = _catalog!;
    final generation = _generation;
    if (_disposed || !catalog.current || isLoading) return;
    if (_room <= 0) _pending.clear();
    final selected = _pending.take(_room.clamp(0, 3)).toList();
    _pending.removeRange(0, selected.length);
    _loading.addAll(selected);
    notifyListeners();
    if (selected.isEmpty) return;
    final cursors = [
      for (final rail in selected) CategoryCursor(catalog, rail),
    ];
    await Future.wait(cursors.map((c) => c.read()));
    if (_disposed || generation != _generation || !catalog.current) return;
    final next = [...rows];
    for (final cursor in cursors) {
      final rail = cursor.rail;
      final id = 'category_${rail.name}';
      _cursors[id] = cursor;
      if (cursor.items.isEmpty) continue;
      final personal =
          rail == CategoryRail.recommended || rail == CategoryRail.similar;
      final seen = {for (final row in next) ...row.items.map(categoryItemKey)};
      final fresh = cursor.items
          .where((i) => !seen.contains(categoryItemKey(i)))
          .toList();
      if (fresh.isEmpty &&
          next.any(
            (r) => setEquals(r.items.map(categoryItemKey).toSet(), cursor.keys),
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
          title: title(rail, qualifier),
          items: preview.take(16).toList(),
          categoryLayout: layout,
          rowType: rail == CategoryRail.resume
              ? HomeRowType.resume
              : HomeRowType.pluginDynamic,
          followsAllRows: true,
        ),
      );
    }
    rows = next;
    _loading.clear();
    if (_room <= 0) _pending.clear();
    if (rows.length < 4 && hasDeferredSections) {
      await _batch();
    } else {
      notifyListeners();
    }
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
