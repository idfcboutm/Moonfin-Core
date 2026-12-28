# Tasterr sign-in on native clients

The Tasterr server needs the Moonfin session exchange and Jellyfin sign-in
enabled. Link any existing Tasterr account to the correct Jellyfin user first.
The exchange cannot identify a Seerr-only account by name.

Build with both base URLs, including any base path. Use the same Jellyfin
address saved in Moonfin. Example for the Android TV emulator:

```powershell
flutter run --flavor mobile -d emulator-5554 --dart-define=TASTERR_URL=https://taste.example.org --dart-define=TASTERR_JELLYFIN_URL=https://media.example.org
```

Changing the defines needs a new build. Omit them to disable the integration.
Only point Tasterr at a trusted HTTPS service. It receives a live user token
for the configured Jellyfin server. Never include a password or key in either
URL. Moonfin does not follow redirects on the exchange.

Check Settings → Integrations → Seerr for the Tasterr connection status.
Profile selection and startup start a fresh sign-in in the background. The
cookie stays in memory. Switching or signing out drops it immediately and
attempts server logout. A failed exchange leaves Jellyfin usable. Select the
profile again to retry. This does not sign in an external browser.

## Combined Home

Use Settings → Appearance → Home → Rows (German “Reihen verwalten”).
The source appears under the row title here. On TV, enable Arrange Rows,
use Left and Right to move the focused row and press Select to toggle it.
Turn Arrange Rows off to open individual style settings. On touch devices
drag a row to move it. Disabled rows keep their position. Reset restores
the default order while retaining each switch. The history button restores
the local layout and row styles from before the migration.

The first read for a server and user creates `home_sections_v2` and local
backups of the previous layout and row styles. It leaves the old Home key
and Discover settings intact. Explicit Home selections take precedence.
The old all-off Seerr defaults allow the initial layout to use Discover's
visibility choices. The two new Recently Added slots inherit the previous
row style. Each recommendation group has a stable key, even if its seed
changes. A slider first seen later goes at the end.

Home uses the existing profile fields `homeSections` and `homeRowTypes`.
Appearance presets save hashed row identifiers, order, visibility and
styles. They contain no feed responses, session cookies or seed titles.
Discover keeps its own order. Hiding its navigation button leaves Home
active. Disabling the Seerr integration hides these rows.

On Home, a unique library match with the right media type and TMDB id
opens the native library item. A conflicting Jellyfin id or an ambiguous
match keeps the Seerr detail route. Requests with no TMDB id can use an
IMDb id. Records without either id are omitted to avoid opening a different
title by its internal Seerr database id.

### TV checks

1. Use a test profile on an Android TV emulator. For an existing debug
   session with both defines, press `R` once for a hot restart to recreate
   the profile services. Use the command above when changing defines.
2. While Home is loading, move to a library card. Check the focus when
   late rows arrive above it. Check newly visible posters before focusing
   them, including a landscape row. Leave the image cache in place.
3. Check one playable movie, one partial series and one pending request.
   Return from each detail page. Hide the Seerr navigation button and
   check that Home still loads discovery rows.
4. Move and disable a recommendation, save a theme, change the layout and
   restore the theme. Re-enable the row and verify its original slot.
   Switch profiles during loading. Check another device on the same test
   account after syncing, including disabled rows and individual styles.
5. On a test server, check each optional service offline separately.
   Confirm that the library stays usable and empty rows disappear.

## Seerr Discover

Use Settings → Integrations → Seerr to order or disable the six Tasterr
entries. Existing layouts get the new entries at the end. Resetting the
row picker restores the interleaved defaults and discards custom ordering.
The two seed options share one upstream rail. Only the variant returned by
Tasterr appears. No qualifying history can mean no personalized rows.

The native client reads `/api/v1/home` and the first page of `/api/v1/rails`
for the active profile. It caches the feeds in memory for five minutes and
checks availability in batches of up to 100 unique media-type/TMDB-ID pairs.
Unknown availability hides the card. Opening a card uses normal Seerr details
and permissions. Signing out or changing profile clears the cache.

Use the matching Tasterr fork with native discovery support for the
`catalog_language` override and adult and blocklist flags. Older servers
may ignore the locale and omit these filters. Do not rely on client filters
for access control. Profile sync sends the complete layout in
`seerrRows.moonfinLayout` alongside the legacy enabled Seerr row order.
Servers that drop extension fields keep Tasterr layout changes local.

To verify on TV, open Discover, move down while recommendations load,
open a movie and a series, then return to the same cards. Toggle, move and
re-enable a row. Switch to a different profile and check that no cards from
the previous feed remain. With Tasterr disabled, regular Seerr rows and
requests should still work.
