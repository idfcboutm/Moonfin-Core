# Tasterr sign-in on native clients

The Tasterr server needs the Moonfin session exchange and Jellyfin sign-in
enabled. Link any existing Tasterr account to the correct Jellyfin user first.
The exchange cannot identify a Seerr-only account by name.

Build with both base URLs, including any base path. Use the same Jellyfin
address saved in Moonfin. Example for the Android TV emulator:

```powershell
flutter run -d emulator-5554 --dart-define=TASTERR_URL=https://taste.example.org --dart-define=TASTERR_JELLYFIN_URL=https://media.example.org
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
