import '../data/models/aggregated_library.dart';

/// Servers do not agree on how to spell the collection type, so it is
/// lowercased before it is compared.
bool isLiveTvLibrary(AggregatedLibrary library) =>
    library.collectionType.toLowerCase() == 'livetv';

String navigationLibraryKey(AggregatedLibrary library) =>
    '${Uri.encodeComponent(library.serverId)}:${Uri.encodeComponent(library.id)}';

Set<String> hiddenLibraryKeys(String value) =>
    value.split(',').where((key) => key.isNotEmpty).toSet();

/// The guide has a button of its own, so the library list drops Live TV rather
/// than offering a second way to the same screen.
///
/// [hideLiveTv] drops it with no button standing in for it, for Kids Mode,
/// where the guide is off limits and the tile would be the way in.
List<AggregatedLibrary> librariesForNav(
  List<AggregatedLibrary> libraries,
  bool hasLiveTvButton, {
  bool hideLiveTv = false,
  String hidden = '',
}) {
  final skipGuide = hasLiveTvButton || hideLiveTv;
  if (!skipGuide && hidden.isEmpty) return libraries;
  final excluded = hiddenLibraryKeys(hidden);
  return [
    for (final lib in libraries)
      if (!(skipGuide && isLiveTvLibrary(lib)) &&
          !excluded.contains(navigationLibraryKey(lib)))
        lib,
  ];
}
