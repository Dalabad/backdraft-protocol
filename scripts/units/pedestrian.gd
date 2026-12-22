extends Node3D
## One person out walking (see pedestrians.gd). Follows a list of sidewalk points,
## waits at the kerb until a zebra is clear, steps out of / into a door with a short
## fade, and hurries away from fire. Rigged civilian model: walk / run matched to the
## pace, wait at the kerb, idle in the doorway.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

const FADE_TIME := 0.6
const GAZE_TIME := 6.0

var mgr: Node
var ids := PackedInt64Array()
var k := 1                 # index of the point walking to
var speed := 0.0           # tiles per second
var running := false
var done := false
var leaving := false       # at the end (or cut off): going inside
var crossing: Array = []   # road tiles of the zebra being crossed now
var curious := false       # stops to watch a fire on the way
var films := false         # ... holding up a phone
var watching := Vector2i(-1, -1)  # fire tile being watched (onlooker), or (-1, -1)
var phone: MeshInstance3D = null
var _watch_left := 0.0
var model: Node3D
var _gaze_left := GAZE_TIME  # s left to watch the horse carriage this time
var _fade := 0.0
var _waited := 0.0


func setup(m: Node, path_ids: PackedInt64Array, shirt: Material, pace: float, look: int, build: float) -> void:
	mgr = m
	ids = path_ids
	speed = D.PED_SPEED * pace
	position = mgr.astar.get_point_position(ids[0])
	model = UnitKit.make_rigged(UnitKit.CIVILIANS[look % UnitKit.CIVILIANS.size()], shirt)
	model.scale = Vector3.ONE * build
	add_child(model)
	scale = Vector3.ONE * 0.01
	UnitKit.play(model, "idle")


func cell() -> Vector2i:
	return mgr.game.world_to_cell(position)


func advance(dt: float) -> void:
	_fade = move_toward(_fade, 0.0 if leaving else 1.0, dt / FADE_TIME)
	scale = Vector3.ONE * maxf(_fade, 0.01)
	if leaving:
		UnitKit.play(model, "idle")
		if _fade <= 0.0:
			done = true
		return
	if k >= ids.size():
		leaving = true
		return
	if watching.x >= 0:
		_watch_left -= dt
		var f: Vector3 = mgr.game.cell_to_world(watching)
		f.y = position.y
		if f.distance_to(position) > 0.05:
			look_at(f, Vector3.UP)
		UnitKit.play(model, "idle")
		return
	if crossing.is_empty() and not running and _look_at_horses(dt):
		return
	var nxt: int = ids[k]
	if crossing.is_empty() and k > 0:
		var tiles: Array = mgr.crossing_tiles(ids[k - 1], nxt)
		if not tiles.is_empty():
			if not mgr.crossing_clear(tiles):
				_waited += dt
				UnitKit.play(model, "wait")
				return
			crossing = tiles
	var target: Vector3 = mgr.astar.get_point_position(nxt)
	var sp: float = (D.PED_RUN_SPEED if running else speed) * D.TILE_M * dt
	if not crossing.is_empty():
		sp *= 1.3  # brisk across the road
	var dir := target - position
	dir.y = 0.0
	if dir.length() > 0.01:
		look_at(position + dir, Vector3.UP)
	position = position.move_toward(target, sp)
	if dt > 0.0:
		UnitKit.move_anim(model, "run" if running else "walk", sp / dt)
	if position.distance_to(target) < 0.02:
		k += 1
		crossing = []


## The horse carriage gallops past: stop and turn to it, some of them waving. True while watching it.
func _look_at_horses(dt: float) -> bool:
	var h: Node3D = mgr.horses_near(position)
	if h == null:
		_gaze_left = GAZE_TIME
		return false
	_gaze_left -= dt
	if _gaze_left <= 0.0:
		return false  # it is held up here: walk on
	var at := h.global_position
	at.y = position.y
	if at.distance_to(position) > 0.05:
		look_at(at, Vector3.UP)
	UnitKit.play(model, "wave" if ids[0] % 2 == 0 else "idle")
	return true


## Fire nearby: run for it. Route ahead closed off: find another way (or go inside).
func on_sim_tick() -> void:
	if leaving or k >= ids.size():
		return
	if not crossing.is_empty():
		return  # finish crossing first
	var here := cell()
	if not running and mgr.fire_near(here, D.PED_FIRE_FLEE):
		_stop_watching()
		running = true
		_reroute(here)
		return
	if watching.x >= 0:
		if _watch_left <= 0.0 or mgr.fire_dist(here, D.ONLOOK_MAX + 3) < 0:
			_stop_watching()  # it went out (or seen enough): walk on
		return
	if curious and not running:
		var d: int = mgr.fire_dist(here, D.ONLOOK_MAX)
		if d >= D.ONLOOK_MIN:
			watching = mgr.nearest_fire(here, D.ONLOOK_MAX)
			_watch_left = D.ONLOOK_TIME
			curious = false  # once per walk
			if films:
				_show_phone(true)
			return
	for j in range(k, ids.size()):
		if mgr.disabled.has(ids[j]):
			_reroute(Vector2i(-1, -1) if not running else here)
			return


func _stop_watching() -> void:
	watching = Vector2i(-1, -1)
	_show_phone(false)


## A phone held up at face height, screen lit (films the fire).
func _show_phone(on: bool) -> void:
	if on and phone == null:
		phone = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, 0.09, 0.012)
		phone.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.7, 0.85, 1.0)
		m.emission_enabled = true
		m.emission = Color(0.7, 0.85, 1.0)
		m.emission_energy_multiplier = 2.5
		phone.material_override = m
		phone.position = Vector3(0.08, 0.62 * model.scale.y, -0.16)
		add_child(phone)
	if phone:
		phone.visible = on


func _reroute(away: Vector2i) -> void:
	var from: int = ids[maxi(k - 1, 0)] if mgr.disabled.has(ids[k]) else ids[k]
	if mgr.disabled.has(from):
		leaving = true  # ducks into the nearest doorway
		return
	var p: PackedInt64Array = mgr.route_from(from, away)
	if p.is_empty():
		leaving = true
		return
	ids = p
	k = 0
