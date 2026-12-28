import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/screens/seerr/seerr_request_actions.dart';
import 'package:server_core/server_core.dart';

class _Tasks extends Fake implements AdminTasksApi {
  int starts = 0;
  bool running = false;
  String result = 'Completed';

  @override
  Future<List<Map<String, dynamic>>> getTasks({bool? isHidden}) async => [
    {
      'Key': 'RefreshLibrary',
      'Id': 'scan',
      'State': running ? 'Running' : 'Idle',
    },
  ];

  @override
  Future<void> startTask(String taskId) async {
    expect(taskId, 'scan');
    starts++;
  }

  @override
  Future<Map<String, dynamic>> getTask(String taskId) async => {
    'Id': 'scan',
    'State': 'Idle',
    'LastExecutionResult': {
      'StartTimeUtc': '2026-01-01T10:00:00Z',
      'EndTimeUtc': '2026-01-01T10:00:01Z',
      'Status': result,
    },
  };
}

void main() {
  late _Tasks tasks;
  int refreshes = 0;
  setUp(() {
    tasks = _Tasks();
    refreshes = 0;
  });
  Widget app({bool admin = true, bool busy = false}) => MaterialApp(
    locale: const Locale('de'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(
      body: SeerrRequestActions(
        tasks: admin ? tasks : null,
        visible: true,
        busy: busy,
        refreshing: false,
        onRefresh: () => refreshes++,
      ),
    ),
  );
  final scan = find.text('Alle Bibliotheken scannen');
  testWidgets('remote activation and a short scan refresh once', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    Focus.of(tester.element(scan)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(tasks.starts, 1);
    await tester.tap(find.text('Scan läuft …'));
    await tester.pump(const Duration(seconds: 3));
    expect(tasks.starts, 1);
    expect(refreshes, 1);
    expect(scan, findsOneWidget);
  });
  testWidgets('running scan is observed without starting again', (
    tester,
  ) async {
    tasks.running = true;
    await tester.pumpWidget(app(busy: true));
    await tester.pumpAndSettle();
    await tester.tap(scan);
    await tester.pump(const Duration(seconds: 3));
    expect(tasks.starts, 0);
    expect(refreshes, 0);
    await tester.pumpWidget(app());
    expect(refreshes, 1);
  });
  testWidgets('failed scan does not report success', (tester) async {
    tasks.result = 'Failed';
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(scan);
    await tester.pump(const Duration(seconds: 3));
    expect(refreshes, 0);
    expect(scan, findsOneWidget);
  });
  testWidgets('compact refresh without admin access', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(admin: false));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.video_library_outlined), findsNothing);
    expect(find.byTooltip('Aktualisieren'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    expect(refreshes, 1);
  });
}
