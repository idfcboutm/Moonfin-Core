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
    testWidgets(
      'header at $size keeps type, filter and grid accessible without duplicate actions',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final all = FocusNode();
        var type = '';
        addTearDown(all.dispose);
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
                    mediaSelector: CategoryMediaSelector(
                      selected: 'tv',
                      onChanged: (v) => type = v,
                    ),
                    onAll: () => tapped++,
                    onDown: () => down++,
                    onSettings: () {},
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
        if (size.width < 600) {
          expect(down, 0);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.pumpAndSettle();
          expect(all.hasFocus, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
        }
        expect(find.text('Details'), findsNothing);
        expect(find.text('Anfordern'), findsNothing);
        expect(find.text('The feature'), findsOneWidget);
        await tester.tap(find.text('Filme'));
        expect(type, 'movie');
        expect(down, 1);
        await draw(
          const CategoryLayout(
            flags: {
              CategoryOption.ratings: false,
              CategoryOption.status: false,
            },
          ),
        );
        expect(find.textContaining('8,2'), findsNothing);
        await draw(const CategoryLayout(flags: {CategoryOption.hero: false}));
        expect(find.text('The feature'), findsNothing);
        await tester.tap(find.text('Alle anzeigen'));
        expect(tapped, 2);
      },
    );
  }

  testWidgets(
    'remote reaches filters, media selector and the return to cards',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final all = FocusNode();
      final card = FocusNode();
      addTearDown(all.dispose);
      addTearDown(card.dispose);
      var type = '';
      var settings = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  height: 220,
                  child: CategoryHeader(
                    name: 'Netflix',
                    layout: const CategoryLayout(),
                    item: item,
                    mediaSelector: CategoryMediaSelector(
                      selected: 'tv',
                      onChanged: (v) => type = v,
                    ),
                    allFocus: all,
                    onAll: () {},
                    onSettings: () => settings++,
                    onDown: card.requestFocus,
                  ),
                ),
                TextButton(
                  focusNode: card,
                  onPressed: () {},
                  child: const Text('Card'),
                ),
              ],
            ),
          ),
        ),
      );
      Future<void> key(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      all.requestFocus();
      await tester.pumpAndSettle();
      await key(LogicalKeyboardKey.arrowRight);
      await key(LogicalKeyboardKey.enter);
      expect(settings, 1);
      await key(LogicalKeyboardKey.arrowLeft);
      expect(all.hasFocus, isTrue);
      await key(LogicalKeyboardKey.arrowLeft);
      await key(LogicalKeyboardKey.arrowLeft);
      await key(LogicalKeyboardKey.enter);
      expect(type, 'movie');
      await key(LogicalKeyboardKey.arrowDown);
      expect(card.hasFocus, isTrue);
    },
  );
}
