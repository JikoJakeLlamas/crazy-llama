#!/bin/sh
# Screenshots of the real app. Usage: ./shots.sh <output folder> <menus | world | match ARENA SECONDS [touch] [ffa] [results]>
cd "$(dirname "$0")"
mkdir -p "$1"
G="${GODOT:-./tools/godot/Godot_v4.8-stable_win64_console.exe}"
timeout 58 "$G" --path game res://tests/shots.tscn -- "$@" 2>&1 | grep -vE '^$|^Godot|^OpenGL|icon.png|image_loader' | sort | uniq -c | sort -rn | head -${LINES_MAX:-14}
