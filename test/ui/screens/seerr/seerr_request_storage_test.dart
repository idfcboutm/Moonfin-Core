import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/viewmodels/seerr_request_storage.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/screens/seerr/seerr_request_storage.dart';

void main() {
  Future<void> showStorage(
    WidgetTester tester,
    List<SeerrRequestSpace> data,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(width: 250, child: SeerrRequestStorage(targets: data)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('wraps on narrow screens and shows free space per destination', (
    tester,
  ) async {
    await showStorage(tester, [
      (isTv: false, is4k: false, freeBytes: 5 * (1 << 38)),
      (isTv: false, is4k: true, freeBytes: 0),
      (isTv: true, is4k: false, freeBytes: 820 * (1 << 30)),
      (isTv: true, is4k: true, freeBytes: null),
    ]);
    expect(find.text('Filme  1,25 TB frei'), findsOneWidget);
    expect(find.text('Filme 4K  0 B frei'), findsOneWidget);
    expect(find.text('Serien  820 GB frei'), findsOneWidget);
    expect(find.text('Serien 4K  —'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('distinguishes no services from unavailable storage', (
    tester,
  ) async {
    await showStorage(tester, const []);
    expect(find.byType(Text), findsNothing);
    await showStorage(tester, [(isTv: true, is4k: false, freeBytes: null)]);
    expect(find.text('Freier Speicher unbekannt'), findsOneWidget);
    expect(find.textContaining('0 B'), findsNothing);
  });
}
