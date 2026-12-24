extends Node3D
## A civilian. Mobile victims walk to the nearest exit and can be cut off.
## Trapped victims lie injured and wait for a rescue crew. Crews carry victims
## out on a stretcher and put them down at the kerb, where they wait for the
## ambulance (WAITING), get loaded (LOADING), and count as saved.
## Body: a rigged civilian (UnitKit.CIVILIANS). Walking out they walk, cough in the
## smoke and run when the fire is right next to them; trapped ones wave for help or
## lie hurt (down), and lie down on the stretcher and while waiting for the ambulance.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")

enum Kind { MOBILE, TRAPPED }
enum St { ALIVE, CARRIED, WAITING, LOADING, SAVED, LOST }
const STRETCHER_HEIGHT := 0.47  # lying on the rescue crew's stretcher

var game: Node
var kind: int = Kind.MOBILE
var st: int = St.ALIVE
var cell := Vector2i.ZERO
var path: Array[Vector2i] = []
var danger := 0.0
var carried_by: Node3D = null
var cut_off := false
var speed := 1.2  # tiles per second
var label: Label3D               # "waiting for the ambulance" at the kerb
## Rescue beacon, the same for every victim who needs saving: a soft yellow column of light
## over the roof (or the ground) with a badge on top, and a glowing ring at its foot.
var beam: MeshInstance3D
var marker: MeshInstance3D        # the ring at the beam's foot
var badge: Sprite3D               # waving person on a cream disc, at the top of the beam
## The window nearest the victim (on a building wall facing the camera) flickers warm.
## Hidden when no such wall has a window there.
var window_glow: MeshInstance3D
var body: Node3D  # rigged civilian in everyday clothes (the shirt is the accent colour)
var hurt := false  # trapped and injured: lies down instead of waving
var shirt := Color.WHITE   # body accent colour
var scorched := false      # shirt shows the red heat warning right now
## Trapped in a crashed car: hidden inside it; a rescue crew has to cut them free for
## this many seconds before they can be lifted out.
var pinned := 0.0
## Waiting at a window this many storeys up (0: on the ground floor). From D.LADDER_STOREYS up only
## the ladder truck reaches them (PLAN.md P12 c): rescue crews leave them to it.
var storey := 0
var window := Vector3.ZERO  # world point on the window sill where they wait
var window_face := Vector3.ZERO  # outward facade direction at that window
var held := false           # stepping into or riding the ladder truck's basket: it moves them
## Waiting inside for a crew to tell them to leave (a gas leak's residents, gas_leak.gd): a mobile victim
## that stays put until this is cleared.
var stay_in := false
var voice_pitch := randf_range(0.93, 1.1)  # everyone sounds a little different
var _voice_left := randf_range(1.0, 5.0)   # seconds until they are next heard (_speak)
## Leaving by this tile first (the door a crew is at), then on to an exit; (-1, -1): straight to an exit.
var exit_via := Vector2i(-1, -1)
## Everyday clothes, the same for everyone: who needs saving shows by the beacon, not by a shirt colour.
const CIVILIAN_SHIRTS := [Color(0.36, 0.5, 0.72), Color(0.55, 0.35, 0.3), Color(0.3, 0.45, 0.32),
	Color(0.62, 0.58, 0.48), Color(0.4, 0.4, 0.45), Color(0.6, 0.5, 0.25)]


func setup(g: Node, k: int, c: Vector2i) -> void:
	game = g
	kind = k
	cell = c
	if game.grid.bld[game.grid.idx(c)] >= 0:
		position = game.town.indoor_spot(c)  # inside the walls, never on the sidewalk strip
	else:
		position = game.cell_to_world(c) + Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
	shirt = CIVILIAN_SHIRTS[randi() % CIVILIAN_SHIRTS.size()]
	body = UnitKit.make_rigged(UnitKit.CIVILIANS[randi() % UnitKit.CIVILIANS.size()], game.make_mat(shirt))
	body.scale = Vector3.ONE * randf_range(0.92, 1.08)
	add_child(body)
	body.rotation.y = randf_range(-PI, PI)
	# Trapped: half are hurt and lie on the floor, the others wave for help.
	hurt = kind == Kind.TRAPPED and randf() < 0.5
	_animate()
	label = Label3D.new()
	label.layers = D.LABEL_LAYER  # hidden in the menu city
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.01
	label.font_size = 48
	label.outline_size = 12
	label.position.y = 1.7
	label.modulate = Color(1, 1, 1, 0.85)
	add_child(label)
	_build_beacon()
	_update_label()


## Victims who need saving get a beacon that shows above roofs and through walls, and their
## window flickers. The meshes and materials are shared by every victim (see shared_parts).
func _build_beacon() -> void:
	var r := shared_parts()
	beam = _part(r.beam_mesh, r.beam_mat)
	marker = _part(r.ring_mesh, r.ring_mat)
	badge = Sprite3D.new()
	badge.texture = r.badge_tex
	badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge.no_depth_test = true
	badge.shaded = false
	badge.pixel_size = BADGE_SIZE / float(r.badge_tex.get_width())
	badge.render_priority = 1  # drawn over its own beam
	badge.top_level = true
	add_child(badge)
	window_glow = _part(r.glow_mesh, r.glow_mat)


func _part(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	m.visible = false
	add_child(m)
	return m


const BEACON_HEIGHT := 2.6   # metres of light column above the roof (or the ground)
const BADGE_SIZE := 1.2      # badge diameter in metres
const BEAM_RADIUS := 0.42    # metres, at the top of the column
const BEACON_YELLOW := Color(1.0, 0.82, 0.35)
const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, shadows_disabled, blend_mix;
uniform vec4 col : source_color;
instance uniform float pulse = 1.0;
void fragment() {
	// UV.y runs 0 at the top of the column to 1 at its foot: bright at the roof, fading upward.
	ALBEDO = col.rgb;
	// Clamped: pow() of a value just below 0 at the rim is NaN, which the night glow blooms white.
	float f = clamp(UV.y, 0.0, 1.0);
	ALPHA = col.a * pulse * f * f;
}
"""
## The frame every on-map badge shares (cream disc, ink outline, rescue-red ring): an open SVG, the
## picture and the closing tag follow.
const BADGE_FRAME := """<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
<circle cx="64" cy="64" r="58" fill="#fff8ec" stroke="#1a1020" stroke-width="8"/>
<circle cx="64" cy="64" r="46" fill="none" stroke="#e8251a" stroke-width="6"/>
"""
## The badge: a waving person in rescue red on that disc (canvas Round 27, F).
const BADGE_SVG := BADGE_FRAME + """<g transform="translate(30 30) scale(2.9)" stroke="#1a1020" stroke-linecap="round" stroke-linejoin="round">
<path d="M14.6 12.4 L19.4 4.6 M7.4 12.8 L4.6 18" stroke-width="4.2" fill="none"/>
<path d="M14.6 12.4 L19.4 4.6 M7.4 12.8 L4.6 18" stroke="#e8251a" stroke-width="2" fill="none"/>
<path d="M6 22 L7.2 12.6 Q11 10.4 14.8 12.6 L16 22 Z" fill="#e8251a" stroke-width="1.6"/>
<circle cx="11" cy="5" r="3.4" fill="#e8251a" stroke-width="1.6"/>
</g></svg>"""
static var _res := {}


## The beacon's meshes, materials and badge texture, built once and shared by every victim
## (and by cat calls, which wear the same beacon over the tree).
static func shared_parts() -> Dictionary:
	if not _res.is_empty():
		return _res
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = BEAM_RADIUS
	beam_mesh.bottom_radius = 0.2
	beam_mesh.height = 1.0
	beam_mesh.radial_segments = 12
	beam_mesh.cap_top = false
	beam_mesh.cap_bottom = false
	var sh := Shader.new()
	sh.code = BEAM_SHADER
	var beam_mat := ShaderMaterial.new()
	beam_mat.shader = sh
	beam_mat.set_shader_parameter("col", Color(BEACON_YELLOW, 0.6))
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.45
	ring_mesh.outer_radius = 0.58
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 4
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(BEACON_YELLOW, 0.8)
	ring_mat.no_depth_test = true
	var img := Image.new()
	img.load_svg_from_string(BADGE_SVG, 1.0)
	img.generate_mipmaps()
	var glow_mesh := QuadMesh.new()
	glow_mesh.size = Vector2.ONE  # scaled to each window's glass
	var glow_mat := StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_mat.albedo_color = Color(1.0, 0.76, 0.35, 0.8)
	glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_res = {"beam_mesh": beam_mesh, "beam_mat": beam_mat, "ring_mesh": ring_mesh, "ring_mat": ring_mat,
		"badge_tex": ImageTexture.create_from_image(img),
		"glow_mesh": glow_mesh, "glow_mat": glow_mat}
	return _res


## Out of the heat: the red warning off, their own shirt again.
func _clear_scorched() -> void:
	if scorched:
		scorched = false
		UnitKit.set_accent(body, game.make_mat(shirt))


## Pick the animation for the current state (mps: walking speed in metres per second).
func _animate(mps := 0.0) -> void:
	if held:
		return  # the ladder truck plays their walk and stand (ladder_job.gd)
	var anim := "idle"
	if st == St.CARRIED or st == St.WAITING or st == St.LOADING:
		anim = "down"
	elif st != St.ALIVE:
		return
	elif kind == Kind.TRAPPED:
		anim = "down" if hurt else "wave"
	elif cut_off:
		anim = "wave"
	elif mps > 0.0:
		var g = game.grid
		if _fire_next_to():
			anim = "run"
		elif g.intensity[g.idx(cell)] > 0.0 or (g.bld[g.idx(cell)] >= 0 and _building_burning()):
			anim = "cough"
		else:
			anim = "walk"
	if anim in ["walk", "run", "cough"]:
		UnitKit.move_anim(body, anim, mps)
	else:
		UnitKit.play(body, anim)


func _fire_next_to() -> bool:
	var g = game.grid
	for d in g.DIRS:
		var n: Vector2i = cell + d
		if g.in_bounds(n) and g.intensity[g.idx(n)] > 0.0:
			return true
	return false


func _building_burning() -> bool:
	var g = game.grid
	for t in g.building_tiles[g.bld[g.idx(cell)]]:
		if g.intensity[g.idx(t)] > 0.0:
			return true
	return false


## Stuck in a wreck: out of sight in the car until a crew has cut them free.
func pin_in_wreck(t: float) -> void:
	pinned = t
	body.visible = false
	_update_label()


## Caught inside when a gas leak goes off (gas_leak.gd): from waiting to leave to trapped, waiting for a
## rescue crew (with the beacon, like any trapped victim).
func trap() -> void:
	stay_in = false
	exit_via = Vector2i(-1, -1)
	kind = Kind.TRAPPED
	cut_off = false
	path.clear()
	hurt = randf() < 0.5
	_animate()
	_update_label()


## Only the ladder truck can reach them.
func needs_ladder() -> bool:
	return storey > 0 and st == St.ALIVE


## Inside a building and waiting to be brought out, not at a window yet: the ladder truck can have them
## come to one (go_to_window).
func can_come_to_window() -> bool:
	return storey == 0 and needs_rescue() and pinned <= 0.0 and not held and game.grid.bld[game.grid.idx(cell)] >= 0


## The ladder truck is about to fetch them: they show up at the window of tile c (in their building),
## `s` storeys up on the wall facing `face`, and wait there for the basket.
func go_to_window(c: Vector2i, s: int, face: Vector3) -> void:
	kind = Kind.TRAPPED  # someone cut off stops looking for a way out
	cut_off = false
	path.clear()
	cell = c
	set_high(s, face)


## World point on the sill of the window `s` storeys up in tile c's wall facing `face`.
func window_at(c: Vector2i, s: int, face: Vector3) -> Vector3:
	var inset: float = game.town.wall_inset(c, Vector2i(roundi(face.x), roundi(face.z)))
	return game.cell_to_world(c) + face * (game.TILE * 0.5 - inset - 0.12) + Vector3(0.0, (s - 1) * game.FLOOR_HEIGHT, 0.0)


## Put this trapped person at a window `s` storeys up: they stand on the sill of tile `cell`'s
## outside wall facing `face` (a unit vector), waving.
func set_high(s: int, face: Vector3) -> void:
	storey = s
	hurt = false
	window_face = face
	window = window_at(cell, s, face)
	position = window
	body.rotation.y = atan2(-face.x, -face.z)  # models face -Z
	_animate()
	_update_label()


func is_active() -> bool:
	return st == St.ALIVE


## Out of the building and alive: no longer at risk of the fire spreading to them inside.
func is_out() -> bool:
	return st == St.WAITING or st == St.LOADING


func pick_up(by: Node3D) -> void:
	st = St.CARRIED
	carried_by = by
	label.text = ""
	_update_label()
	# Onto the stretcher, lying along the carry direction.
	pinned = 0.0
	body.visible = true
	_clear_scorched()
	body.rotation = Vector3.ZERO
	body.position = Vector3.ZERO
	_animate()
	advance(0.0)


## The ambulance has them: no longer at risk, label off.
func begin_loading() -> void:
	st = St.LOADING
	_update_label()


## The crew put the victim down outside, on tile c: wait there for the ambulance.
## Laid down on tile c (at world point `at`, the sidewalk beside it, if given), lying
## along heading `yaw` (main.kerb_place: along the kerb) or at random.
func put_down(c: Vector2i, at = null, yaw = null) -> void:
	st = St.WAITING
	carried_by = null
	cell = c
	danger = 0.0
	position = at if at is Vector3 else game.cell_to_world(c) + Vector3(randf_range(-0.35, 0.35), 0, randf_range(-0.35, 0.35))
	if yaw is float:
		rotation.y = yaw
		body.rotation.y = 0.0
	else:
		rotation.y = randf_range(-PI, PI)
	_animate()
	_update_label()


func passable(c: Vector2i) -> bool:
	return game.grid.heat(c) < D.VICTIM_MAX_HEAT


func on_sim_tick() -> void:
	if st != St.ALIVE:
		return
	var b: int = game.grid.bld[game.grid.idx(cell)]
	if b >= 0 and game.grid.building_destroyed[b]:
		game.on_victim_lost(self, tr("radio.victim_lost.collapse") % game.grid.building_names[b])
		return
	if stay_in:
		path.clear()
		_update_label()
		return
	if kind == Kind.MOBILE:
		if game.grid.exit_set.has(cell):
			game.on_victim_saved(self, false)
			return
		if exit_via == cell:
			exit_via = Vector2i(-1, -1)  # out of the door: on to safety
		var goals: Dictionary = {exit_via: true} if exit_via.x >= 0 else game.grid.exit_set
		path = game.grid.bfs_path(cell, goals, passable)
		if path.is_empty() and exit_via.x >= 0:
			exit_via = Vector2i(-1, -1)  # the door is cut off: any way out
			path = game.grid.bfs_path(cell, game.grid.exit_set, passable)
		cut_off = path.is_empty()
		if not path.is_empty():
			path.remove_at(0)
	_update_label()


func needs_rescue() -> bool:
	return st == St.ALIVE and (kind == Kind.TRAPPED or cut_off)


func _update_label() -> void:
	# Victims who need saving show the beacon instead of words (_place_marker).
	label.text = tr("label.victim.waiting_ambulance") if st == St.WAITING else ""
	_place_marker()


## The beacon stands on the roof when the victim is inside a building (on the ground otherwise),
## so it can be seen and right-clicked from the isometric camera. Every victim who needs saving
## gets the same one: trapped, cut off, pinned in a wreck, up at a window, or waiting inside a gas leak.
func _place_marker() -> void:
	if beam == null or not is_inside_tree():
		return
	var show := needs_rescue() or (stay_in and st == St.ALIVE)
	beam.visible = show
	marker.visible = show
	badge.visible = show
	var i: int = game.grid.idx(cell)
	var inside: bool = game.grid.bld[i] >= 0
	var top: float = game._tile_top(i) if inside else 0.0
	label.position.y = top + 1.3
	var win := _window() if show and inside else {}
	window_glow.visible = not win.is_empty()
	if window_glow.visible:
		# Just in front of the glass, the size of the window.
		window_glow.global_transform = Transform3D(Basis.looking_at(-win.face, Vector3.UP)
			.scaled(Vector3(win.size.x, win.size.y, 1.0)), win.centre + win.face * 0.01)
	if not show:
		return
	var at := Vector3(global_position.x, top, global_position.z)
	beam.scale = Vector3(1, BEACON_HEIGHT, 1)
	beam.global_position = at + Vector3(0, BEACON_HEIGHT * 0.5, 0)
	marker.global_position = at + Vector3(0, 0.08, 0)
	badge.global_position = at + Vector3(0, BEACON_HEIGHT + BADGE_SIZE * 0.5, 0)


## The window nearest the victim on an outside wall of their building that faces the camera,
## on their floor (the ground floor while inside; their own window when they wait up high):
## {centre, size, face} from town_builder.windows_at. Empty when no such window is in view.
func _window() -> Dictionary:
	var g = game.grid
	var s := maxi(storey - 1, 0)
	if storey > 0:
		return _nearest_window(game.town.windows_at(cell, Vector2i(roundi(window_face.x), roundi(window_face.z)), s))
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return {}
	var to_cam := cam.global_transform.basis.z
	var b: int = g.bld[g.idx(cell)]
	var wins := []
	for t: Vector2i in g.building_tiles[b]:
		for d in g.DIRS:
			var n: Vector2i = t + d
			if (g.in_bounds(n) and g.bld[g.idx(n)] == b) or Vector3(d.x, 0, d.y).dot(to_cam) < 0.05:
				continue
			wins.append_array(game.town.windows_at(t, d, s))
	return _nearest_window(wins)


func _nearest_window(wins: Array) -> Dictionary:
	var best := {}
	var best_d := INF
	for w: Dictionary in wins:
		var dist := global_position.distance_squared_to(w.centre)
		if dist < best_d:
			best_d = dist
			best = w
	return best


func _pulse() -> void:
	if beam == null or not beam.visible:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var p := 0.5 + 0.5 * sin(t * 4.0)
	beam.set_instance_shader_parameter("pulse", 0.7 + 0.3 * p)
	marker.scale = Vector3.ONE * (0.85 + 0.3 * p)
	badge.global_position.y += sin(t * 3.9) * 0.08  # gentle bob
	if window_glow.visible:
		window_glow.transparency = 0.15 + 0.35 * (0.5 + 0.5 * sin(t * 5.7) * sin(t * 2.3))  # flicker


func _process(delta: float) -> void:
	if not game.manual_step:
		advance(delta)
		_place_marker()
		_pulse()


const CALL_GAP := Vector2(9.0, 18.0)   # seconds between two calls of someone waiting for help
const COUGH_GAP := Vector2(3.0, 6.0)   # ... between two coughs of someone walking out through the smoke


## What a person in danger lets hear: a friendly call while they wait to be fetched (a cough when they are
## hurt), coughing on the way out of a burning house.
func _speak(dt: float) -> void:
	_voice_left -= dt
	if _voice_left > 0.0 or st != St.ALIVE:
		return
	var waits := needs_rescue()
	var i: int = game.grid.idx(cell)
	if not waits and (path.is_empty() or not (game.grid.intensity[i] > 0.0 or (game.grid.bld[i] >= 0 and _building_burning()))):
		return
	if game.audio.voice("help_call" if waits and not hurt else "cough", global_position, voice_pitch):
		var gap := CALL_GAP if waits else COUGH_GAP
		_voice_left = randf_range(gap.x, gap.y)


## One simulation step. Called per frame, or directly by the test runner.
func advance(delta: float) -> void:
	if held:
		return  # the ladder truck moves them (ladder_job.gd)
	if st == St.CARRIED and is_instance_valid(carried_by):
		position = carried_by.position + Vector3(0, STRETCHER_HEIGHT, 0)
		rotation.y = carried_by.rotation.y
		return
	if (st != St.ALIVE and st != St.WAITING) or not game.is_playing():
		return
	_speak(delta)
	if game.grid.heat(cell) > D.VICTIM_HARM_HEAT:
		danger += delta
		if not scorched:
			scorched = true
			UnitKit.set_accent(body, game.make_mat(Color(1, 0.2, 0.1), true))
	else:
		danger = maxf(0.0, danger - delta * 0.5)
		_clear_scorched()
	if kind == Kind.TRAPPED and danger > 0.0 and not hurt:
		hurt = true  # the heat got them: down on the floor
	if danger > D.VICTIM_DEATH_TIME:
		game.on_victim_lost(self, tr("radio.victim_lost.fire"))
		return
	if st != St.ALIVE or kind != Kind.MOBILE or path.is_empty():
		_animate()
		return
	var next: Vector2i = path[0]
	var target: Vector3 = game.cell_to_world(next)
	var step := target - position
	if Vector2(step.x, step.z).length() > 0.01:
		body.rotation.y = atan2(-step.x, -step.z)  # models face -Z
	position = position.move_toward(target, speed * game.tile_size * delta)
	_animate(speed * game.tile_size)
	if position.distance_to(target) < 0.05:
		cell = next
		path.remove_at(0)
		if game.grid.exit_set.has(cell):
			game.on_victim_saved(self, false)
