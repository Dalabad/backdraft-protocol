extends SceneTree
## Fast headless tests. No main scene, no rendering, no frame waiting:
## the simulation is stepped directly in a loop, so a 5-minute mission runs in milliseconds.
## This file only runs the suites and counts the checks; the tests live in tests/suites/
## (one file per suite, each extending tests/test_base.gd for check(), game and helpers).
##
## Run:   ./run_tests.sh                 (fast suites: grid, station, touch, city, accident, mission, language)
##        ./run_tests.sh all             (the same; the balance bot runs only on request)
##        ./run_tests.sh grid,mission    (pick suites; "traffic" runs only traffic flow and parking)
##        ./run_tests.sh station1        (half of station; station2 is the ladder truck. Run both side by side)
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
const LanguageTests = preload("res://tests/suites/language_tests.gd")
const LoadingTests = preload("res://tests/suites/loading_tests.gd")
const TutorialTests = preload("res://tests/suites/tutorial_tests.gd")
const RouteTests = preload("res://tests/suites/route_tests.gd")
const MapCostTests = preload("res://tests/suites/map_cost_tests.gd")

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


## Tests start on the first frame, once the game node is inside the tree (a frame passes after each suite).
func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run_all()
	return false


func _run_all() -> void:
	var suites: PackedStringArray = ["grid", "station", "touch", "city", "routes", "accident", "mission", "language", "tutorial", "loading"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--suite="):
			suites = a.trim_prefix("--suite=").split(",")
	var t0 := Time.get_ticks_msec()
	game.endless = false  # the menu loads the saved mode; tests start in mission mode
	game.home_town = "square"
	game.district = "square"  # nor the player's district: tests are written for the square town
	game.time_of_day = 0
	# Tests check English text: whatever language this machine picked, the HUD is built in English.
	game.settings.values.language = "en"
	game.settings.values.info = false  # the short info box
	game.settings.apply()
	game._rebuild_hud(false)
	game.station_mgr.reset_station()  # tests start from a new station (never saved in test runs)
	TestBase.new(self)._open_all_marks()
	if "grid" in suites:
		await _suite("grid rules", GridTests.new(self)._grid_tests)
	var whole_station := "station" in suites  # station1 and station2 (the ladder truck) are its halves, to run side by side
	if whole_station or "station1" in suites:
		var st := StationTests.new(self)
		await _suite("fire station", st._station_tests)
		await _suite("start of a shift", st._start_view_tests)
		await _suite("practice yard", st._drill_tests)
		await _suite("save slots", st._save_tests)
		await _suite("play time", st._play_time_tests)
		await _suite("difficulty on the save slots", st._slot_difficulty_tests)
		await _suite("career stars and debug", st._career_tests)
		await _suite("debug test map", st._test_map_tests)
		await _suite("warning about a missing vehicle", st._fleet_warning_tests)
	if whole_station or "station2" in suites:
		await _suite("ladder truck", StationTests.new(self)._ladder_tests)
	if "tutorial" in suites:
		await _suite("tutorial", TutorialTests.new(self)._tutorial_tests)
	if "city" in suites or "map_cost" in suites:  # map_cost: only the cost of a big map
		await _suite("cost of a big map", MapCostTests.new(self)._map_cost_tests)
	if "touch" in suites:
		await _suite("touch and on-screen buttons", TouchTests.new(self)._touch_tests)
	if "touch" in suites or "fire_tap" in suites:  # fire_tap: only the taps on flames
		await _suite("tap on a fire", TouchTests.new(self)._fire_tap_tests)
	if "touch" in suites or "radio_chips" in suites:  # radio_chips: only the new messages at the screen edge
		await _suite("radio chips", TouchTests.new(self)._radio_chip_tests)
	if "touch" in suites or "rebuild_taps" in suites:  # rebuild_taps: only taps while the shop or the job bar changes
		await _suite("taps during a rebuild", TouchTests.new(self)._rebuild_tap_tests)
	if "city" in suites:
		await _suite("city life", CityTests.new(self)._city_tests)
	if "routes" in suites:
		await _suite("short ways", RouteTests.new(self)._route_tests)
	if "traffic" in suites:  # only the traffic flow and parking lot checks (also part of "city")
		var ct := CityTests.new(self)
		await _suite("traffic flow", ct._traffic_flow_tests)
		await _suite("parking lots", ct._parking_tests)
	var all_accidents := "accident" in suites  # accident1 and accident2 are its halves, to run side by side
	if all_accidents or "accident1" in suites:
		var at := AccidentTests.new(self)
		await _suite("car accidents", at._accident_tests)
		await _suite("spilt fuel at a crash", at._crash_fuel_tests)
		await _suite("parking at a crash", at._crash_parking_tests)
		await _suite("vehicles keep clear of each other", at._clipping_tests)
		await _suite("nobody gets stuck", at._stall_tests)
		await _suite("cat in a tree", at._cat_tests)
		await _suite("bin fire", at._bin_tests)
		await _suite("bin fire, then the house behind it", at._bin_house_tests)
	elif "bin_house" in suites:  # only the crews going on from a bin to a house (also part of "accident1")
		await _suite("bin fire, then the house behind it", AccidentTests.new(self)._bin_house_tests)
	elif "crash_fuel" in suites:  # only the spilt fuel checks at a crash (also part of "accident1")
		await _suite("spilt fuel at a crash", AccidentTests.new(self)._crash_fuel_tests)
	elif "crash_parking" in suites:  # only the parking checks at a crash (also part of "accident1")
		await _suite("parking at a crash", AccidentTests.new(self)._crash_parking_tests)
	elif "clipping" in suites:  # only the checks that vehicles never drive through each other (also part of "accident1")
		await _suite("vehicles keep clear of each other", AccidentTests.new(self)._clipping_tests)
	elif "stalls" in suites:  # only the checks that no vehicle gets stuck (also part of "accident1")
		await _suite("nobody gets stuck", AccidentTests.new(self)._stall_tests)
	if all_accidents or "accident2" in suites:
		var at := AccidentTests.new(self)
		await _suite("fallen tree", at._fallen_tests)
		await _suite("grass fire", at._grass_tests)
		await _suite("fires at the farm", at._farm_fire_tests)
		await _suite("gas leak", at._gas_tests)
		await _suite("flooding", at._flood_tests)
		await _suite("floods and water supply", at._flood_supply_tests)
		await _suite("the wrong vehicle", at._help_tests)
		await _suite("storm", at._storm_tests)
		await _suite("incident badges", at._marker_tests)
	elif "markers" in suites:  # only the incident badge checks (also part of "accident")
		await _suite("incident badges", AccidentTests.new(self)._marker_tests)
	elif "farm_fire" in suites:  # only the fires at the farm (also part of "accident")
		await _suite("fires at the farm", AccidentTests.new(self)._farm_fire_tests)
	elif "gas" in suites:  # only the gas leak checks (also part of "accident")
		await _suite("gas leak", AccidentTests.new(self)._gas_tests)
	elif "flood" in suites:  # only the flooding checks (also part of "accident")
		await _suite("flooding", AccidentTests.new(self)._flood_tests)
		await _suite("floods and water supply", AccidentTests.new(self)._flood_supply_tests)
	elif "help" in suites:  # only the checks who can help where (also part of "accident")
		await _suite("the wrong vehicle", AccidentTests.new(self)._help_tests)
	elif "storm" in suites:  # only the storm checks (also part of "accident")
		await _suite("storm", AccidentTests.new(self)._storm_tests)
	# Each alone in its process (run_tests.sh starts them so), away from the side effects of other tests.
	if "bin_ladder" in suites:
		await _suite("bin fire, then the house behind it: the ladder truck's gun", AccidentTests.new(self)._bin_ladder_tests)
	if "walk_lights" in suites:
		await _suite("walkers at traffic lights", CityTests.new(self)._walk_light_tests)
	if "gas_valve" in suites:
		await _suite("a gas valve behind its house", AccidentTests.new(self)._hidden_valve_tests)
	if "mission" in suites:
		await _suite("mission", MissionTests.new(self)._mission_tests)
		await _suite("whole shifts", MissionTests.new(self)._shift_tests)
	elif "mission1" in suites:  # the halves of "mission", to run side by side
		await _suite("mission", MissionTests.new(self)._mission_tests)
	elif "mission2" in suites:
		await _suite("whole shifts", MissionTests.new(self)._shift_tests)
	if "language" in suites:
		await _suite("languages", LanguageTests.new(self)._language_tests)
	if "loading" in suites:  # after the others: it starts a second game
		await _suite("loading screen", LoadingTests.new(self)._loading_tests)
	if "balance" in suites:
		await _suite("balance bot", BalanceTests.new(self)._balance_tests)
	elif "balance_towns" in suites:  # only its shifts in the other towns
		await _suite("balance bot, other towns", BalanceTests.new(self)._town_balance_tests)
	print("RESULT: %d passed, %d failed in %.1fs" % [passed, failed, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if failed > 0 else 0)


func _suite(name: String, fn: Callable) -> void:
	var t := Time.get_ticks_msec()
	print("=== %s ===" % name)
	seed(1)  # randf, shuffle and the like: Godot starts them differently in every process
	game.city_seed = 1  # the game draws a new one now and then: trees and street furniture stand the same in every run
	await fn.call()
	print("    (%.2fs)" % ((Time.get_ticks_msec() - t) / 1000.0))
	# The suites run inside one frame, and the worlds of finished missions (start_mission queue_frees
	# the old one) are only freed when a frame ends: let one pass, or their meshes pile up past the
	# renderer's RID limit over a full run.
	await process_frame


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
