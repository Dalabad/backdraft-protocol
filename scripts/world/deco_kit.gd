extends RefCounted
## Station decoration models made in Blender (tools/blender/make_deco_kit.py -> assets/deco/deco_kit.glb):
## the station dog's rigid parts (dog_body, dog_head, dog_tail, dog_fleg_up/lo, dog_hleg_up/lo), each
## drawn around its pivot, the BBQ props (bbq_grill, bbq_table, bbq_parasol, bbq_deck) and the old
## hydrant of the fountain (hydrant_old), the firefighter statue (statue), the cat of the cat-in-a-tree
## call (cat), the wheelie bin of the bin fire call (wheelie_bin) and the farm's silo, hay_stack,
## hay_round, trough and fence. Colours are set here per part (the Blender material name).

const KIT_PATH := "res://assets/deco/deco_kit.glb"
const PART_COLORS := {
	"coat": Color(0.05, 0.05, 0.065), "coat_hi": Color(0.2, 0.2, 0.24),
	"white": Color(0.95, 0.95, 0.92), "cream": Color(0.84, 0.82, 0.76),
	"nose": Color(0.02, 0.02, 0.025), "eye": Color(0.42, 0.2, 0.07), "eye_hi": Color(1.0, 1.0, 1.0),
	"tongue": Color(0.93, 0.45, 0.55), "collar": Color(0.8, 0.1, 0.08), "tag": Color(0.95, 0.75, 0.2),
	"grill": Color(0.08, 0.08, 0.09), "steel": Color(0.72, 0.74, 0.77), "ember": Color(1.0, 0.36, 0.08),
	"sausage": Color(0.62, 0.26, 0.12), "wood": Color(0.62, 0.42, 0.24), "deck": Color(0.68, 0.5, 0.32),
	"deck_dk": Color(0.4, 0.27, 0.16), "canopy_red": Color(0.86, 0.16, 0.12), "canopy_white": Color(0.96, 0.95, 0.92),
	"hydrant": Color(0.82, 0.12, 0.08), "hydrant_cap": Color(0.78, 0.8, 0.82),
	"stone": Color(0.72, 0.7, 0.66), "stone_dk": Color(0.56, 0.54, 0.5),
	"bronze": Color(0.62, 0.43, 0.22), "bronze_hi": Color(0.92, 0.74, 0.4), "plaque": Color(0.88, 0.7, 0.26),
	"cat_fur": Color(0.95, 0.55, 0.18), "cat_dk": Color(0.7, 0.32, 0.08), "cat_white": Color(0.97, 0.94, 0.88),
	"cat_eye": Color(0.45, 0.78, 0.2), "cat_nose": Color(0.95, 0.55, 0.6),
	"bin": Color(0.2, 0.45, 0.22), "bin_dk": Color(0.12, 0.3, 0.14), "bin_in": Color(0.08, 0.07, 0.06),
	"tyre": Color(0.06, 0.06, 0.07),
	"silo": Color(0.8, 0.82, 0.83), "silo_band": Color(0.58, 0.61, 0.63), "silo_dome": Color(0.62, 0.17, 0.12),
	"hay": Color(0.9, 0.73, 0.33), "hay_dk": Color(0.72, 0.55, 0.22), "water": Color(0.25, 0.5, 0.66),
}
## Glossy parts (wet nose, eyes, the metal tag, the grill's enamel) and the parts that glow a
## little: the eyes' catch lights, so they still read at the game camera's distance, and the
## grill's coals.
const GLOSSY := ["nose", "eye", "tag", "grill", "hydrant", "hydrant_cap", "bronze", "bronze_hi", "plaque", "cat_eye"]
const GLOWING := ["eye_hi", "ember"]

static var _meshes := {}  # model name -> Mesh
static var _mats := {}    # part -> Material


static func _load() -> void:
	if not _meshes.is_empty():
		return
	var root := (load(KIT_PATH) as PackedScene).instantiate()
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		_meshes[String(mi.name)] = (mi as MeshInstance3D).mesh
	root.free()


static func _part_mat(part: String) -> Material:
	if _mats.has(part):
		return _mats[part]
	var m := StandardMaterial3D.new()
	m.albedo_color = PART_COLORS.get(part, Color(1, 0, 1))
	m.roughness = 0.85
	if part in GLOSSY:
		m.roughness = 0.25
		m.metallic_specular = 0.8
	if part in ["tag", "bronze", "bronze_hi", "plaque"]:
		m.metallic = 0.6
	if part in GLOWING:
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 0.6
	_mats[part] = m
	return m


## A kit model in one plain colour, given by the MultiMesh instance.
static func tinted_mesh(model: String) -> Mesh:
	_load()
	var mesh: Mesh = _meshes[model].duplicate()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.9
	for s in mesh.get_surface_count():
		mesh.surface_set_material(s, m)
	return mesh


## New MeshInstance3D of a kit model, coloured per part. Its origin is the part's pivot.
static func make(model: String) -> MeshInstance3D:
	_load()
	var mi := MeshInstance3D.new()
	mi.name = model
	mi.mesh = _meshes[model]
	for s in mi.mesh.get_surface_count():
		var mat := mi.mesh.surface_get_material(s)
		mi.set_surface_override_material(s, _part_mat(mat.resource_name if mat else ""))
	return mi
