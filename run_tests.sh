#!/usr/bin/env bash
# Fast headless tests. Usage:
#   ./run_tests.sh                  fast suites (grid, station, touch, city, routes, accident, mission, language, tutorial, loading): ~1.5 min
#   ./run_tests.sh all              every suite (same as the default while the balance bot is off)
#   ./run_tests.sh balance          only the balance bot (left out of "all" for now: the game is
#                                   being rebalanced; user, 2026-12-07)
#   ./run_tests.sh grid,mission     only some suites
#   ./run_tests.sh bin_ladder       a test that must run alone (see ISOLATED); "accident", "city" and "all"
#                                   start each of theirs in a process of its own
#   ./run_tests.sh --import         re-import assets first (only after adding new asset files)
set -e
GODOT="${GODOT:-/mnt/e/Godot/Godot_v4.7.2-stable_mono_win64_console.exe}"
cd "$(dirname "$0")"
PROJ="$(wslpath -w "$PWD" 2>/dev/null || pwd)"
SUITES="grid,station,touch,city,routes,accident,mission,language,tutorial,loading"
ISOLATED="bin_ladder gas_valve walk_lights"  # tests that were flaky once: no other test may affect them
for a in "$@"; do
  if [ "$a" = "--import" ]; then "$GODOT" --headless --editor --quit --path "$PROJ" >/dev/null 2>&1 || true
  elif [ "$a" = "all" ]; then SUITES="grid,station,touch,city,routes,accident,mission,language,tutorial,loading"
  else SUITES="$a"; fi
done
run() {
  "$GODOT" --headless --audio-driver Dummy --path "$PROJ" -s res://tests/run_tests.gd -- "--suite=$1" 2>&1 \
    | grep -vE "^\s*$|\.NET Sdk|GodotTools|C# backtrace|^\s+\[[0-9]+\]|^\s+at: void|Godot Engine v"
  return "${PIPESTATUS[0]}"
}
set +e
run "$SUITES"; code=$?
for s in $ISOLATED; do
  part=accident; [ "$s" = walk_lights ] && part=city  # the suite it belongs to
  case ",$SUITES," in *",$part,"*) run "$s" || code=1 ;; esac
done
exit $code
