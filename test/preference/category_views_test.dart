import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/preference/home_rows.dart';

void main() {
  const base = HomeRowsSettings(allType: HomeRowKind.modern, allDetails: true);
  final key = 'a' * 64;
  test('old Home layouts keep their wire format and have no override', () {
    expect(HomeRowsSettings.decode(base.encode()), base);
    expect(jsonDecode(base.encode())['all'].containsKey('categories'), false);
  });

  test(
    'theme all and homeRowTypes both carry sparse overrides through row edits',
    () {
      final views = const CategoryViews()
          .update(
            key,
            const CategoryLayout(
              flags: {CategoryOption.hero: false},
              kind: HomeRowKind.compact,
            ),
          )
          .update(
            null,
            const CategoryLayout(size: 120, hidden: {CategoryRail.recent}),
          );
      final rows = base
          .withCategories(views)
          .withAll(type: HomeRowKind.classic);
      final all = jsonDecode(rows.encode())['all'];
      final restored = HomeRowsSettings.decode(jsonEncode({'all': all}))!;
      expect(restored, rows);
      final category = restored.categories!.forKey(key);
      expect(category.size, 120);
      expect(category.kind, HomeRowKind.compact);
      expect(category.enabled(CategoryOption.hero), false);
      expect(category.visible, isNot(contains(CategoryRail.recent)));
      expect(
        views.update(key, null).forKey(key).enabled(CategoryOption.hero),
        true,
      );
    },
  );

  test(
    'future, duplicate and invalid settings cannot duplicate or blank the list',
    () {
      final layout = CategoryLayout.parse({
        'limit': -3,
        'size': 100.0,
        'order': ['recent', 'recent', 'future'],
        'hidden': ['future'],
        'personalized': false,
      });
      expect(layout.order!.first, CategoryRail.recent);
      expect(layout.order!.length, CategoryRail.values.length);
      expect(layout.visible, isNot(contains(CategoryRail.recommended)));
      expect(layout.visible, isNot(contains(CategoryRail.similar)));
      expect(layout.limit, 1);
      expect(layout.size, isNull);
    },
  );
}
