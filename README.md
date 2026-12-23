<div align="center">

<img src="https://alexgodly.github.io/VALOWISH/assets/valowish-wordmark.svg" alt="VALOWISH" width="420" />

<h3>Your VALORANT store, collection, stats and friends, in one app.</h3>

<p>
  <a href="https://github.com/AlexGodly/VALOWISH-APP/releases/latest"><strong>Download</strong></a>
  &nbsp;·&nbsp;
  <a href="https://alexgodly.github.io/VALOWISH/"><strong>Website</strong></a>
  &nbsp;·&nbsp;
  <a href="https://alexgodly.github.io/VALOWISH/app/"><strong>Web app</strong></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/AlexGodly/VALOWISH-APP/releases"><strong>Release notes</strong></a>
</p>

<p>
  <img alt="Latest release" src="https://img.shields.io/github/v/release/AlexGodly/VALOWISH-APP?style=flat-square&label=release&color=ff4655&labelColor=111820" />
  <img alt="Platforms" src="https://img.shields.io/badge/Android%20·%20iOS%20·%20Windows%20·%20Mac%20·%20Linux%20·%20Web-ff4655?style=flat-square&labelColor=111820" />
  <img alt="Built with Flutter" src="https://img.shields.io/badge/Flutter-ff4655?style=flat-square&logo=flutter&logoColor=white&labelColor=111820" />
</p>

</div>

---

VALOWISH is a companion app for VALORANT. Sign in with your Riot accounts and it shows your real daily store and Night Market, your collection and loadouts, your live matches, your friends and chats, and your stats, on your phone, your computer and in the browser. Your wishlist, lists and settings sync through your VALOWISH account, so every device shows the same thing.

## Download

| Platform | What to get |
|:--|:--|
| **Android** | `VALOWISH-<version>-Android.apk` (or the build for your phone's chip: `arm64-v8a`, `armeabi-v7a`, `x86_64`) |
| **Windows** | `VALOWISH-<version>-Windows-x64-Setup.exe`, or the portable `.zip` |
| **Mac** | `VALOWISH-<version>-macOS.dmg` |
| **Linux** | `VALOWISH-<version>-Linux-x86_64.AppImage`, or the `.tar.gz` |
| **iPhone / iPad** | `VALOWISH-<version>-iOS-unsigned.ipa` (install with a sideloading tool) |
| **Browser** | [alexgodly.github.io/VALOWISH/app](https://alexgodly.github.io/VALOWISH/app/), nothing to install |

Every file is on the [latest release](https://github.com/AlexGodly/VALOWISH-APP/releases/latest). VALOWISH checks for updates itself and, on Android, installs them from inside the app.

## What it does

### Store
- Your **daily store, Night Market, accessories and bundles** for every Riot account, with prices, editions and what's on your wishlist.
- **Store history**: every day you've seen, a calendar, how often a skin came back, and a PDF export with pictures.
- **Alerts** when something you want is in your store, or the Night Market opens.

### Collection and gear
- Every skin, buddy, card, spray, title and flex, **owned or wanted**, with priority lists, tiers and filters (weapons shown as pictures).
- **My Gear**: your real loadout, edited from the app. Skins, levels, variants, buddies, sprays, card and title, presets, a randomizer, and **Random favorite skin** on any gun. Your favorites are the same as in the game.
- **Gear info**: what your collection is worth, by edition, and what you have equipped.

### Live
- Agent select and in-match: every player's **rank, peak, level, party and skins**, hidden names included.
- A **live board** like the Tab screen. Live kills, credits and guns come from the optional [Overwolf add-on](#live-board-add-on).

### Stats
- **Advanced stats** like tracker.gg, worked out from your Riot matches:
  - by mode and act
  - Overview, Performance charts, an Activity calendar
  - Playtime by mode, act and agent
  - Agents, Maps, Weapons, Teammates, Encounters and Matches
- Or connect your public **tracker.gg** profile for its Tracker Score and percentiles.
- **Find a player** by Riot ID.

### Friends
- Riot **friends, chats, requests and Riot Mail**, with notifications from every account on the device, even ones you're not using.
- **Online alerts** for chosen friends.
- **VALOWISH friends** and a public profile page you can share.

### Discord status
- **On PC:** "Playing VALORANT" on your Discord profile with:
  - where you are: lobby, queue, agent select, or the live score
  - the map, mode, your agent or rank, and your party
- **On phones:** works after you link Discord once.
- **On Android:** keeps going while VALOWISH is closed.

## Live board add-on

The add-on is optional and Windows-only. During a match VALORANT keeps kills, credits and guns inside the game. Overwolf can read them, with Riot's approval, and the VALOWISH add-on passes them to the live board on your PC and your phone. It comes with every release as `VALOWISH-<version>-Overwolf-addon.zip`. The steps are on the [website](https://alexgodly.github.io/VALOWISH/#overwolf).

## Privacy

- Your Riot sign-in stays on your device. VALOWISH talks to Riot directly from your device, the way the game does.
- Your VALOWISH account syncs your lists, settings and your recent store days (so the web app can show them). Your stats and chats stay on your devices.
- The app has a "Disable risky features" switch (on by default) that turns off everything that acts in your game for you.

## Building from source

The app is built with Flutter. The platform folders are generated by CI from `tool/prepare_platforms.py`, so the repository stays small.

```sh
flutter create --platforms=android --org com.alexgodly --project-name valowish .
python tool/prepare_platforms.py android
flutter run
```

| Folder | What's inside |
|:--|:--|
| `lib/src/ui` | Screens and widgets |
| `lib/src/riot` | Riot sign-in, store, loadout, chat, live match and match history |
| `lib/src/data` | The catalog, your synced data, stats and caches |
| `lib/src/engine` | The store decision engine, shared with the website and tested against it |
| `lib/src/platform` | Notifications, background work, the Discord status, tray and updates |
| `overwolf/` | The live board add-on |
| `tool/` | Platform setup and release checks |

**Versions** follow `MAJOR.FEATURE.FIX.WEBSITE`: the last number is the [website](https://github.com/AlexGodly/VALOWISH) version the app matches. Pushing to `main` builds every platform and publishes the release. See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

---

<div align="center">
  <sub>
    <strong>Made by Alex Godly.</strong><br />
    VALOWISH is an independent fan project. It isn't endorsed by, affiliated with or sponsored by Riot Games.<br />
    VALORANT and its assets and trademarks belong to Riot Games. Game data from valorant-api.com.
  </sub>
</div>
