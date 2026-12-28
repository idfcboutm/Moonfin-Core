part of '../settings_side_panel.dart';

Future<void> openNavigationLibraries(BuildContext context) =>
    SettingsPanel.open(context, const _NavigationLibrariesScreen());

class _NavigationLibrariesScreen extends StatefulWidget {
  const _NavigationLibrariesScreen();

  @override
  State<_NavigationLibrariesScreen> createState() =>
      _NavigationLibrariesScreenState();
}

class _NavigationLibrariesScreenState
    extends State<_NavigationLibrariesScreen> {
  final _prefs = GetIt.instance<UserPreferences>();
  late Future<List<AggregatedLibrary>> _libraries = _load();

  Future<List<AggregatedLibrary>> _load() async {
    if (!_prefs.get(UserPreferences.enableMultiServerLibraries)) {
      return GetIt.instance<UserViewsRepository>().getUserViews();
    }
    final libraries = await GetIt.instance<MultiServerRepository>()
        .getAggregatedLibraries();
    return GetIt.instance<LibraryScopeService>().withoutHiddenLibraries(
      libraries,
    );
  }

  Set<String> get _hidden =>
      hiddenLibraryKeys(_prefs.get(UserPreferences.hiddenNavigationLibraries));

  void _toggle(String key) {
    final hidden = _hidden;
    if (!hidden.remove(key)) hidden.add(key);
    unawaited(
      _prefs.set(UserPreferences.hiddenNavigationLibraries, hidden.join(',')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: buildSettingsAppBar(
        context,
        Text(l10n.navigationLibraryVisibility),
      ),
      body: FutureBuilder<List<AggregatedLibrary>>(
        future: _libraries,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                autofocus: true,
                onPressed: () => setState(() => _libraries = _load()),
                child: Text(l10n.retry),
              ),
            );
          }
          final libraries = snapshot.data;
          if (libraries == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (libraries.isEmpty) {
            return Center(child: Text(l10n.noLibrariesFound));
          }
          return RequestInitialFocus(
            child: ListenableBuilder(
              listenable: _prefs,
              builder: (context, _) {
                final hidden = _hidden;
                return ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(l10n.navigationLibraryHint),
                    ),
                    adaptiveListSection(
                      children: [
                        for (final library in libraries)
                          _tile(
                            library.name,
                            navigationLibraryKey(library),
                            hidden,
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _tile(String name, String key, Set<String> hidden) =>
      _TvSettingsListTile(
        key: ValueKey(key),
        title: Text(name),
        trailing: ExcludeFocus(
          child: Switch.adaptive(
            value: !hidden.contains(key),
            onChanged: (_) => _toggle(key),
          ),
        ),
        onTap: () => _toggle(key),
      );
}
