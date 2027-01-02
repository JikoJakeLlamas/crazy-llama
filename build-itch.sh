#!/bin/sh
# Builds the website as a zip for itch.io, on a Mac.
set -eu
cd "$(dirname "$0")"
GODOT="${GODOT:-tools/godot/Godot.app/Contents/MacOS/Godot}"
OUT=riot-rumble-itch.zip
mkdir -p build/web
"$GODOT" --headless --path game --export-release Web ../build/web/index.html
[ -f build/web/index.pck ] || { echo "Website export failed"; exit 1; }
(cd build/web && zip -q -FS "../$OUT" index.*)
echo "Created build/$OUT"
