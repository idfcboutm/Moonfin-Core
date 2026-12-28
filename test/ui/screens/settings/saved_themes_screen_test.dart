import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/storage_path_service.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/settings/saved_themes_screen.dart';
import 'package:moonfin/ui/screens/settings/theme_pick.dart';
import 'package:moonfin/ui/theme/app_theme_controller.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestSync extends PluginSyncService {
  _TestSync(super.prefs, super.store, Dio dio) : super(dio: dio);

  @override
  bool get pluginAvailable => true;
}

class _Client extends Mock implements MediaServerClient {}

class _Storage extends Mock implements StoragePathService {}

void main() {
  late UserPreferences prefs;
  late AppThemeController controller;
  late ThemeSpec preset;
  late List<String> writes;

  Future<void> start(
    WidgetTester tester, {
    bool admin = true,
    bool tv = false,
    bool picker = false,
  }) async {
    PlatformDetection.setInterfaceLayout(
      tv ? InterfaceLayout.tv : InterfaceLayout.phone,
    );
    SharedPreferences.setMockInitialValues({
      'pref_last_server_id': 'srv1',
      'pref_last_user_id': 'user1',
    });
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    final client = _Client();
    when(() => client.baseUrl).thenReturn('http://plugin.test');
    when(() => client.accessToken).thenReturn('test');
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => client.deviceInfo).thenReturn(
      const DeviceInfo(
        id: 'dev1',
        name: 'test',
        appName: 'moonfin',
        appVersion: '1',
      ),
    );
    final dio = Dio();
    writes = [];
    final sync = _TestSync(prefs, store, dio);
    final users = UserRepository()
      ..setCurrentUser(
        PrivateUser(
          id: 'user1',
          name: 'Test',
          serverId: 'srv1',
          accessToken: 'test',
          lastUsed: DateTime(2026),
          isAdministrator: admin,
        ),
      );
    GetIt.instance
      ..registerSingleton<UserPreferences>(prefs)
      ..registerSingleton<PluginSyncService>(sync)
      ..registerSingleton<UserRepository>(users, dispose: (u) => u.dispose())
      ..registerSingleton<MediaServerClient>(client)
      ..registerSingleton<StoragePathService>(_Storage());
    final catalog = <Map<String, dynamic>>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final path = options.uri.path;
          dynamic data;
          if (path.endsWith('/Moonfin/Themes')) {
            data = catalog;
          } else if (path.contains('/Moonfin/Admin/Themes')) {
            writes.add(options.method);
            catalog.clear();
            if (options.method == 'POST') {
              catalog.add(options.data as Map<String, dynamic>);
            }
            data = {'success': true};
          }
          handler.resolve(
            Response(requestOptions: options, data: data, statusCode: 200),
          );
        },
      ),
    );
    controller = AppThemeController.fromPreferences(prefs);
    await prefs.set(UserPreferences.controlsHideDelay, 8000);
    await tester.runAsync(
      () => sync.saveAppearancePreset(client, controller.pickedTheme, 'Cinema'),
    );
    preset = ThemeRegistry.customThemes.single;
    writes.clear();
    await prefs.set(UserPreferences.controlsHideDelay, 3000);
    await tester.pumpWidget(
      AppThemeScope(
        controller: controller,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: picker
              ? Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => pickTheme(context, preset.id),
                      child: const Text('Pick'),
                    ),
                  ),
                )
              : const SavedThemesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  tearDown(() async {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    ThemeRegistry.replaceCustomThemes(const []);
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    await GetIt.instance.reset();
  });

  Future<void> tap(WidgetTester tester, String label) async {
    final item = find.text(label);
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'TV actions are reachable and destructive confirmations default to Cancel',
    (tester) async {
      await start(tester, tv: true);
      for (final (label, steps) in [('Overwrite', 2), ('Delete', 4)]) {
        await tap(tester, 'Cinema');
        expect(find.text('Apply with device settings'), findsOneWidget);
        for (var i = 0; i < steps; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(FilledButton, label), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(writes, isEmpty);
        expect(find.byType(AlertDialog), findsNothing);
      }
    },
  );

  testWidgets('rename pre-fills the saved name and delete needs confirmation', (
    tester,
  ) async {
    await start(tester);
    await tap(tester, 'Cinema');
    await tap(tester, 'Rename');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Cinema',
    );
    await tester.enterText(find.byType(TextField), 'Evening');
    await tester.pumpAndSettle();
    await tap(tester, 'Save');
    expect(ThemeRegistry.customThemes.single.id, preset.id);
    await tap(tester, 'Evening');
    await tap(tester, 'Delete');
    expect(writes, ['POST']);
    await tap(tester, 'Delete');
    expect(writes, ['POST', 'DELETE']);
    expect(ThemeRegistry.customThemes, isEmpty);
  });

  testWidgets('a viewer can apply but cannot manage a shared theme', (
    tester,
  ) async {
    await start(tester, admin: false);
    await tap(tester, 'Cinema');
    for (final label in ['Overwrite', 'Rename', 'Delete']) {
      expect(find.text(label), findsNothing);
    }
    await tap(tester, 'Apply');
    expect(controller.activeCustomId, preset.id);
    expect(prefs.get(UserPreferences.controlsHideDelay), 8000);
    expect(writes, isEmpty);
  });

  testWidgets('the app theme picker confirms before restoring a preset', (
    tester,
  ) async {
    await start(tester, picker: true);
    await tap(tester, 'Pick');
    await tap(tester, 'Cancel');
    expect(prefs.get(UserPreferences.controlsHideDelay), 3000);
    await tap(tester, 'Pick');
    await tap(tester, 'Apply');
    expect(prefs.get(UserPreferences.controlsHideDelay), 8000);
    expect(controller.activeCustomId, preset.id);
  });
}
