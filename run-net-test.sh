#!/bin/sh
# One headless server and three clients over real UDP on this machine, about 20 seconds.
cd "$(dirname "$0")"
G="${GODOT:-./tools/godot/Godot_v4.8-stable_win64_console.exe}"
P=${1:-7801}
rm -f "$APPDATA/Godot/app_userdata/Riot Rumble/net_test_code_$P.txt"
run() { "$G" --headless --path game res://tests/net_test.tscn -- "$@" 2>&1 | grep -v '^Godot\|^$'; }
run server $P 21 & run create $P 18 & run join $P 18 & run drop $P 18 & wait
