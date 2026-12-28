import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/ui/screens/home/category_header.dart';

void main() {
  const item = AggregatedItem(
    id: '11',
    serverId: 'local',
    rawData: {
      'Name': 'The feature',
      'ProductionYear': 2021,
      'CommunityRating': 8.2,
      'Overview': 'Overview',
      'UserData': {'PlaybackPositionTicks': 100},
    },
  );
  for (final size in [
    const Size(320, 680),
    const Size(800, 420),
    const Size(1280, 720),
  ]) {
    testWidgets('header at $size keeps grid, focus and details accessible', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final all = FocusNode();
      final details = FocusNode();
      addTearDown(all.dispose);
      addTearDown(details.dispose);
      var tapped = 0;
      var down = 0;
      Future<void> draw(CategoryLayout layout) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('de'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                height: CategoryHeader.extent(size, layout, 1),
                child: CategoryHeader(
                  name: 'A very long studio name',
                  layout: layout,
                  item: item,
                  allFocus: all,
                  detailsFocus: details,
                  onAll: () => tapped++,
                  onDown: () => down++,
                  onSettings: () {},
                  onDetails: () {},
                  onPlay: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await draw(const CategoryLayout());
      expect(find.textContaining('8,2'), findsOneWidget);
      all.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(tapped, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(details.hasFocus, true);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(down, 1);
      await draw(
        const CategoryLayout(
          flags: {CategoryOption.ratings: false, CategoryOption.status: false},
        ),
      );
      expect(find.textContaining('8,2'), findsNothing);
      await draw(const CategoryLayout(flags: {CategoryOption.hero: false}));
      expect(find.text('The feature'), findsNothing);
      await tester.tap(find.text('Alle anzeigen'));
      expect(tapped, 2);
    });
  }
}
