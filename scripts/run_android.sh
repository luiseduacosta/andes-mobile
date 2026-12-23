#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/development/flutter/bin:$HOME/Android/Sdk/cmdline-tools/latest/bin:$HOME/Android/Sdk/platform-tools:$HOME/Android/Sdk/emulator:$PATH"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"

DEVICE_SERIAL="${ANDROID_DEVICE_SERIAL:-}"
if [ -z "$DEVICE_SERIAL" ]; then
  DEVICE_SERIAL="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
fi

if [ -z "$DEVICE_SERIAL" ]; then
  if [ ! -e /dev/kvm ]; then
    echo "ERROR: no phone detected and /dev/kvm is missing." >&2
    echo "Connect an Android phone with USB debugging, or run: sudo \"$ROOT_DIR/scripts/enable_kvm.sh\"" >&2
    exit 1
  fi
  echo "No phone detected. Starting emulator Medium_Phone_API_37.0..."
  nohup emulator -avd Medium_Phone_API_37.0 -no-snapshot >/dev/null 2>&1 &
  adb wait-for-device
  until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do
    sleep 2
  done
  DEVICE_SERIAL="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
fi

if [ -z "$DEVICE_SERIAL" ]; then
  echo "ERROR: no authorized Android device found." >&2
  adb devices -l
  exit 1
fi

echo "Using Android device: $DEVICE_SERIAL"
cd "$ROOT_DIR/app"
exec flutter run -d "$DEVICE_SERIAL" "$@"
