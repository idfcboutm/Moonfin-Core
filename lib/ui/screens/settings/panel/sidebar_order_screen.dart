part of '../settings_side_panel.dart';

class _SidebarOrderScreen extends StatelessWidget {
  const _SidebarOrderScreen();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final di = GetIt.instance;
    final prefs = di<UserPreferences>();
    final plugins = di<PluginSyncService>();
    final messages = di.isRegistered<ServerMessagesService>()
        ? di<ServerMessagesService>()
        : null;
    ButtonLayoutEntry item(String id, String label, IconData icon) =>
        ButtonLayoutEntry(id: id, title: label, icon: icon, canHide: false);
    return Scaffold(
      appBar: buildSettingsAppBar(context, Text(l.sidebarOrder)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(l.settingsSidebarOrderIntro),
          ),
          ListenableBuilder(
            listenable: Listenable.merge([
              prefs,
              SetupPreviewData.libraries,
              plugins,
              messages,
              if (di.isRegistered<AchievementsService>())
                di<AchievementsService>(),
            ]),
            builder: (context, _) {
              final kids = prefs.get(UserPreferences.kidsModeEnabled);
              final liveTv =
                  !kids &&
                  prefs.get(UserPreferences.showLiveTvButton) &&
                  SetupPreviewData.hasLiveTv;
              return ButtonLayoutList.orderOnly(
                orderOnly: UserPreferences.tvSidebarOrder,
                visibleIds: {
                  'search',
                  'home',
                  if (prefs.get(UserPreferences.showShuffleButton)) 'shuffle',
                  if (prefs.get(UserPreferences.showGenresButton)) 'genres',
                  if (prefs.get(UserPreferences.showFavoritesButton))
                    'favorites',
                  if (liveTv) 'livetv',
                  if (!kids &&
                      prefs.get(UserPreferences.syncPlayEnabled) &&
                      prefs.get(UserPreferences.showSyncPlayButton))
                    'syncplay',
                  if (!kids &&
                      prefs.get(UserPreferences.showSeerrButton) &&
                      plugins.seerrEntryAvailable)
                    'seerr',
                  if (!kids &&
                      prefs.get(UserPreferences.showCalendarButton) &&
                      plugins.calendarAvailable)
                    'calendar',
                  if (!kids &&
                      prefs.get(UserPreferences.showLibrariesInToolbar) &&
                      librariesForNav(
                        SetupPreviewData.libraries.value,
                        liveTv,
                        hidden: prefs.get(
                          UserPreferences.hiddenNavigationLibraries,
                        ),
                      ).isNotEmpty)
                    'libraries',
                  if (FriendsNavSlot.isOffered() &&
                      FriendsNavSlot.isAvailable())
                    'friends',
                  if (prefs.get(UserPreferences.showServerMessagesButton) &&
                      messages?.hasAnything == true)
                    'server-messages',
                  'settings',
                },
                entries: [
                  item('search', l.search, Icons.search),
                  item('home', l.home, Icons.home),
                  item('shuffle', l.shufflePickSurprise, Icons.shuffle),
                  item('genres', l.genres, Icons.category),
                  item('favorites', l.favorites, Icons.favorite),
                  item('livetv', l.liveTv, Icons.live_tv),
                  item('syncplay', l.watchParties, Icons.groups),
                  item(
                    'seerr',
                    di<SeerrPreferences>().labelOrDefault(l.seerr),
                    Icons.movie,
                  ),
                  item('calendar', l.calendar, Icons.calendar_month),
                  item('libraries', l.libraries, Icons.video_library),
                  item('friends', l.friends, Icons.people),
                  item('server-messages', l.serverMessages, Icons.info_outline),
                  item('settings', l.settings, Icons.settings),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
