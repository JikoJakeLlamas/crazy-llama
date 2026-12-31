#!/bin/sh
# Runs the rule suites, three at a time.
cd "$(dirname "$0")"
G="${GODOT:-./tools/godot/Godot_v4.8-stable_win64_console.exe}"
printf '%s\n' "arena" "combat" "items" "rules" "soak 0 190" "soak 1 70" "soak 2 70" "soak 3 70" "soak 4 70" |
  xargs -P 3 -I{} sh -c "\"$G\" --headless --path game -s res://tests/sim_tests.gd -- {} 2>&1 | grep -v '^Godot\|^$'"
