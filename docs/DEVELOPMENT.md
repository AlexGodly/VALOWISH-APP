# Development notes

## Releases
Every change ends in a release. Pushing to `main` runs `release.yml`, which builds all five platforms and publishes a **stable** GitHub Release with: the Android APKs (universal + per ABI), the Windows installer + portable zip, the unsigned iOS `.ipa`, the Mac `.dmg` + `.zip` (ad-hoc signed) and the Linux AppImage + `.tar.gz`.

Push to a branch first: `ci.yml` runs the analyzer, the tests and all five builds.

## Versions
`MAJOR.FEATURE.FIX.WEBSITE`
- **MAJOR** — a big update (several changes at once)
- **FEATURE** — one feature or area
- **FIX** — a bug fix or a very small change
- **WEBSITE** — the VALOWISH website version (repo `AlexGodly/VALOWISH`) the app matches

Raising a number resets the ones after it to 0, except WEBSITE. Stores only take three numbers, so `pubspec.yaml` has `MAJOR.FEATURE.FIX+BUILD`, where BUILD goes up by one every release so each one installs over the last.

Each release bumps the version in:
1. `pubspec.yaml`
2. `kAppVersionLabel` and `kWebsiteVersion` in `lib/src/config.dart`
3. `APP_VERSION`, `TAG` (`valowish-app-v<label>`) and `app_version` in `.github/workflows/release.yml`
4. `docs/releases/valowish-app-v<label>.md` (the release notes)

`python tool/release_guard.py` checks all of these.

## Website parity
- The app reads and writes the website's `valowish_data` row (Supabase) with the same data shape. Fields the app doesn't use are kept untouched.
- Cloud writes use optimistic locking on `updated_at`, the website's three-way merge (`lib/src/data/merge.dart`) and the same large-removal safety check.
- The decision engine is a port of the website's `assets/engine.js`. After changing the website engine, copy it to `tool/website_reference/engine.js`, run `node tool/website_reference/make_engine_golden.js` and make `test/engine_golden_test.dart` pass.

## Android signing
Set the repository secrets `ANDROID_KEYSTORE_BASE64` and `ANDROID_KEYSTORE_PASSWORD` (key alias `valowish`) so every APK installs over the previous one. Without them CI signs with a temporary debug key.
