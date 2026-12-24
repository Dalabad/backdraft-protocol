#!/usr/bin/env bash
# Fast headless tests. Usage:
#   ./run_tests.sh                  fast suites (grid, station, touch, city, accident, mission, language, tutorial, loading): ~1.5 min
#   ./run_tests.sh all              every suite (same as the default while the balance bot is off)
#   ./run_tests.sh balance          only the balance bot (left out of "all" for now: the game is
#                                   being rebalanced; user, 2026-12-07)
#   ./run_tests.sh grid,mission     only some suites
#   ./run_tests.sh bin_ladder       a test that must run alone (see ISOLATED); "accident" and "all" start
#                                   each of them in a process of its own
#   ./run_tests.sh --import         re-import assets first (only after adding new asset files)
set -e
GODOT="${GODOT:-/mnt/e/Godot/Godot_v4.7.2-stable_mono_win64_console.exe}"
cd "$(dirname "$0")"
PROJ="$(wslpath -w "$PWD" 2>/dev/null || pwd)"
SUITES="grid,station,touch,city,accident,mission,language,tutorial,loading"
ISOLATED="bin_ladder gas_valve"  # tests whose outcome changed from run to run: no other test may affect them
for a in "$@"; do
  if [ "$a" = "--import" ]; then "$GODOT" --headless --editor --quit --path "$PROJ" >/dev/null 2>&1 || true
  elif [ "$a" = "all" ]; then SUITES="grid,station,touch,city,accident,mission,language,tutorial,loading"
  else SUITES="$a"; fi
done
run() {
  "$GODOT" --headless --audio-driver Dummy --path "$PROJ" -s res://tests/run_tests.gd -- "--suite=$1" 2>&1 \
    | grep -vE "^\s*$|\.NET Sdk|GodotTools|C# backtrace|^\s+\[[0-9]+\]|^\s+at: void|Godot Engine v"
  return "${PIPESTATUS[0]}"
}
set +e
run "$SUITES"; code=$?
case ",$SUITES," in *,accident,*)
  for s in $ISOLATED; do run "$s" || code=1; done ;;
esac
exit $code
