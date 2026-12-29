/// TMDB namespaces are deliberately separate. A network narrows a TV
/// query, it never establishes availability. A curated series list further
/// narrows networks which publish several different franchises.
enum CategoryBrand {
  disney('Disney', studio: 2, network: 54),
  pixar('Pixar', studio: 3, network: 2739, series: {114502, 255868}),
  marvel(
    'Marvel',
    studio: 420,
    network: 2739,
    series: {85271, 84958, 88396, 88329, 92749, 91363, 138501, 202555},
  ),
  starWars(
    'Star Wars',
    studio: 1,
    collection: 10,
    network: 2739,
    series: {82856, 83867, 114461, 92830, 105971, 202879, 114478},
  ),
  nationalGeographic(
    'National Geographic',
    company: 'National Geographic Documentary Films',
    network: 43,
  ),
  century('20th Century Studios', studio: 127928),
  searchlight('Searchlight Pictures', company: 'Searchlight Pictures'),
  hulu('Hulu', network: 453),
  hbo('HBO', network: 49),
  warner('Warner Bros. Pictures', studio: 174),
  dc('DC', studio: 9993),
  cartoon('Cartoon Network', network: 56),
  discovery('Discovery', network: 64),
  paramount('Paramount Pictures', studio: 4),
  nickelodeon('Nickelodeon', network: 13),
  mtv('MTV', network: 33),
  showtime('Showtime', network: 67),
  amazonMgm('Amazon MGM Studios', studio: 20580),
  mgm('MGM', studio: 21),
  netflixAnimation('Netflix Animation', company: 'Netflix Animation'),
  apple('Apple Studios', studio: 194232);

  const CategoryBrand(
    this.label, {
    this.studio,
    this.company,
    this.network,
    this.collection,
    this.series,
  });
  final String label;
  final int? studio, network, collection;

  /// Resolve an unambiguous exact company name to its TMDB ID via Seerr.
  final String? company;
  final Set<int>? series;
  String get rowKey => 'brand_$name';

  bool supports(bool tv) =>
      tv ? network != null : studio != null || company != null;

  static List<CategoryBrand> forProvider(String id) => switch (id) {
    '337' => const [
      disney,
      pixar,
      marvel,
      starWars,
      nationalGeographic,
      century,
      searchlight,
      hulu,
    ],
    '1899' => const [hbo, warner, dc, cartoon, discovery],
    '531' ||
    '2303' ||
    '2304' ||
    '2616' => const [paramount, nickelodeon, mtv, showtime],
    '9' || '119' || '2100' => const [amazonMgm, mgm],
    '8' || '1796' => const [netflixAnimation],
    '350' => const [apple],
    _ => const [],
  };
}
