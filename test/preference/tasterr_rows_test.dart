import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/seerr_row_config.dart';

void main() {
  test('discover defaults are unique and match the requested order', () {
    final types = SeerrRowConfig.defaults().map((c) => c.type).toList();
    expect(types.toSet(), SeerrRowType.values.toSet());
    expect(types.length, SeerrRowType.values.length);
    expect(types.take(11), [
      SeerrRowType.shortcuts,
      SeerrRowType.tasterrRecommended,
      SeerrRowType.trending,
      SeerrRowType.tasterrWatched,
      SeerrRowType.popularMovies,
      SeerrRowType.popularSeries,
      SeerrRowType.tasterrUnexpected,
      SeerrRowType.tasterrMovies,
      SeerrRowType.tasterrTv,
      SeerrRowType.movieGenres,
      SeerrRowType.seriesGenres,
    ]);
  });

  test('saved order and disabled slots survive upgrades and sync', () {
    final rows = SeerrRowConfig.fromJsonString(
      '[{"type":"popular_series","order":0},{"type":"trending","enabled":false,"order":1}]',
    );
    expect(rows.first.type, SeerrRowType.popularSeries);
    expect(rows[1].enabled, isFalse);
    final index = rows.indexWhere((r) => r.type.isTasterr);
    rows[index] = rows[index].copyWith(enabled: false);
    final data = {
      'moonfinLayout': rows.map((r) => r.toJson()).toList(),
      'rowOrder': rows
          .where((r) => !r.type.isTasterr && r.enabled)
          .map((r) => r.type.serializedName)
          .toList(),
    };
    final synced = SeerrRowConfig.mergeSync(SeerrRowConfig.defaults(), data);
    expect(
      SeerrRowConfig.toJsonString(synced),
      SeerrRowConfig.toJsonString(rows),
    );
    data.remove('moonfinLayout');
    expect(SeerrRowConfig.mergeSync(synced, data)[index].enabled, isFalse);
  });
}
