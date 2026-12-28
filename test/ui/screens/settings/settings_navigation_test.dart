import 'package:moonfin/ui/widgets/settings/preference_tiles.dart';
import 'package:moonfin/ui/widgets/settings/settings_panel.dart';
import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/di/providers.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/settings/settings_side_panel.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:moonfin/ui/theme/app_theme.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/achievements_service.dart';
import 'package:server_core/server_core.dart'
    show MediaServerClient, ItemsApi, ServerType;

class Client extends Mock implements MediaServerClient {}

class Items extends Mock implements ItemsApi {}

class Sync extends Mock implements PluginSyncService {}

class Ach extends Mock implements AchievementsService {}

class Session extends Mock implements SessionRepository {}

void main() {
  testWidgets('search returns to results and then to the original TV tab', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    GetIt.I.registerSingleton<PreferenceStore>(store);
    GetIt.I.registerSingleton<UserPreferences>(UserPreferences(store));
    final s = Session();
    when(() => s.activeUserIsAutoLoginTarget).thenReturn(true);
    GetIt.I.registerSingleton<SessionRepository>(s);

    final sync = Sync();
    final ac = Ach();
    final client = Client();
    when(() => sync.seerrAvailable).thenReturn(false);
    when(() => sync.tmdbAvailable).thenReturn(false);
    when(() => sync.pluginAvailable).thenReturn(false);
    when(() => sync.calendarAvailable).thenReturn(false);
    when(() => sync.calendarRemindersAvailable).thenReturn(false);
    when(() => sync.notificationsOffered).thenReturn(false);
    when(() => sync.notificationCenter).thenReturn(false);
    when(() => ac.socialAvailable).thenReturn(false);
    when(() => ac.available).thenReturn(false);
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => client.itemsApi).thenReturn(Items());
    GetIt.I.registerSingleton<MediaServerClient>(client);
    GetIt.I.registerSingleton<AchievementsService>(ac);
    GetIt.I.registerSingleton<PluginSyncService>(sync);
    Future<void> settle() async {
      for (int i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> keypress(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      for (int i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 110));
      }
    }

    addTearDown(() async {
      PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
      t.view.reset();
      await GetIt.I.reset();
    });
    PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
    t.view.physicalSize = const Size(1152, 648);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          kidsModeProvider.overrideWithValue(false),
          isAdminProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme.copyWith(
            textTheme: AppTheme.darkTheme.textTheme.apply(fontFamily: 'Roboto'),
          ),
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsListTypography(child: SettingsSidePanel()),
        ),
      ),
    );
    await settle();

    await keypress(LogicalKeyboardKey.arrowRight);
    await settle();
    await keypress(LogicalKeyboardKey.arrowDown);
    await settle();
    await keypress(LogicalKeyboardKey.arrowUp);
    final field = t.widget<CustomTVTextField>(find.byType(CustomTVTextField));
    final node = FocusManager.instance.rootScope.descendants.firstWhere(
      (n) => n.debugLabel == 'SettingsSearchField',
    );
    node.requestFocus();
    await settle();
    field.controller.text = 'Sprache';
    await settle();
    await keypress(LogicalKeyboardKey.arrowDown);
    await keypress(LogicalKeyboardKey.enter);
    await settle();
    expect(SettingsPanel.backHandlers.reversed.any((fn) => fn()), isTrue);
    await settle();
    expect(field.controller.text, 'Sprache');
    expect(SettingsPanel.backHandlers.reversed.any((fn) => fn()), isTrue);
    await settle();
    expect(field.controller.text, isEmpty);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'SettingsCategoryPill',
    );
    expect(find.text('Allgemein'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump();
  });
}
