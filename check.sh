#!/bin/sh
# Imports the project and fails on any script error. Takes a few seconds.
cd "$(dirname "$0")"
G="${GODOT:-./tools/godot/Godot_v4.8-stable_win64_console.exe}"
out=$("$G" --headless --path game --import 2>&1 | grep -E "ERROR|rror:|at:" | sort -u | head -30)
[ -z "$out" ] && echo "scripts ok" || { echo "$out"; exit 1; }
