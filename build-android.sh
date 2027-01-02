#!/bin/sh
# Builds the installable Android app on a Mac, signed with the release key.
set -eu
cd "$(dirname "$0")"
GODOT="${GODOT:-tools/godot/Godot.app/Contents/MacOS/Godot}"
KEYS="$PWD/tools/godot/editor_data/keystores"
OUT=build/riot-rumble.apk

[ -f "$KEYS/release.keystore" ] && [ -f "$KEYS/release.password" ] || { echo "Release key missing in $KEYS"; exit 1; }
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$KEYS/release.keystore"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=crazyllama
GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$(cat "$KEYS/release.password")"
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD

mkdir -p build
rm -f "$OUT"
"$GODOT" --headless --path game --export-release Android "../$OUT"
[ -f "$OUT" ] || { echo "Android export failed"; exit 1; }
echo "Created $OUT"
