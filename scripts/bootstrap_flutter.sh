#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/app"

if ! command -v flutter >/dev/null 2>&1; then
  echo "ERROR: flutter was not found in PATH." >&2
  echo "Install Flutter 3.47+ (Dart 3.11+) and run this script again." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

flutter create \
  --platforms=android,ios,linux \
  --org org.andes \
  --project-name andes_mobile \
  "$TMP_DIR/bootstrap" >/dev/null

cp -R "$TMP_DIR/bootstrap/android" "$APP_DIR/"
cp -R "$TMP_DIR/bootstrap/ios" "$APP_DIR/"
cp -R "$TMP_DIR/bootstrap/linux" "$APP_DIR/"
cp "$TMP_DIR/bootstrap/.metadata" "$APP_DIR/.metadata"

# file_picker's Darwin implementation requires iOS 14.0 or newer.
if [ -d "$APP_DIR/ios" ]; then
  find "$APP_DIR/ios" -name project.pbxproj -exec \
    sed -i 's/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*;/IPHONEOS_DEPLOYMENT_TARGET = 14.0;/g' {} +
fi

# Allow release builds to download corpus updates over HTTPS.
MANIFEST="$APP_DIR/android/app/src/main/AndroidManifest.xml"
if [ -f "$MANIFEST" ] && ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
  sed -i '/^<manifest /a\    <uses-permission android:name="android.permission.INTERNET" />' "$MANIFEST"
fi

cd "$APP_DIR"
flutter pub get
echo "Flutter platform folders generated. Run: cd app && flutter run"
