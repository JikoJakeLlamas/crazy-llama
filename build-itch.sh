#!/bin/sh
# Builds the website as a zip for itch.io, on a Mac.
set -eu
cd "$(dirname "$0")"
GODOT="${GODOT:-./tools/godot/Godot.app/Contents/MacOS/Godot}"
OUT=riot-rumble-itch.zip
GODOT="$GODOT" sh build-web.sh
(cd build/web && zip -q -FS "../$OUT" index.*)
echo "Created build/$OUT"
