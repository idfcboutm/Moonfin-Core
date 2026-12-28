/// Keep localized terms separate so a mention in help never beats a title.
class SettingsSearchTerms {
  SettingsSearchTerms({
    required String title,
    List<String> aliases = const [],
    List<String> path = const [],
    String description = '',
  }) : title = normalize(title),
       aliases = normalize(aliases.join(' ')),
       path = normalize(path.join(' ')),
       description = normalize(description);

  final String title;
  final String aliases;
  final String path;
  final String description;

  static final _spaces = RegExp(r'[\s_./:–-]+');
  static String normalize(String text) => text
      .toLowerCase()
      .replaceAll('ä', 'ae')
      .replaceAll('ö', 'oe')
      .replaceAll('ü', 'ue')
      .replaceAll('ß', 'ss')
      .replaceAll(_spaces, ' ')
      .trim();

  int? score(String query, List<String> words) {
    if (title == query) return 0;
    if (title.startsWith(query)) return 1;
    if (title.contains(query)) return 2;
    var worst = 2;
    for (final word in words) {
      if (title.contains(word)) continue;
      if (aliases.startsWith(word) || aliases.contains(' $word')) {
        if (worst < 3) worst = 3;
      } else if (path.contains(word)) {
        if (worst < 4) worst = 4;
      } else if (description.contains(word)) {
        worst = 5;
      } else {
        return null;
      }
    }
    return worst;
  }
}

/// Stable buckets preserve source order and avoid discarding long categories.
List<T> rankedSettings<T>(
  List<T> entries,
  SettingsSearchTerms Function(T) terms,
  String query,
) {
  final q = SettingsSearchTerms.normalize(query);
  if (q.isEmpty) return const [];
  final words = q.split(' ');
  final buckets = List.generate(6, (_) => <T>[]);
  for (final entry in entries) {
    final rank = terms(entry).score(q, words);
    if (rank != null) buckets[rank].add(entry);
  }
  return [for (final bucket in buckets) ...bucket];
}
