import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/detail/detail_layout_metrics.dart';
import 'package:moonfin/ui/screens/detail/modern/modern_landscape_layout.dart';
import 'package:moonfin/ui/screens/detail/spotlight/spotlight_landscape_layout.dart';
import 'package:moonfin/ui/screens/home/home_screen.dart';
import 'package:moonfin/ui/widgets/atlas_toolbar_inset.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late UserPreferences prefs;
  const backdrop = SizedBox.expand(key: ValueKey('art'));
  const title = SizedBox(key: ValueKey('title'), height: 60, width: 120);
  const next = SizedBox(key: ValueKey('next'), height: 80, width: 80);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    GetIt.instance.registerSingleton<UserPreferences>(prefs);
    PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
  });

  tearDown(() async {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    await GetIt.instance.reset();
  });

  Widget page(double? bar, Widget child) => MaterialApp(
    home: MediaQuery(
      data: const MediaQueryData(
        size: Size(960, 540),
        padding: EdgeInsets.only(top: 12),
      ),
      child: AtlasToolbarInset(height: bar, child: child),
    ),
  );

  testWidgets('Seerr and Classic clear Atlas, including its music strip', (
    tester,
  ) async {
    for (final height in <double?>[95, 159, null]) {
      await tester.pumpWidget(
        page(
          height,
          Builder(
            builder: (context) {
              expect(
                HomeRowList.headerTop(context, 45),
                12 + (height ?? 45) + 8,
              );
              expect(
                classicDetailContentTop(context, 80),
                height == null ? 92 : 12 + height + 8,
              );
              return const SizedBox();
            },
          ),
        ),
      );
    }
  });

  testWidgets('Modern and Spotlight leave only art under the Atlas bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    for (final scale in [DesktopUiScale.small, DesktopUiScale.extraLarge]) {
      await prefs.set(UserPreferences.desktopUiScale, scale);
      for (final layout in [
        for (final upNext in [null, next])
          ModernLandscapeLayout(
            backdrop: backdrop,
            hero: title,
            upNext: upNext,
            tabBar: null,
            tabContent: const SizedBox(),
            topInset: 95,
          ),
        SpotlightLandscapeLayout(
          backdrop: backdrop,
          hero: title,
          cards: const SizedBox(),
          topInset: 95,
          prefs: prefs,
        ),
      ]) {
        await tester.pumpWidget(page(95, layout));
        expect(tester.getTopLeft(find.byKey(backdrop.key!)).dy, 0);
        expect(tester.getTopLeft(find.byKey(title.key!)).dy, 12 + 95 + 8);
        if (layout is ModernLandscapeLayout && layout.upNext != null) {
          expect(tester.getTopLeft(find.byKey(next.key!)).dy, 12 + 95 + 8);
        }
      }
    }
  });
}
