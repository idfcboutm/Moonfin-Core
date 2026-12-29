import '../models/media_category.dart';
import '../repositories/seerr_repository.dart';

/// Resolve each change from the original tile. Going back to Series on a
/// network must restore its network filter, not a provider with the same logo.
class CategoryMedia {
  const CategoryMedia(this.source);
  final MediaCategory source;

  Future<MediaCategory?> resolve(String type, {SeerrRepository? seerr}) async {
    if (type == source.mediaType) return source;
    if (type != 'movie' && type != 'tv') return null;
    if (source.brand != null) return source.withBrandMedia(type);
    final tv = type == 'tv';
    if (source.local) {
      return MediaCategory.library(
        name: source.name,
        genreId: source.kind == CategoryKind.libraryGenre ? source.id : null,
        includeType: tv ? 'Series' : 'Movie',
        parentId: source.parentId,
        serverId: source.serverId,
      );
    }
    var kind = source.kind;
    var id = source.id;
    var name = source.name;
    switch (kind) {
      case CategoryKind.genre:
        // TMDB groups some movie genres together on the TV side. Prefer a
        // shared id, then a confirmed counterpart in the destination list.
        final genres = tv
            ? await seerr!.getGenreSliderTv()
            : await seerr!.getGenreSliderMovies();
        final candidates = switch (id) {
          '28' || '12' => [10759],
          '10759' => [28, 12],
          '878' || '14' => [10765],
          '10765' => [878, 14],
          '10752' => [10768],
          '10768' => [10752],
          _ => const <int>[],
        };
        final genre = [
          for (final candidate in [int.parse(id), ...candidates])
            for (final g in genres)
              if (g.id == candidate) g,
        ].firstOrNull;
        if (genre == null) return null;
        id = '${genre.id}';
        name = genre.name;
      case CategoryKind.network || CategoryKind.studio:
        // Disney+ has distinct, stable network and watch-provider IDs.
        // The catalogue and grid apply the viewer's region to every query.
        // Do not depend on a translated name or a complete provider listing.
        if (kind == CategoryKind.network && id == '2739') {
          kind = CategoryKind.provider;
          id = '337';
          name = 'Disney+';
          break;
        }
        // Network and production-company ids are unrelated to provider ids.
        // Match a named streaming service from this region, never the number
        // of a network (or a broad, unfiltered discover request).
        final region = await seerr!.streamingRegion();
        if (!RegExp(r'^[A-Z]{2}$').hasMatch(region)) return null;
        final providers = await seerr.watchProviders(tv: tv, region: region);
        final brand = _brand(name);
        final matches = providers.where((p) => _brand(p.name) == brand);
        if (brand.isEmpty || matches.length != 1) return null;
        final provider = matches.single;
        kind = CategoryKind.provider;
        id = '${provider.id}';
        name = provider.name;
      case CategoryKind.provider || CategoryKind.keyword:
        break;
      case CategoryKind.libraryGenre || CategoryKind.libraryStudio:
        throw StateError('Expected a Seerr category');
    }
    return MediaCategory.seerr({
      'filterType': kind.name,
      'filterId': id,
      'filterName': name,
      'mediaType': type,
    }, logo: source.logo);
  }

  static String _brand(String name) {
    final key = name
        .toLowerCase()
        .replaceAll(RegExp(r'[\s.-]+'), '')
        .replaceFirst(RegExp(r'plus$'), '+');
    return switch (key) {
      'amazonprimevideo' => 'primevideo',
      'appletv+' => 'appletv',
      'hbo' || 'hbomax' => 'hbomax',
      'disney' => 'disney+',
      'paramount' => 'paramount+',
      _ => key,
    };
  }
}
