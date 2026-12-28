# ANDES-SN Mobile

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Offline-first mobile research app for the ANDES-SN Congressos and CONADs Markdown corpus.

This repository contains the mobile data pipeline, generated corpus packages, Flutter application source, and verification tests. The full-text source corpus lives outside this repository; see [Contributing](#contributing) for how to point the pipeline at your own copy.

## Current status

- **Python pipeline:** implemented and verified.
  - Builds a mobile SQLite FTS5 database from `../corpus_md/catalog.csv` and Markdown files.
  - Produces a versioned `.zip`, `manifest.json`, `*_latest.json`, and `.sha256`.
  - Parity tests match the original index: **143 documents / 33,310 indexed pages** and identical representative search totals/results.
- **Full corpus package:** generated in `data/dist/`.
  - Current build: `2026.c57c8b61ad08`
  - Size: approximately **58.3 MB**
  - Package verification: OK
- **Flutter app:** implemented, analyzed, tested, and compiled for Android in `app/`.
  - Search, filters, snippets, chronological/BM25 sorting, statistics, page reader, Markdown dossier export, demo corpus, `.zip` import, and HTTPS manifest download.
  - Toolchain verified: Flutter 3.50.4, Dart 3.14.4, Android SDK 36.0.0 / platform `android-37.0`, Java from Android Studio, and accepted Android licenses.
  - `flutter analyze`: **No issues found**.
  - `flutter test`: **4 tests passed**, including opening the demo SQLite/FTS5 database and running search, statistics, page read, and dossier export.
  - Android debug build: `app/build/app/outputs/flutter-apk/app-debug.apk` (166 MB).

## Project layout

```text
andes_mobile/
├── app/                      Flutter application source and demo asset
├── data/
│   ├── dist/                 Generated packages, checksums, latest manifest
│   └── work/                 Optional uncompressed SQLite index
├── docs/                     Architecture and package format
├── scripts/                  Demo generator and Flutter bootstrap
├── tests/                    Python unit and legacy-parity tests
├── tooling/
│   ├── andes_pipeline/       Corpus builder, query engine, package verifier
│   └── andes_mobile.py       CLI launcher
├── Makefile
└── README.md
```

## Python pipeline

```bash
cd "/home/luis/Downloads/Andes-SN - Congressos e Conads/andes_mobile"

# Run unit tests and parity checks against ../corpus_md
make test

# Build/update the full mobile corpus package
make package

# Verify the newest package
make verify

# Regenerate the small synthetic demo corpus bundled in the app
make demo
```

The build reads the source corpus from `../corpus_md` by default. Point it at your own copy with `CORPUS_DIR`:

```bash
make package CORPUS_DIR=/path/to/corpus_md
```


Generated files:

- `data/dist/andes_corpus_<version>.zip`
- `data/dist/andes_corpus_<version>.zip.sha256`
- `data/dist/andes_corpus_latest.json`
- `data/work/corpus_index.sqlite` (optional uncompressed copy)

The CLI also supports inspection and querying:

```bash
PYTHONPATH=tooling python3 -m andes_pipeline inspect data/work/corpus_index.sqlite
PYTHONPATH=tooling python3 -m andes_pipeline search data/work/corpus_index.sqlite "sindicato AND universidade" --limit 5
PYTHONPATH=tooling python3 -m andes_pipeline stats data/work/corpus_index.sqlite "feminis*"
PYTHONPATH=tooling python3 -m andes_pipeline dossier data/work/corpus_index.sqlite "greve" --out data/work/greve.md
```

## Mobile app setup

Flutter 3.47+ is required. This machine now has Flutter 3.50.4, Android Studio, Android SDK cmdline-tools, the SDK paths in `~/.bashrc`, and `app/android`, `app/ios`, and `app/linux` generated. The app uses `package:sqlite3` 3.x, which bundles SQLite with FTS5 through Dart native assets, so `sqlite3_flutter_libs` is not needed.

```bash
cd "/home/luis/Downloads/Andes-SN - Congressos e Conads/andes_mobile/app"
flutter pub get
flutter analyze
flutter test
```

Run on the Linux desktop target immediately (the launcher enters `app/` automatically):

```bash
cd "/home/luis/Downloads/Andes-SN - Congressos e Conads/andes_mobile"
./scripts/run_linux.sh
```

Raw `flutter run`, `flutter build`, and `flutter pub get` commands must be executed from `andes_mobile/app/`, because `pubspec.yaml` is there.

For a fresh checkout on another machine, regenerate platform folders first:

```bash
cd "/home/luis/Downloads/Andes-SN - Congressos e Conads/andes_mobile"
./scripts/bootstrap_flutter.sh
```

An Android emulator profile is installed as `Medium_Phone_API_37.0`. The x86_64 emulator requires `/dev/kvm`. On this machine KVM modules were blacklisted by `/etc/modprobe.d/blacklist-kvm.conf`; a helper safely disables that blacklist (keeping a `.disabled` backup) and loads the correct module:

```bash
cd "/home/luis/Downloads/Andes-SN - Congressos e Conads/andes_mobile"
sudo ./scripts/enable_kvm.sh
./scripts/run_android.sh
```

`run_android.sh` starts the emulator when needed, waits for boot, and runs the app from the correct `app/` directory. A physical Android phone with USB debugging can also be used.

## Install on a physical Android phone

The app requires Android 7.0 (API 24) or newer.

### Option A: USB with ADB

1. On the phone, enable **Developer options → USB debugging**.
2. Connect the phone by USB and accept the debugging authorization prompt.
3. Confirm the device is visible:

```bash
adb devices
```

4. From the project root, run:

```bash
cd "/home/luis/Downloads/Andes-SN - Congressos e Conads/andes_mobile"
./scripts/run_android.sh
```

The launcher detects the phone, installs the debug build, and opens the app.

### Option B: Install the standalone APK

A release-mode APK is generated at:

```text
data/dist/andes_mobile-0.1.0-release.apk
```

Copy it to the phone, open it in the phone’s file manager, and allow **Install unknown apps** for that file manager. Or install over ADB:

```bash
adb install -r data/dist/andes_mobile-0.1.0-release.apk
```

Release builds are signed with the keystore in `app/android/key.properties` when present, or with the debug key otherwise (see [Distributing](#distributing)). It installs normally for direct use, but a Play Store release requires the Android App Bundle.

### Install the full corpus on the phone

After installing the app, copy this file to the phone’s `Download` folder:

```text
data/dist/andes_corpus_2026.c57c8b61ad08.zip
```

Or over ADB:

```bash
adb push data/dist/andes_corpus_2026.c57c8b61ad08.zip /sdcard/Download/
```

Then open the app, go to **Corpus → Importar pacote .zip**, select the file, and wait for verification. The Corpus card should show **143 documents** and **33,310 indexed pages**.

Privately host the full package from `data/dist/` over HTTPS. Configure a default manifest URL at build time if desired:

```bash
flutter run --dart-define=CORPUS_MANIFEST_URL=https://example.org/andes_corpus_latest.json
```

The app can also import a `.zip` manually from the **Corpus** tab.

## App behavior

- On first launch, a small synthetic demo corpus is copied into app storage so search works immediately.
- Importing a full package replaces the active corpus only after:
  1. zip CRC and manifest checks;
  2. SQLite SHA-256 verification;
  3. schema version, corpus version, and page-count checks;
  4. atomic staging-swap with backup rollback.
- Searches, statistics, page reads, and dossier exports run in background isolates against a read-only SQLite connection.
- Exported dossiers are saved under the device documents directory in `andes_dossiers/`.

See [docs/architecture.md](docs/architecture.md) and [docs/mobile_package.md](docs/mobile_package.md).

## Distributing

Both Android and iOS targets exist under `app/android` and `app/ios`; each needs its platform toolchain to build.

### Android

Release builds are signed with a keystore configured through `app/android/key.properties` (git-ignored). Without that file, release builds fall back to the debug key.

Create a keystore:

```bash
keytool -genkeypair -v \
  -keystore app/android/app/upload-keystore.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias upload
```

Then create `app/android/key.properties`:

```properties
storePassword=<your-password>
keyPassword=<your-password>
keyAlias=upload
storeFile=<absolute path to upload-keystore.jks>
```

Build a signed APK (direct install) or app bundle (Google Play):

```bash
cd app
flutter build apk --release       # app/build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle --release # .aab for the Play Console
```

Keep the keystore and `key.properties` secret and backed up — losing them means you can no longer update an app published under that key.

### iOS

Requires macOS with Xcode, plus an Apple Developer account for App Store or TestFlight distribution:

```bash
cd app
flutter build ipa --release
```

### Corpus hosting

The app ships with only a small demo corpus. Host the full package (`data/dist/andes_corpus_*.zip` and `andes_corpus_latest.json`) over HTTPS and point the app at it with `--dart-define=CORPUS_MANIFEST_URL=...`, or distribute the `.zip` for manual import.

## Contributing

Contributions are welcome — bug reports, fixes, documentation, and new features.

1. Fork the repository and create a feature branch:

   ```bash
   git clone https://github.com/luiseduacosta/andes-mobile.git
   cd andes_mobile
   git checkout -b feature/my-change
   ```

2. Set up the toolchain and run the checks before submitting:

   ```bash
   # Python pipeline
   make test

   # Flutter app
   cd app
   flutter pub get
   flutter analyze
   flutter test
   ```

3. Commit with a clear message, push your branch, and open a pull request against `main`. Describe what changed and why, and reference any related issue.

Please keep changes focused, match the existing code style, and make sure `make test`, `flutter analyze`, and `flutter test` pass.

## License

Released under the [MIT License](LICENSE). You are free to use, copy, modify, and redistribute this software, including modified versions, as long as the original copyright notice and license are included.
