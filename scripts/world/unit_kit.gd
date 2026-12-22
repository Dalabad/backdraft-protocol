extends RefCounted
## Unit models made in Blender (tools/blender/make_units_kit.py -> assets/units/units_kit.glb):
## engine, hose_crew, hose_nozzle, rescue_crew, rescue_carry (stretcher team), civilian, civilian_wave,
## victim_down (injured, lying), ambulance, fire_station, hospital. All face -Z (the station's bays open to +X).
## Colours are set here per part (the Blender material name); the "accent" part is recoloured
## per unit: agent colour on engines and hoses, status colour on civilians' shirts.
## The crews (hose_crew, rescue_crew, rescue_carry) and civilians (civ_a/b/c) are rigged: make_rigged() gives a Node3D with the
## skinned model and an AnimationPlayer "Anim" holding looping "idle" and "walk" (one walk cycle = 1 s).

const D = preload("res://scripts/core/game_data.gd")
const KIT_PATH := "res://assets/units/units_kit.glb"
const PART_COLORS := {
	"red": Color(0.8, 0.08, 0.06), "white": Color(0.95, 0.95, 0.95), "chrome": Color(0.8, 0.8, 0.82),
	"metal": Color(0.3, 0.27, 0.24), "dark": Color(0.1, 0.1, 0.11), "tire": Color(0.06, 0.06, 0.06),
	"glass": Color(0.15, 0.2, 0.28), "gear": Color(0.72, 0.58, 0.3), "reflect": Color(0.85, 0.9, 0.55),
	"hivis": Color(1.0, 0.78, 0.08), "skin": Color(0.86, 0.66, 0.5), "hair": Color(0.2, 0.14, 0.1),
	"pants": Color(0.2, 0.25, 0.38), "shoes": Color(0.12, 0.1, 0.09), "medic": Color(0.85, 0.1, 0.1),
	"light": Color(1.0, 0.15, 0.1), "lamp": Color(1.0, 0.95, 0.8),
	"brick": Color(0.55, 0.2, 0.15), "concrete": Color(0.62, 0.62, 0.6), "roofing": Color(0.22, 0.22, 0.24),
	"ems": Color(0.1, 0.35, 0.85), "soot": Color(0.15, 0.13, 0.12), "door": Color(0.8, 0.82, 0.84),
	"hair_blond": Color(0.72, 0.58, 0.32), "hair_grey": Color(0.62, 0.6, 0.58),
	"jeans": Color(0.3, 0.42, 0.6), "khaki": Color(0.5, 0.45, 0.33),
	"amber": Color(1.0, 0.55, 0.05), "board": Color(1.0, 0.45, 0.05),
	"brick_old": Color(0.45, 0.17, 0.1), "stone": Color(0.78, 0.74, 0.66), "wood": Color(0.55, 0.33, 0.15),
	"planks": Color(0.79, 0.54, 0.29), "barn_red": Color(0.82, 0.13, 0.09), "roof_red": Color(0.7, 0.19, 0.12),
	"suit": Color(0.16, 0.16, 0.19), "suit_stripe": Color(1.0, 0.82, 0.2), "helmet": Color(1.0, 0.82, 0.23),
	"panel": Color(0.84, 0.86, 0.89), "glass_blue": Color(0.42, 0.64, 0.86), "glass_frosted": Color(0.42, 0.64, 0.86), "anthracite": Color(0.23, 0.26, 0.32),
	"brass": Color(0.86, 0.62, 0.2), "spoke": Color(0.5, 0.07, 0.05), "hay": Color(0.88, 0.7, 0.28), "straw": Color(0.6, 0.45, 0.24), "leather": Color(0.2, 0.11, 0.06),
	"neon": Color(0.8, 0.95, 0.1), "neon_red": Color(1.0, 0.26, 0.14),
}
## Rigged civilians (pedestrians and victims): one person each, three looks. Besides idle and
## walk they have run, wait (at the kerb), wave (calling for help), cough (walking out of smoke)
## and down (lying injured on the back, head toward +Z, centred on the origin).
const CIVILIANS := ["civ_a", "civ_b", "civ_c"]
const EMISSIVE := ["light", "lamp", "reflect", "amber", "suit_stripe"]
const METALLIC := ["chrome", "metal", "brass"]

static var _meshes := {}  # name -> Mesh
static var _origins := {} # name -> where the kit placed the model (its pivot, for parts drawn around one)
static var _mats := {}    # part -> Material
static var _vmats := {}   # vehicle part (or "paint|<colour>") -> ShaderMaterial of VEHICLE_SHADER
static var _rigs := {}    # rigged model name -> PackedScene of its "<name>_rig" node (Skeleton3D + skinned mesh)
static var _anims := {}   # rigged model name -> AnimationLibrary ("idle", "walk")

## Vehicles (models whose name starts with one of these) get VEHICLE_SHADER on the parts in
## VEHICLE_LOOK; their other parts, and every other model, keep the plain part materials.
const VEHICLE_SHADER := preload("res://shaders/vehicle.gdshader")
const WHEEL_SHADER := preload("res://shaders/vehicle_wheels.gdshader")   # parts wheels are made of
const LIGHTS_SHADER := preload("res://shaders/vehicle_lights.gdshader")  # part "light"
const WHEEL_PARTS := ["tire", "dark", "chrome", "metal", "spoke"]  # as in make_units_kit.py mark_motion()
const VEHICLE_MODELS := ["engine", "ladder", "carrier", "crew_van", "ambulance", "tow_truck", "car_", "heli"]
## Part -> [kind (see vehicle.gdshader), roughness, road grime, fluorescent glow].
const VEHICLE_LOOK := {
	"red": [0, 0.35, 0.5, 0.0], "white": [0, 0.35, 0.5, 0.0], "medic": [0, 0.35, 0.3, 0.0],
	"anthracite": [0, 0.45, 0.3, 0.0], "neon": [0, 0.4, 0.25, 0.3], "neon_red": [0, 0.4, 0.25, 0.25],
	"chrome": [1, 0.28, 0.0, 0.0], "metal": [1, 0.45, 0.0, 0.0], "glass": [2, 0.05, 0.0, 0.0],
	"brass": [1, 0.3, 0.0, 0.0], "spoke": [0, 0.5, 0.4, 0.0],
	"tire": [3, 0.85, 0.0, 0.0], "hivis": [4, 0.45, 0.0, 0.0], "dark": [5, 0.7, 0.0, 0.0],
}

## Metres walked per walk cycle (two steps) at playback speed 1.
const WALK_CYCLE_M := 1.6
## Same for the run cycle (longer strides).
const RUN_CYCLE_M := 2.6


static func _load() -> void:
	if not _meshes.is_empty():
		return
	var root := (load(KIT_PATH) as PackedScene).instantiate()
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		_meshes[String(mi.name)] = (mi as MeshInstance3D).mesh
		if mi.get_parent() == root:
			_origins[String(mi.name)] = mi.position
	for c in root.get_children():
		var cn := String(c.name)
		if cn.ends_with("_rig"):
			for d in c.find_children("*", "", true, false):
				d.owner = c
			var ps := PackedScene.new()
			ps.pack(c)
			_rigs[cn.trim_suffix("_rig")] = ps
	var ap := root.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap:
		for an in ap.get_animation_list():  # "<model>_idle", "<model>_walk"
			for model in _rigs:
				if String(an).begins_with(model + "_"):
					if not _anims.has(model):
						_anims[model] = AnimationLibrary.new()
					var a := ap.get_animation(an).duplicate() as Animation
					a.loop_mode = Animation.LOOP_LINEAR
					# The exporter adds rest-pose tracks for the other rigs: keep only this one's.
					for t in range(a.get_track_count() - 1, -1, -1):
						if not String(a.track_get_path(t)).begins_with(model + "_rig/"):
							a.remove_track(t)
					(_anims[model] as AnimationLibrary).add_animation(String(an).trim_prefix(model + "_"), a)
	root.free()


## Patterned walls and roofs: a grid of cells (bricks, boards or roof tiles) with lines
## between them, laid in world space so they line up across neighbouring pieces (no UVs
## needed), a little colour change cell to cell. walls_only: flat (upward) faces stay plain.
const BRICK_SHADER := """shader_type spatial;
uniform vec3 colour : source_color;
uniform vec3 mortar : source_color;
uniform vec2 cell_size = vec2(0.24, 0.09);
uniform vec2 line_w = vec2(0.06, 0.12);
uniform float walls_only = 1.0;
uniform float stagger = 0.5;
varying vec3 wpos;
varying vec3 wnrm;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec3 n = abs(wnrm);
	// Along the wall and up it; roofs and floors (facing up) get no bricks.
	float along = n.x > n.z ? wpos.z : wpos.x;
	vec2 b = vec2(along / cell_size.x, wpos.y / cell_size.y);
	float row = floor(b.y);
	b.x += mod(row, 2.0) * stagger;
	vec2 cell = floor(b);
	vec2 f = fract(b);
	float line = step(f.x, line_w.x) + step(f.y, line_w.y);
	float shade = 0.88 + 0.24 * hash(cell);
	vec3 c = colour * shade;
	float wall = max(step(n.y, 0.5), 1.0 - walls_only);
	ALBEDO = mix(colour, mix(c, mortar, clamp(line, 0.0, 1.0) * 0.55), wall);
	ROUGHNESS = 0.85;
}
"""
## Part -> [cell size, line widths, walls only, stagger, line colour (times the part colour)].
const PATTERN_PARTS := {
	"brick": [Vector2(0.24, 0.09), Vector2(0.06, 0.12), 1.0, 0.5, Vector3(1.25, 1.18, 1.09)],
	"brick_old": [Vector2(0.24, 0.09), Vector2(0.06, 0.12), 1.0, 0.5, Vector3(1.25, 1.18, 1.09)],
	"planks": [Vector2(0.15, 1000.0), Vector2(0.07, 0.0), 1.0, 0.0, Vector3(0.45, 0.4, 0.38)],
	"roof_red": [Vector2(0.2, 0.09), Vector2(0.05, 0.18), 0.0, 0.5, Vector3(0.55, 0.5, 0.5)],
	"panel": [Vector2(1.0, 0.45), Vector2(0.012, 0.03), 1.0, 0.0, Vector3(0.72, 0.73, 0.76)],
}


static func _part_mat(part: String) -> Material:
	if _mats.has(part):
		return _mats[part]
	if PATTERN_PARTS.has(part):
		var pat: Array = PATTERN_PARTS[part]
		var col: Color = PART_COLORS[part]
		var k: Vector3 = pat[4]
		var sm := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = BRICK_SHADER
		sm.shader = sh
		sm.set_shader_parameter("colour", col)
		sm.set_shader_parameter("mortar", Color(col.r * k.x, col.g * k.y, col.b * k.z))
		sm.set_shader_parameter("cell_size", pat[0])
		sm.set_shader_parameter("line_w", pat[1])
		sm.set_shader_parameter("walls_only", pat[2])
		sm.set_shader_parameter("stagger", pat[3])
		_mats[part] = sm
		return sm
	var m := StandardMaterial3D.new()
	var c: Color = PART_COLORS.get(part, Color(1, 0, 1))
	if part in UNIFORM_PARTS:
		c = _uniform_color(part)
	m.albedo_color = c
	m.roughness = 0.75
	if part in METALLIC:
		m.metallic = 0.6
		m.roughness = 0.35
	if part in ["glass", "glass_blue", "glass_frosted"]:
		m.roughness = 0.1
	if part in ["glass_blue", "glass_frosted"]:
		m.metallic = 0.3
	if part == "glass_blue":
		_glass_look(m)
	if part in EMISSIVE:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 0.4 if part in ["reflect", "suit_stripe"] else 2.0
	_mats[part] = m
	return m


## The crews' uniform (D.UNIFORMS id): every crew's "suit", "suit_stripe" and "helmet" parts
## share one material each, so a new pick shows at once on every crew in the town.
const UNIFORM_PARTS := {"suit": "suit", "suit_stripe": "stripe", "helmet": "helmet"}
static var uniform := "black"


static func set_uniform(id: String) -> void:
	if not D.UNIFORMS.has(id):
		id = "black"
	uniform = id
	for part in UNIFORM_PARTS:
		if _mats.has(part):
			var m := _mats[part] as StandardMaterial3D
			m.albedo_color = _uniform_color(part)
			if part == "suit_stripe":
				m.emission = m.albedo_color


static func _uniform_color(part: String) -> Color:
	var u: Dictionary = D.UNIFORMS.get(uniform, D.UNIFORMS.black)
	return u[UNIFORM_PARTS[part]]


## See-through glass (glass_blue: the modern station's office band and doors) on the
## higher quality settings (settings.gd QUALITY clear_glass); tinted and solid otherwise.
static var clear_glass := false


static func set_clear_glass(on: bool) -> void:
	clear_glass = on
	if _mats.has("glass_blue"):
		_glass_look(_mats["glass_blue"])


static func _glass_look(m: StandardMaterial3D) -> void:
	var c: Color = PART_COLORS["glass_blue"]
	if clear_glass:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(c.r, c.g, c.b, 0.28)
		m.metallic_specular = 0.9
	else:
		m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		m.albedo_color = c
		m.metallic_specular = 0.5


static func _part_of(mesh: Mesh, s: int) -> String:
	var mat := mesh.surface_get_material(s)
	return mat.resource_name if mat else ""


## New MeshInstance3D of a kit model, with its accent part in the given material.
static func make(model: String, accent: Material) -> MeshInstance3D:
	_load()
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[model]
	var vehicle := is_vehicle(model)
	if model.begins_with("car_") and accent is StandardMaterial3D:
		accent = _paint((accent as StandardMaterial3D).albedo_color)  # the car's body colour
	for s in mi.mesh.get_surface_count():
		var part := _part_of(mi.mesh, s)
		var mat := accent
		if part != "accent":
			mat = _vehicle_mat(part) if vehicle and (VEHICLE_LOOK.has(part) or part == "light") else _part_mat(part)
		mi.set_surface_override_material(s, mat)
	return mi


## Whether the kit has a model of this name.
static func has(model: String) -> bool:
	_load()
	return _meshes.has(model)


static func is_vehicle(model: String) -> bool:
	for p in VEHICLE_MODELS:
		if model.begins_with(p):
			return true
	return false


static func _vehicle_mat(part: String) -> ShaderMaterial:
	if not _vmats.has(part):
		var m: ShaderMaterial
		if part == "light":
			m = ShaderMaterial.new()
			m.shader = LIGHTS_SHADER
			m.set_shader_parameter("colour", PART_COLORS[part])
		else:
			m = _shaded(VEHICLE_LOOK[part], PART_COLORS[part])
			if part in WHEEL_PARTS:
				m.shader = WHEEL_SHADER
		_vmats[part] = m
	return _vmats[part]


## The material of a vehicle's `part` ("red", "white", ...), for things drawn onto its body.
static func vehicle_paint(part: String) -> ShaderMaterial:
	return _vehicle_mat(part)


## Car body paint in colour c (one material per colour).
static func _paint(c: Color) -> ShaderMaterial:
	var key := "paint|" + c.to_html()
	if not _vmats.has(key):
		_vmats[key] = _shaded([0, 0.3, 0.5, 0.0], c)
	return _vmats[key]


static func _shaded(look: Array, c: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = VEHICLE_SHADER
	m.set_shader_parameter("kind", look[0])
	m.set_shader_parameter("colour", c)
	m.set_shader_parameter("roughness", look[1])
	m.set_shader_parameter("dirt", look[2])
	m.set_shader_parameter("fluor", look[3])
	return m


## Where the kit placed model `model`: the pivot of a part that was drawn around one (the ladder
## truck's moving parts); Vector3.ZERO for every model drawn around its own origin.
static func origin(model: String) -> Vector3:
	_load()
	return _origins.get(model, Vector3.ZERO)


## A rigged crew model: Node3D holding "<name>_rig" (Skeleton3D + skinned mesh) and an
## AnimationPlayer "Anim" (idle / walk), playing "idle".
static func make_rigged(model: String, accent: Material) -> Node3D:
	_load()
	var wrap := Node3D.new()
	wrap.name = "Model"
	var rig: Node3D = (_rigs[model] as PackedScene).instantiate()
	wrap.add_child(rig)
	var mi := mesh_of(wrap)
	for s in mi.mesh.get_surface_count():
		var part := _part_of(mi.mesh, s)
		mi.set_surface_override_material(s, accent if part == "accent" else _part_mat(part))
	var ap := AnimationPlayer.new()
	ap.name = "Anim"
	wrap.add_child(ap)
	ap.root_node = NodePath("..")
	ap.add_animation_library("", _anims[model])
	ap.play("idle")
	return wrap


static func is_rigged(model: String) -> bool:
	_load()
	return _rigs.has(model)


## The mesh of a kit model (itself, or the skinned mesh inside a rigged one).
static func mesh_of(model: Node3D) -> MeshInstance3D:
	if model is MeshInstance3D:
		return model
	return model.find_children("*", "MeshInstance3D", true, false)[0]


## Play "idle" or "walk" on a rigged model (no-op otherwise); speed scales the playback.
static func play(model: Node3D, anim: String, speed := 1.0) -> void:
	var ap := model.get_node_or_null("Anim") as AnimationPlayer
	if ap == null or not ap.has_animation(anim):
		return
	if ap.current_animation != anim:
		ap.play(anim, 0.15)
	ap.speed_scale = speed


## What a rigged model is playing ("" if none).
static func playing(model: Node3D) -> String:
	var ap := model.get_node_or_null("Anim") as AnimationPlayer
	return String(ap.current_animation) if ap else ""


## Play the walk or run cycle matched to `mps` metres per second.
static func move_anim(model: Node3D, anim: String, mps: float) -> void:
	play(model, anim, mps / (RUN_CYCLE_M if anim == "run" else WALK_CYCLE_M))


## Half the width (x) of a kit model's mesh, metres.
static func half_width(model: Node3D) -> float:
	var mi := mesh_of(model)
	return mi.mesh.get_aabb().size.x * 0.5 if mi and mi.mesh else 0.5


## Recolour the accent part (agent change, victim status).
static func set_accent(model: Node3D, accent: Material) -> void:
	var mi := mesh_of(model)
	for s in mi.mesh.get_surface_count():
		if _part_of(mi.mesh, s) == "accent":
			mi.set_surface_override_material(s, accent)

