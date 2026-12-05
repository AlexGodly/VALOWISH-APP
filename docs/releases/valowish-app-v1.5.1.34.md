# VALOWISH 1.5.1.34

Matches website **v34**. Fixes from your 1.5 test notes.

## Riot accounts
- **Windows: the Riot login page stayed black and kept loading.** The embedded browser had no folder it could write to. It now gets one in VALOWISH's own data, so you can sign in inside the app and stay signed in. PCs without Microsoft Edge WebView2 fall back to the browser sign-in
- **Wrong "expired, sign in again" messages are gone.** An old error stayed on screen after you signed in again
- **New Settings → Riot accounts:** every account with its real status ("Signed in · stays signed in", "Signed in for 42m", "Sign in again") and the right action. Reload store lives there now
- The Riot box is gone from the Daily Store: it only appears when something needs you (no account, sign in again, or the store couldn't load)
- The store loads by itself once per store day for a Riot profile
- **Riot data stays true to the account:** on a Riot profile your Locker follows the account and can't be changed by hand. To change it anyway, turn on **Settings → Edit Riot account data**. **Reset to my Riot account** puts the Locker and VP back to exactly what the account has. Wishlist, Priority, favorites, plans and notes can always be edited

## Fixes
- **Priority order snapped back after dragging** (every profile). Fixed, and dragging a row with a mouse no longer throws an error
- **"Limited edition" showed on almost every skin.** Without Riot's full price list, only today's 4 offers counted as "in rotation". Rotation tags and filters now only show once the full list is read (Settings → Riot accounts shows if it couldn't be)
- **Windows: "A fail fast exception occurred" every time you closed the app.** A bug in the embedded browser crashed it on the way out; VALOWISH now ends cleanly. Closing the window is also no longer saved as a crash report
- The hidden browser used to renew the login is no longer used on Windows
- **Shop statistics:** the wishlist-hits tile no longer spills out of its box on phones

## Look
- Icons on the store tabs (Daily Store, Bundles, Accessories, Night Market), the Collection tabs and the rotation chips
- **Player cards:** see the banner, the card and the small icon. **Sprays:** the still and the animated version
- Daily Store offers show the full edition name

## Desktop
- **Skin page:** artwork on the left, details beside it
- **Bundles:** the whole banner is visible, with bigger text and items
- **Accessories** and all cards use the room: the art grows with the card
- **Filters** open as a big window with all weapons and tiers at a glance
- **Shop History:** a small calendar beside the selected day; smaller statistic tiles, bigger rows
- **Gallery** view works with the mouse: drag, arrow buttons or ← →
- **Videos play inside the app on Windows** (Linux still opens them in the browser)

## Downloads
| Platform | File |
|---|---|
| Android | `VALOWISH-1.5.1.34-Android.apk` (or the one for your phone type: arm64-v8a for most phones) |
| Windows | `VALOWISH-1.5.1.34-Windows-x64-Setup.exe` or the portable `.zip` |
| iOS | `VALOWISH-1.5.1.34-iOS-unsigned.ipa` (install with AltStore / Sideloadly) |
| Mac | `VALOWISH-1.5.1.34-macOS.dmg` (unsigned: right-click → Open the first time) |
| Linux | `VALOWISH-1.5.1.34-Linux-x86_64.AppImage` or `.tar.gz` |

*VALOWISH is an unofficial fan project. Not affiliated with Riot Games. Game data from valorant-api.com, prices from Riot and op.gg.*
