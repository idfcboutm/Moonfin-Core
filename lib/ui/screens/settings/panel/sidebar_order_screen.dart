part of '../settings_side_panel.dart';

class _SidebarOrderScreen extends StatelessWidget {
  const _SidebarOrderScreen();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ButtonLayoutEntry item(String id, String label, IconData icon) =>
        ButtonLayoutEntry(id: id, title: label, icon: icon, canHide: false);
    return Scaffold(
      appBar: buildSettingsAppBar(context, Text(l.sidebarOrder)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(l.sidebarOrderHint),
          ),
          ButtonLayoutList.orderOnly(
            orderOnly: UserPreferences.tvSidebarOrder,
            entries: [
              item('search', l.search, Icons.search),
              item('home', l.home, Icons.home),
              item('shuffle', l.shufflePickSurprise, Icons.shuffle),
              item('genres', l.genres, Icons.category),
              item('favorites', l.favorites, Icons.favorite),
              item('livetv', l.liveTv, Icons.live_tv),
              item('syncplay', l.watchParties, Icons.groups),
              item('seerr', 'Seerr', Icons.movie),
              item('calendar', l.calendar, Icons.calendar_month),
              item('libraries', l.libraries, Icons.video_library),
              item('friends', l.friends, Icons.people),
              item('server-messages', l.serverMessages, Icons.info_outline),
              item('settings', l.settings, Icons.settings),
            ],
          ),
        ],
      ),
    );
  }
}
