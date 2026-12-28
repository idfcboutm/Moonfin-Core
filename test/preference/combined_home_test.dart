import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/preference/home_rows.dart';
import 'package:moonfin/preference/home_section_config.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('one stable slot per discovery group, interleaved with libraries', () {
    final rows = HomeSectionConfig.defaults();
    expect(rows.map((r) => r.stableId).toSet().length, rows.length);
    expect(
      rows.map((r) => r.type.seerrRowType).nonNulls.toSet(),
      SeerrRowType.values.toSet(),
    );
    expect(rows.take(17).map((r) => r.type), [
      HomeSectionType.resume,
      HomeSectionType.tasterrRecommended,
      HomeSectionType.latestMovies,
      HomeSectionType.seerrTrending,
      HomeSectionType.tasterrWatched,
      HomeSectionType.latestSeries,
      HomeSectionType.seerrPopularMovies,
      HomeSectionType.tasterrUnexpected,
      HomeSectionType.seerrPopularSeries,
      HomeSectionType.tasterrMovies,
      HomeSectionType.seerrMovieGenres,
      HomeSectionType.tasterrTv,
      HomeSectionType.seerrSeriesGenres,
      HomeSectionType.tasterrSimilar,
      HomeSectionType.seerrStudios,
      HomeSectionType.seerrNetworks,
      HomeSectionType.seerrShortcuts,
    ]);
    final hidden = rows[1] = rows[1].copyWith(enabled: false);
    final synced = HomeSectionConfig.mergeLegacy(rows, [rows[3], rows[0]]);
    expect(synced[1].stableId, hidden.stableId);
    expect(synced[1].enabled, isFalse);
    expect(synced[1].order, 1);
  });

  test('scoped migration runs once, restores original and never edits Discover', () async {
    const old =
        '[{"type":"nextup","order":0},{"type":"resume","order":1,"enabled":false}]';
    const discover = '[{"type":"tasterr_watched","enabled":false}]';
    SharedPreferences.setMockInitialValues({
      'pref_last_server_id': 'a',
      'pref_last_user_id': 'one',
      'home_sections_config_a_one': old,
      'pref_home_rows_a_one': const HomeRowsSettings(
        allType: HomeRowKind.modern,
        allDetails: true,
        rows: {'builtin:latestmedia': HomeRowEntry(type: HomeRowKind.classic)},
      ).encode(),
      'seerr_rows_config_one': discover,
      'seerr_home_rows_config_one': '[{"type":"trending","enabled":false}]',
    });
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    final rows = prefs.homeSectionsConfig.toList();
    expect(rows[0].enabled, isFalse);
    expect(prefs.homeRowsSettings.kindFor(rows[2]), HomeRowKind.classic);
    expect(prefs.homeRowsSettings.kindFor(rows[5]), HomeRowKind.classic);
    await prefs.setHomeRows(
      prefs.homeRowsSettings.withRow(rows[2], const HomeRowEntry()),
    );
    expect(rows[3].enabled, isFalse);
    expect(rows[4].enabled, isFalse);
    rows.insert(0, rows.removeAt(4));
    await prefs.setHomeSectionsConfig(HomeSectionConfig.numbered(rows));
    await store.setString('pref_last_server_id', 'b');
    expect(prefs.homeSectionsConfig.first.enabled, isTrue);
    expect(prefs.homeSectionsConfig[3].enabled, isTrue);
    expect(prefs.homeSectionsConfig[4].enabled, isTrue);
    await store.setString('pref_last_server_id', 'a');
    final restarted = UserPreferences(store);
    expect(
      restarted.homeSectionsConfig.first.type,
      HomeSectionType.tasterrWatched,
    );
    expect(restarted.homeSectionsConfig.first.enabled, isFalse);
    expect(restarted.homeRowsSettings.kindFor(rows[3]), HomeRowKind.modern);
    await restarted.restoreHome();
    expect(restarted.homeSectionsConfig.first.type, HomeSectionType.nextUp);
    expect(restarted.homeRowsSettings.kindFor(rows[3]), HomeRowKind.classic);
    expect(restarted.homeSectionsConfig[1].enabled, isFalse);
    expect(store.getString('home_sections_config_a_one'), old);
    expect(store.getString('seerr_rows_config_one'), discover);
  });
}
