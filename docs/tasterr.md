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
