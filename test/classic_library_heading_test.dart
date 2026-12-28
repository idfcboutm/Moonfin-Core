import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/screens/browse/classic_library_heading.dart';

void main() {
  for (final width in [360.0, 520.0, 800.0, 1100.0]) {
    testWidgets('German collection header at width $width', (tester) async {
      tester.view.physicalSize = const Size(1200, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const field = Key('search');
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: width,
              child: const ClassicLibraryHeading(
                name: 'Sammlungen',
                count: 8,
                scale: 1,
                compact: false,
                search: SizedBox(
                  key: field,
                  height: 44,
                  width: double.infinity,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final name = tester.getRect(find.text('Sammlungen'));
      final count = tester.getRect(find.text('8 Inhalte'));
      final search = tester.getRect(find.byKey(field));
      expect(count.left - name.right, greaterThanOrEqualTo(12));
      if (width == 360) {
        expect(search.top, greaterThan(count.bottom));
      } else {
        expect(search.left - count.right, greaterThanOrEqualTo(16));
      }
    });
  }
}
