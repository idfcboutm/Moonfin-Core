import '../../l10n/app_localizations.dart';
import '../../preference/home_rows.dart';

/// The fork's combined Home labels use German and an English fallback.
extension CategoryLabels on AppLocalizations {
  String categoryText(String de, String en) =>
      localeName.startsWith('de') ? de : en;
  String get streamingProviders =>
      categoryText('Streaming-Anbieter', 'Streaming providers');
  String brandEmpty(String name, bool tv) => tv
      ? categoryText(
          'Keine passenden Serien für $name in dieser Region.',
          'No matching series for $name in this region.',
        )
      : categoryText(
          'Keine passenden Filme für $name in dieser Region.',
          'No matching movies for $name in this region.',
        );
  String get brandWorlds => categoryText('Markenwelten', 'Brands');
  String get categoryViews =>
      categoryText('Kategorieansichten', 'Category views');
  String get categorySummary => categoryText(
    'Studios, Netzwerke, Streaming-Anbieter und Genres',
    'Studios, networks, streaming providers and genres',
  );
  String get allCategoryItems => categoryText('Alle anzeigen', 'See all');
  String railTitle(CategoryRail rail, [String? qualifier]) => switch (rail) {
    CategoryRail.recommended => categoryText(
      'Für dich empfohlen',
      'Recommended for you',
    ),
    CategoryRail.resume => continueWatching,
    CategoryRail.library => categoryText(
      'In deiner Mediathek',
      'In your library',
    ),
    CategoryRail.popular => categoryText('Aktuell beliebt', 'Popular now'),
    CategoryRail.added => recentlyAdded,
    CategoryRail.recent => categoryText('Neuerscheinungen', 'New releases'),
    CategoryRail.rated => categoryText('Am besten bewertet', 'Top rated'),
    CategoryRail.upcoming => categoryText('Demnächst', 'Coming soon'),
    CategoryRail.similar =>
      qualifier == null
          ? categoryText('Ähnliche Titel', 'Similar titles')
          : categoryText('Ähnlich wie „$qualifier“', 'More like “$qualifier”'),
    CategoryRail.favorites => favorites,
    CategoryRail.unseen => unwatched,
    CategoryRail.requested => seerrRequestedStatus,
    CategoryRail.watchlist => watchlist,
    CategoryRail.classics => categoryText('Klassiker', 'Classics'),
    CategoryRail.relatedGenre =>
      qualifier ?? categoryText('Passendes Genre', 'Related genre'),
  };
}
