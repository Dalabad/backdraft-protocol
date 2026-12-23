#!/usr/bin/env bash
# Fast headless tests. Usage:
#   ./run_tests.sh                  fast suites (grid, station, touch, city, accident, mission, language, tutorial, loading): ~1.5 min
#   ./run_tests.sh all              every suite (same as the default while the balance bot is off)
#   ./run_tests.sh balance          only the balance bot (left out of "all" for now: the game is
#                                   being rebalanced; user, 2026-12-07)
#   ./run_tests.sh grid,mission     only some suites
#   ./run_tests.sh --import         re-import assets first (only after adding new asset files)
set -e
GODOT="${GODOT:-/mnt/e/Godot/Godot_v4.7.2-stable_mono_win64_console.exe}"
cd "$(dirname "$0")"
PROJ="$(wslpath -w "$PWD" 2>/dev/null || pwd)"
SUITES="grid,station,touch,city,accident,mission,language,tutorial,loading"
for a in "$@"; do
  if [ "$a" = "--import" ]; then "$GODOT" --headless --editor --quit --path "$PROJ" >/dev/null 2>&1 || true
  elif [ "$a" = "all" ]; then SUITES="grid,station,touch,city,accident,mission,language,tutorial,loading"
  else SUITES="$a"; fi
done
"$GODOT" --headless --audio-driver Dummy --path "$PROJ" -s res://tests/run_tests.gd -- "--suite=$SUITES" 2>&1 \
  | grep -vE "^\s*$|\.NET Sdk|GodotTools|C# backtrace|^\s+\[[0-9]+\]|^\s+at: void|Godot Engine v"
exit "${PIPESTATUS[0]}"
