import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/models/aggregated_library.dart';
import 'package:moonfin/l10n/app_localizations_de.dart';
import 'package:moonfin/ui/widgets/nav_styles/atlas_panel.dart';
import 'package:moonfin/util/live_tv_library.dart';

void main() {
  const first = AggregatedLibrary(
    id: 'a,b',
    serverId: 'one',
    name: 'Movies',
    collectionType: 'movies',
  );
  const second = AggregatedLibrary(
    id: 'a,b',
    serverId: 'two',
    name: 'Movies',
    collectionType: 'movies',
  );
  const guide = AggregatedLibrary(
    id: 'guide',
    serverId: 'one',
    name: 'Live',
    collectionType: 'LiveTV',
  );

  test('navigation hides server-specific IDs without changing the source', () {
    final libraries = [first, second, guide];
    final hidden = navigationLibraryKey(first);
    expect(hiddenLibraryKeys(hidden), {hidden});
    expect(librariesForNav(libraries, false, hidden: hidden), [second, guide]);
    expect(librariesForNav(libraries, true, hidden: hidden), [second]);
    expect(librariesForNav(libraries, false, hideLiveTv: true), [first, second]);
    expect(librariesForNav(libraries, false), [first, second, guide]);
  });

  test('Atlas keeps edit accessible even with every library hidden', () async {
    var opened = false;
    final spec = atlasLibrariesSpec(
      AppLocalizationsDe(),
      librariesForNav([first], false, hidden: navigationLibraryKey(first)),
      onEdit: () => opened = true,
    );
    expect((await spec.load!()).cards, isEmpty);
    expect(spec.links.single.label, 'Bibliotheken bearbeiten');
    spec.links.single.onEdit!();
    expect(opened, isTrue);
  });
}
