# VALOWISH 1.4.0.32

Matches website **v32**.

## Live party detector (new Live tab)
- **Works on your phone alone.** Queue up on your PC and open the Live tab: no PC app needed
- **Agent select:** your team with each player's agent (hovering or locked), rank and account level
- **In game:** both teams, with ranks, levels and parties
- **Your party is exact**, read from Riot's party service
- **Other parties are estimated** from the players' recent games: teammates who were in the same party in their latest games together are grouped as a duo, trio, 4-stack or 5-stack, with how many of those games they were partied in
- **After the match:** tap **Exact parties** to see Riot's real parties for that game
- Players who hide their name in VALORANT stay hidden: VALOWISH shows their agent instead
- Checks every few seconds while the tab is open and stops when you leave it or put the app in the background

## Fixes
- **Riot sign-in on Windows, Linux and the web did nothing.** Signing in from the profile menu lost track of the window that started it, so the login was never finished. Sign-in now runs from the app itself
- **New sign-in window:** a **Paste & sign in** button reads the address straight from your clipboard, shows "Signing in…" while it works and explains any problem right in the window
- Riot's page after signing in says **404 Page not found**. That's expected, and the window now says so: the login is in the address
- Addresses from any playvalorant.com language page (like `/ar-ae/opt_in/`) are accepted, even with line breaks from copying
- Riot requests now give up after 25 seconds with a clear message instead of waiting forever

## Downloads
| Platform | File |
|---|---|
| Android | `VALOWISH-1.4.0.32-Android.apk` (or the one for your phone type: arm64-v8a for most phones) |
| Windows | `VALOWISH-1.4.0.32-Windows-x64-Setup.exe` or the portable `.zip` |
| iOS | `VALOWISH-1.4.0.32-iOS-unsigned.ipa` (install with AltStore / Sideloadly) |
| Mac | `VALOWISH-1.4.0.32-macOS.dmg` (unsigned: right-click → Open the first time) |
| Linux | `VALOWISH-1.4.0.32-Linux-x86_64.AppImage` or `.tar.gz` |

*VALOWISH is an unofficial fan project. Not affiliated with Riot Games. Game data from valorant-api.com.*
