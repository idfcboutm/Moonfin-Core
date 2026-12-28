import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/screens/calendar/calendar_agenda_view.dart';

void main() {
  testWidgets('German agenda header wraps the full calendar button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 420,
            child: CalendarAgendaHeader(
              recent: false,
              onTab: (_) {},
              mobile: false,
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final recent = tester.getRect(find.text('Kürzlich ausgestrahlt'));
    final full = tester.getRect(find.text('Ganzer Kalender'));
    expect(full.top, greaterThan(recent.bottom));
    expect(full.right, lessThanOrEqualTo(420));
  });
}
