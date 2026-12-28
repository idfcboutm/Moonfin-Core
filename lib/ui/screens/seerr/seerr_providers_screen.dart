import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin_design/moonfin_design.dart';

import '../../../data/repositories/seerr_repository.dart';
import '../../../data/services/plugin_sync_service.dart';
import '../../../data/services/seerr/seerr_api_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../preference/user_preferences.dart';
import '../../navigation/destinations.dart';
import '../../util/category_labels.dart';
import '../../widgets/offline_aware_image.dart';
import '../../widgets/seerr/seerr_image_urls.dart';

/// Providers are scoped to a region and medium. A network logo with the
/// same name is never used as a fallback for a missing provider.
class SeerrProvidersScreen extends StatefulWidget {
  const SeerrProvidersScreen({super.key});
  @override
  State<SeerrProvidersScreen> createState() => _SeerrProvidersScreenState();
}

class _SeerrProvidersScreenState extends State<SeerrProvidersScreen> {
  final prefs = GetIt.I<UserPreferences>();
  late final scope = prefs.activeProfileScopeSuffix();
  final _pages = <bool, Future<List<SeerrWatchProvider>>>{};
  bool _tv = false;
  Future<String>? _region;

  Future<List<SeerrWatchProvider>> _load(bool tv) async {
    final repo = await GetIt.I.getAsync<SeerrRepository>();
    await repo.ensureInitialized();
    final region = await (_region ??= repo.streamingRegion());
    if (!mounted ||
        scope != prefs.activeProfileScopeSuffix() ||
        !RegExp(r'^[A-Z]{2}$').hasMatch(region)) {
      return [];
    }
    return repo.watchProviders(tv: tv, region: region);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppColorScheme.background,
      appBar: AppBar(title: Text(l.streamingProviders)),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: prefs,
          builder: (context, _) {
            if (prefs.get(UserPreferences.kidsModeEnabled) ||
                scope != prefs.activeProfileScopeSuffix() ||
                !GetIt.I<PluginSyncService>().seerrAvailable) {
              return Center(child: Text(l.noResults));
            }
            return Column(
              children: [
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: false, label: Text(l.movies)),
                    ButtonSegment(value: true, label: Text(l.series)),
                  ],
                  selected: {_tv},
                  onSelectionChanged: (v) => setState(() => _tv = v.single),
                ),
                Expanded(
                  child: FutureBuilder<List<SeerrWatchProvider>>(
                    key: ValueKey(_tv),
                    future: _pages.putIfAbsent(_tv, () => _load(_tv)),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(
                          child: FilledButton(
                            onPressed: () => setState(() {
                              _pages.remove(_tv);
                              _region = null;
                            }),
                            child: Text(l.retry),
                          ),
                        );
                      }
                      final providers = snapshot.data;
                      if (providers == null) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (providers.isEmpty) {
                        return Center(child: Text(l.noResults));
                      }
                      return GridView.builder(
                        key: PageStorageKey(_tv),
                        padding: const EdgeInsets.all(20),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 190,
                              mainAxisExtent: 134,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                            ),
                        itemCount: providers.length,
                        itemBuilder: (context, index) {
                          final provider = providers[index];
                          final logo = provider.logoPath == null
                              ? null
                              : '$seerrLogoBase${provider.logoPath}';
                          const fallback = Icon(
                            Icons.live_tv_rounded,
                            size: 40,
                          );
                          return FilledButton.tonal(
                            autofocus: index == 0,
                            style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: AppRadius.circular(14),
                              ),
                              padding: const EdgeInsets.all(8),
                            ),
                            onPressed: () => context.push(
                              Destinations.seerrBrowseWith(
                                filterId: '${provider.id}',
                                filterName: provider.name,
                                mediaType: _tv ? 'tv' : 'movie',
                                filterType: 'provider',
                              ),
                              extra: logo,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox.square(
                                  dimension: 60,
                                  child: logo == null
                                      ? fallback
                                      : ClipRRect(
                                          borderRadius: AppRadius.circular(12),
                                          child: OfflineAwareImage(
                                            imageUrl: logo,
                                            fit: BoxFit.cover,
                                            errorWidget: (_, _, _) => fallback,
                                          ),
                                        ),
                                ),
                                const SizedBox(height: 8),
                                Flexible(
                                  child: Text(
                                    provider.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
