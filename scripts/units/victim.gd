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
## A white towel waved out of the window nearest the victim (a building wall facing out),
## with the window glowing warm behind it. Hidden when there is no wall to wave from.
var towel: MeshInstance3D
var window_glow: MeshInstance3D
var body: Node3D  # rigged civilian; the shirt (accent) shows the status colour
var hurt := false  # trapped and injured: lies down instead of waving
var status_col := Color.WHITE
var shirt := Color.WHITE   # body accent colour
var shirt_glow := true     # only trapped victims wear the glowing status shirt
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
## Leaving by this tile first (the door a crew is at), then on to an exit; (-1, -1): straight to an exit.
var exit_via := Vector2i(-1, -1)
const RESCUED_SHIRT := Color(0.36, 0.5, 0.72)  # plain (not glowing) once a crew has them
## Everyday clothes for civilians walking out on their own (not glowing).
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
	var col := Color(0.2, 0.9, 0.4) if kind == Kind.MOBILE else Color(1.0, 0.3, 0.9)
	status_col = col
	shirt = col
	if kind == Kind.MOBILE:
		shirt = CIVILIAN_SHIRTS[randi() % CIVILIAN_SHIRTS.size()]
		shirt_glow = false
	body = UnitKit.make_rigged(UnitKit.CIVILIANS[randi() % UnitKit.CIVILIANS.size()], game.make_mat(shirt, shirt_glow))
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


## Victims who need saving get a beacon that shows above roofs and through walls, and a towel at
## the window. The meshes and materials are shared by every victim (see shared_parts).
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
	towel = _part(r.towel_mesh, r.towel_mat)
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
const BEACON_YELLOW := Color(1.0, 0.82, 0.35)
const TOWEL_SIZE := Vector2(0.6, 0.6)  # metres, width by drop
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
## A terry towel shaken out over the window sill: its top edge rests on the sill and swings
## sideways, the swing running down the cloth as a wave while the lower part billows out from
## the wall. Lit (the folds catch the light) with a little emission so it still reads at night.
const TOWEL_SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform vec4 col : source_color;
uniform vec4 stripe_col : source_color;
uniform vec2 size = vec2(0.6, 0.6);  // the QuadMesh size, to turn UV slopes into metres
varying float phase;

// How far the cloth stands out from the wall (local z) at uv; UV.y runs 0 at the sill to 1 at the hem.
float billow(vec2 uv, float t) {
	float free = uv.y;
	return free * (0.05
		+ 0.07 * sin(t * 5.0 - uv.y * 4.0)
		+ 0.025 * sin(t * 9.0 + uv.x * 7.0 - uv.y * 6.0));
}

void vertex() {
	// Each victim shakes their towel out of step with the others.
	phase = dot(NODE_POSITION_WORLD.xz, vec2(1.7, 2.3));
	float t = TIME + phase;
	VERTEX.z += billow(UV, t);
	// Shaken from inside: the sill edge slides sideways and the lower cloth follows a beat later.
	VERTEX.x += sin(t * 5.0 - UV.y * 2.5) * 0.05 * (0.4 + UV.y);
	// The hem flutters.
	VERTEX.y += sin(t * 9.0 + UV.x * 7.0) * 0.02 * UV.y * UV.y;
	// Normal from the billow's slope (central differences), so the folds shade.
	const float EPS = 0.02;
	float dzdu = (billow(UV + vec2(EPS, 0.0), t) - billow(UV - vec2(EPS, 0.0), t)) / (2.0 * EPS);
	float dzdv = (billow(UV + vec2(0.0, EPS), t) - billow(UV - vec2(0.0, EPS), t)) / (2.0 * EPS);
	// UV.y grows downward while VERTEX.y grows upward, hence the sign on the second slope.
	NORMAL = normalize(vec3(-dzdu / size.x, dzdv / size.y, 1.0));
}

void fragment() {
	vec2 uv = UV;
	// Fringe: the hem ends in short tassels.
	if (uv.y > 0.94 && fract(uv.x * 22.0) > 0.55) {
		discard;
	}
	vec3 c = col.rgb;
	// Two woven stripes above the hem and a darker hem band at the sill, like a bath towel.
	float stripes = step(0.74, uv.y) * step(uv.y, 0.79) + step(0.83, uv.y) * step(uv.y, 0.85);
	c = mix(c, stripe_col.rgb, stripes);
	c *= 1.0 - 0.08 * step(uv.y, 0.06);
	// Terry loops: a soft ribbing across the cloth.
	c *= 0.97 + 0.03 * sin(uv.y * 90.0);
	ALBEDO = c;
	ROUGHNESS = 1.0;
	EMISSION = c * 0.4;
}
"""
## The badge: a waving person in rescue red on a cream disc with an ink outline (canvas Round 27, F).
const BADGE_SVG := """<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
<circle cx="64" cy="64" r="58" fill="#fff8ec" stroke="#1a1020" stroke-width="8"/>
<circle cx="64" cy="64" r="46" fill="none" stroke="#e8251a" stroke-width="6"/>
<g transform="translate(30 30) scale(2.9)" stroke="#1a1020" stroke-linecap="round" stroke-linejoin="round">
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
	beam_mesh.top_radius = 0.42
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
	var towel_mesh := QuadMesh.new()
	towel_mesh.size = TOWEL_SIZE
	towel_mesh.center_offset = Vector3(0.0, -TOWEL_SIZE.y * 0.5, 0.0)  # hangs from its top edge
	towel_mesh.subdivide_width = 8
	towel_mesh.subdivide_depth = 12
	var tsh := Shader.new()
	tsh.code = TOWEL_SHADER
	var towel_mat := ShaderMaterial.new()
	towel_mat.shader = tsh
	towel_mat.set_shader_parameter("col", Color(0.9, 0.89, 0.85))  # under the glow threshold
	towel_mat.set_shader_parameter("stripe_col", Color(0.55, 0.72, 0.86))
	towel_mat.set_shader_parameter("size", TOWEL_SIZE)
	var glow_mesh := QuadMesh.new()
	glow_mesh.size = Vector2(0.6, 0.7)
	var glow_mat := StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_mat.albedo_color = Color(1.0, 0.76, 0.35, 0.8)
	glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_res = {"beam_mesh": beam_mesh, "beam_mat": beam_mat, "ring_mesh": ring_mesh, "ring_mat": ring_mat,
		"badge_tex": ImageTexture.create_from_image(img), "towel_mesh": towel_mesh, "towel_mat": towel_mat,
		"glow_mesh": glow_mesh, "glow_mat": glow_mat}
	return _res


## Rescued: the glowing status shirt (pink = trapped, green = walking out) has done
## its job; a plain shirt from here on, so the patient doesn't glow on the stretcher.
func _set_rescued_look() -> void:
	shirt = RESCUED_SHIRT
	shirt_glow = false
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
## rescue crew (the glowing pink shirt and the beacon, like any trapped victim).
func trap() -> void:
	stay_in = false
	exit_via = Vector2i(-1, -1)
	kind = Kind.TRAPPED
	cut_off = false
	path.clear()
	hurt = randf() < 0.5
	status_col = Color(1.0, 0.3, 0.9)
	shirt = status_col
	shirt_glow = true
	UnitKit.set_accent(body, game.make_mat(shirt, shirt_glow))
	_animate()
	_update_label()


## Only the ladder truck can reach them.
func needs_ladder() -> bool:
	return storey > 0 and st == St.ALIVE


## Put this trapped person at a window `s` storeys up: they stand on the sill of tile `cell`'s
## outside wall facing `face` (a unit vector), waving.
func set_high(s: int, face: Vector3) -> void:
	storey = s
	hurt = false
	window_face = face
	var inset: float = game.town.wall_inset(cell, Vector2i(roundi(face.x), roundi(face.z)))
	window = game.cell_to_world(cell) + face * (game.TILE * 0.5 - inset - 0.12) + Vector3(0.0, (s - 1) * game.FLOOR_HEIGHT, 0.0)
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
	_set_rescued_look()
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
	var spot := _window_spot() if show and inside else {}
	towel.visible = not spot.is_empty()
	window_glow.visible = towel.visible
	if not show:
		return
	var at := Vector3(global_position.x, top, global_position.z)
	beam.scale = Vector3(1, BEACON_HEIGHT, 1)
	beam.global_position = at + Vector3(0, BEACON_HEIGHT * 0.5, 0)
	marker.global_position = at + Vector3(0, 0.08, 0)
	badge.global_position = at + Vector3(0, BEACON_HEIGHT + BADGE_SIZE * 0.5, 0)
	if towel.visible:
		_place_towel(spot.tile, spot.face)


## The window nearest the victim on an outside wall of their building that faces the camera
## ({tile, face}; their own window when they wait up high). Empty when no such wall is in view.
func _window_spot() -> Dictionary:
	if storey > 0:
		return {"tile": cell, "face": window_face}
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return {}
	var to_cam := cam.global_transform.basis.z
	var g = game.grid
	var b: int = g.bld[g.idx(cell)]
	var best := {}
	var best_d := INF
	for t: Vector2i in g.building_tiles[b]:
		for d in g.DIRS:
			var n: Vector2i = t + d
			var f := Vector3(d.x, 0, d.y)
			if (g.in_bounds(n) and g.bld[g.idx(n)] == b) or f.dot(to_cam) < 0.05:
				continue
			var dist := global_position.distance_squared_to(game.cell_to_world(t) + f * game.TILE * 0.5)
			if dist < best_d:
				best_d = dist
				best = {"tile": t, "face": f}
	return best


## The window on wall `face` of building tile `t`, on the victim's floor (the ground floor while inside).
func _place_towel(t: Vector2i, face: Vector3) -> void:
	var c := Vector2i(roundi(face.x), roundi(face.z))
	var wall: float = game.TILE * 0.5 - game.town.wall_inset(t, c)
	var base: Vector3 = game.cell_to_world(t) + face * wall
	var side := Vector3(-face.z, 0, face.x)
	# Sideways towards the victim (up high they stand right at their window).
	base += side * clampf((global_position - base).dot(side), -game.TILE * 0.3, game.TILE * 0.3)
	base.y = maxi(storey - 1, 0) * game.FLOOR_HEIGHT + game.FLOOR_HEIGHT * 0.6
	window_glow.global_position = base + face * 0.03
	window_glow.global_transform.basis = Basis.looking_at(-face, Vector3.UP)
	# Hung over the sill (the bottom edge of the window glow), its face turned out from the wall.
	towel.global_position = base + face * 0.13 - Vector3(0, 0.3, 0)  # clear of the sill ledge
	towel.global_transform.basis = Basis(Vector3.UP.cross(face), Vector3.UP, face)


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
	if game.grid.heat(cell) > D.VICTIM_HARM_HEAT:
		danger += delta
		if not scorched:
			scorched = true
			UnitKit.set_accent(body, game.make_mat(Color(1, 0.2, 0.1), true))
	else:
		danger = maxf(0.0, danger - delta * 0.5)
		if scorched:
			scorched = false
			UnitKit.set_accent(body, game.make_mat(shirt, shirt_glow))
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
