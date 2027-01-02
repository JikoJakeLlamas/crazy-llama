#!/bin/sh
# Builds the browser game into build/web and packs it. Upload that whole folder to any web host.
cd "$(dirname "$0")"
G="${GODOT:-./tools/godot/Godot_v4.8-stable_win64_console.exe}"
mkdir -p build/web
"$G" --headless --path game --export-release Web ../build/web/index.html 2>&1 | grep -a "ERROR" && exit 1
node tools/pack-web.js
