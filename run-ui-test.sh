#!/bin/sh
# Clicks through every menu with real matches in between, as a browser against bots, as a Wi-Fi host and online. About a minute.
# One or more of: web lan online. Without any: all three.
cd "$(dirname "$0")"
G="${GODOT:-./tools/godot/Godot_v4.8-stable_win64_console.exe}"
run() { "$G" --headless --path game res://tests/ui_tests.tscn -- "$@" 2>&1 | grep -E "^ui |FAIL|SCRIPT ERROR|res://"; }
for m in ${*:-web lan online}; do
  if [ "$m" = online ]; then run server 105 & sleep 2; fi
  run "$m"
done
