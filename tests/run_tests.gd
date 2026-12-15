extends SceneTree
## Fast headless tests. No main scene, no rendering, no frame waiting:
## the simulation is stepped directly in a loop, so a 5-minute mission runs in milliseconds.
## This file only runs the suites and counts the checks; the tests live in tests/suites/
## (one file per suite, each extending tests/test_base.gd for check(), game and helpers).
##
## Run:   ./run_tests.sh                 (fast suites: grid, station, touch, city, accident, mission)
##        ./run_tests.sh all             (the same; the balance bot runs only on request)
##        ./run_tests.sh grid,mission    (pick suites; "traffic" runs only traffic flow and parking)
## Exit code 0 = all pass, 1 = failures.

const MainScript = preload("res://scripts/core/main.gd")
const TestBase = preload("res://tests/test_base.gd")
const GridTests = preload("res://tests/suites/grid_tests.gd")
const StationTests = preload("res://tests/suites/station_tests.gd")
const TouchTests = preload("res://tests/suites/touch_tests.gd")
const CityTests = preload("res://tests/suites/city_tests.gd")
const AccidentTests = preload("res://tests/suites/accident_tests.gd")
const MissionTests = preload("res://tests/suites/mission_tests.gd")
const BalanceTests = preload("res://tests/suites/balance_tests.gd")

var game: Node
var passed := 0
var failed := 0
var _started := false
var _last_check_ms := 0


func _initialize() -> void:
	game = MainScript.new()
	game.manual_step = true
	game.fx_enabled = false
	root.add_child(game)


## Tests start on the first frame, once the game node is inside the tree.
func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run_all()
	return false


func _run_all() -> void:
	var suites: PackedStringArray = ["grid", "station", "touch", "city", "accident", "mission"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--suite="):
			suites = a.trim_prefix("--suite=").split(",")
	var t0 := Time.get_ticks_msec()
	game.endless = false  # the menu loads the saved mode; tests start in mission mode
	game.district = "elm"  # nor the player's district: tests are written for Elm Park
	game.time_of_day = 0
	game.station_mgr.reset_station()  # tests start from a new station (never saved in test runs)
	TestBase.new(self)._open_all_marks()
	if "grid" in suites:
		_suite("grid rules", GridTests.new(self)._grid_tests)
	if "station" in suites:
		var st := StationTests.new(self)
		_suite("fire station", st._station_tests)
		_suite("practice yard", st._drill_tests)
		_suite("save slots", st._save_tests)
		_suite("career stars and debug", st._career_tests)
		_suite("debug test map", st._test_map_tests)
	if "touch" in suites:
		_suite("touch and on-screen buttons", TouchTests.new(self)._touch_tests)
	if "city" in suites:
		_suite("city life", CityTests.new(self)._city_tests)
	if "traffic" in suites:  # only the traffic flow and parking lot checks (also part of "city")
		var ct := CityTests.new(self)
		_suite("traffic flow", ct._traffic_flow_tests)
		_suite("parking lots", ct._parking_tests)
	if "accident" in suites:
		var at := AccidentTests.new(self)
		_suite("car accidents", at._accident_tests)
		_suite("cat in a tree", at._cat_tests)
		_suite("bin fire", at._bin_tests)
		_suite("fallen tree", at._fallen_tests)
		_suite("grass fire", at._grass_tests)
		_suite("gas leak", at._gas_tests)
		_suite("storm", at._storm_tests)
	elif "gas" in suites:  # only the gas leak checks (also part of "accident")
		_suite("gas leak", AccidentTests.new(self)._gas_tests)
	elif "storm" in suites:  # only the storm checks (also part of "accident")
		_suite("storm", AccidentTests.new(self)._storm_tests)
	if "mission" in suites:
		_suite("mission", MissionTests.new(self)._mission_tests)
	if "balance" in suites:
		_suite("balance bot", BalanceTests.new(self)._balance_tests)
	print("RESULT: %d passed, %d failed in %.1fs" % [passed, failed, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if failed > 0 else 0)


func _suite(name: String, fn: Callable) -> void:
	var t := Time.get_ticks_msec()
	print("=== %s ===" % name)
	fn.call()
	print("    (%.2fs)" % ((Time.get_ticks_msec() - t) / 1000.0))


func check(name: String, ok: bool, detail := "") -> void:
	if ok:
		passed += 1
	else:
		failed += 1
	var now := Time.get_ticks_msec()
	var slow := ""
	if _last_check_ms > 0 and now - _last_check_ms > 3000:
		slow = "  [slow: %.1fs]" % ((now - _last_check_ms) / 1000.0)  # time since the check before
	_last_check_ms = now
	print("%s %s %s%s" % ["PASS" if ok else "FAIL", name, detail, slow])
