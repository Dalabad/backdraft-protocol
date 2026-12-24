extends RefCounted
## Shared base of every test suite (tests/suites/*.gd): the game under test, check(),
## run_until() and helpers more than one suite uses. A suite extends this file, so its
## tests call check(), game and the helpers as if they were its own.

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const FireFx = preload("res://scripts/fx/fire_fx.gd")
const RainFx = preload("res://scripts/fx/rain_fx.gd")
const VictimScript = preload("res://scripts/units/victim.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const FireEngineScript = preload("res://scripts/units/fire_engine.gd")
const HoseCrewScript = preload("res://scripts/units/hose_crew.gd")
const BuildingKitScript = preload("res://scripts/world/building_kit.gd")
const UnitKitScript = preload("res://scripts/world/unit_kit.gd")
const Autopilot = preload("res://scripts/core/autopilot.gd")
const Districts = preload("res://scripts/core/districts.gd")
const DT := 0.1

var runner  # run_tests.gd: counts the checks
var game: Node  # main.gd, stepped by hand (no frames, no rendering)
var root: Window


func _init(r) -> void:
	runner = r
	game = r.game
	root = r.root


## Counts and prints one check (the runner keeps the totals).
func check(name: String, ok: bool, detail := "") -> void:
	runner.check(name, ok, detail)

## Step the game until cond is true or max_seconds of game time pass.
func run_until(cond: Callable, max_seconds: float) -> bool:
	var t := 0.0
	while t < max_seconds:
		if cond.call():
			return true
		if not game.is_playing():
			return cond.call()
		game.step(DT)
		t += DT
	return cond.call()


## A fire engine with no bay of its own (rolls out of the first bay), sent to tile c.
func _engine_to(c: Vector2i) -> Node3D:
	var e: Node3D = game.station_mgr.spawn_vehicle("engine")
	if not e.order_move(c):
		game.units.erase(e)
		e.free()
		return null
	return e


## A troop carrier with no bay of its own drives its rescue crew towards tile c; the crew.
func _crew_to(c: Vector2i) -> Node3D:
	var van: Node3D = game.station_mgr.spawn_vehicle("carrier")
	van.order_move(c)
	return van.dropped


# ------------------------------------------------------------------ grid

func _building_with(g: FireGrid, hazard: int) -> int:
	for b in g.building_names.size():
		if g.building_hazard[b] == hazard and (g.building_tiles[b] as Array).size() >= 5:
			return b
	return -1


# ------------------------------------------------------------------ station

## Facing of a unit on the map (models face -Z).
func _facing(u: Node3D) -> Vector3:
	var f := -u.global_basis.z
	f.y = 0.0
	return f.normalized()


func _quiet_start(seed_value := 5) -> void:
	game.start_mission(1, seed_value)
	# The first alarm at once instead of after D.FIRST_CALL_WAIT: it draws from the seeded rng, and the
	# suites count on the places picked after it.
	game.next_call_at = 0.0
	game.incident_dir.run_schedule()
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]  # keeps the mission running with no fire
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0


# ------------------------------------------------------------------ career

## Tests don't depend on the player's stars: every big bar unlock is open.
func _open_all_marks() -> void:
	game.career.lifetime = 999
	game.career.spent = 0
	game.career.kept.clear()
	game.career.debug_used = false
	game.career.nodes = ["electric", "car_fire", "fuel_leak"]  # every incident on for the old tests
