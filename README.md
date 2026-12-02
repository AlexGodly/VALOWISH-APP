# VALOWISH app

The VALOWISH app for **Android, iOS, Windows, Mac and Linux** — a native Flutter version of the [VALOWISH website](https://alexgodly.github.io/VALOWISH/): VALORANT cosmetics wishlist, collection, priority, daily store decisions and VP planning.

**Download:** [latest release](https://github.com/AlexGodly/valowish-app/releases/latest)

## Features
- **Daily Store** — log your offers and get a BUY NOW / HIGH PRIORITY / CONSIDER / SAVE VP / SKIP call for each, with the reasons; simulate a purchase before you make it
- **Collection** — Wishlist, Locker, Favorites, Priority and the full skin catalog
- **Plan** — how far your VP goes down your list
- **Profile** — stats, purchase history with undo, and cloud sync with your website account

The store decision engine (`lib/src/engine/engine.dart`) is a port of the website's `assets/engine.js` and is tested against fixtures generated from the website's own engine, so both always agree.

## Versions
`MAJOR.FEATURE.FIX.WEBSITE` — the last number is the website version the app matches (1.0.0.32 = website v32). See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Build
Platform folders are generated in CI (`flutter create` + `tool/prepare_platforms.py`). Locally:

```sh
flutter create --platforms=android --org com.alexgodly --project-name valowish .
python tool/prepare_platforms.py android
flutter run
```

---
By Alex Godly. VALOWISH is an unofficial fan project and is not affiliated with or endorsed by Riot Games. Game data from valorant-api.com.
