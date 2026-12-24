extends RefCounted
## What burning tiles look like: char, oil and heat on the ground and buildings, the
## fire effects (roof, ground, car wrecks, flames out of the walls), the glow lights,
## rubble when a tile burns out, steam when one is put out, and how loud the fires are.
## The per-tile effect and light lists stay on main (town_builder.gd fills them).

const D = preload("res://scripts/core/game_data.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const BuildingKit = preload("res://scripts/world/building_kit.gd")
const FireFxScript = preload("res://scripts/fx/fire_fx.gd")

const TILE := D.TILE_M

var game: Node  # main.gd
## The grid as the last refresh showed it: tiles without fire that are still the same are skipped.
var _shown_world := 0  # instance id of the world it was shown in
var _shown_heat := PackedFloat32Array()
var _shown_fuel := PackedFloat32Array()
var _shown_burned := PackedByteArray()
var _shown_spill := {}
var _shown_burning := PackedInt32Array()
var _shown_destroyed := []
var _hot: Array[int] = []  # tiles burning at the last refresh
var _lit: Array[int] = []  # tiles whose fire light was put on by the last refresh


func _init(g: Node) -> void:
	game = g


func refresh() -> void:
	var grid: FireGrid = game.grid
	if game.world == null:
		return
	var lit_pos := {}  # burning tile -> flame base position (fire lights)
	_hot.clear()
	_lit.clear()
	var new_world: bool = game.world.get_instance_id() != _shown_world
	var tiles := _tiles_to_refresh()
	for i in tiles:
		var m := grid.mat[i]
		var burnt := grid.fuel[i] <= 0.0
		var charv := 1.0 - clampf(grid.fuel[i] / maxf(0.01, D.START_FUEL[m]), 0.0, 1.0)
		if not grid.ever_burned[i]:
			charv = 0.0
		game.ground.set_tile(i, "char_amount", charv)
		game.ground.set_tile(i, "heat", grid.intensity[i])
		var top: float = game._tile_top(i)
		# Oil: a glossy pool (ground/building shaders) under a burning oil fire, on the
		# roof or the ground, and wherever fuel was spilt.
		var oily := grid.intensity[i] > 0.0 and grid.ftype[i] == D.Fire.OIL
		var roof_oil := oily and grid.bld[i] >= 0 and not burnt
		game.ground.set_tile(i, "oil", 1.0 if grid.spill_set.has(grid.cell_of(i)) or (oily and not roof_oil) else 0.0)
		var blk: MeshInstance3D = game.block_meshes[i]
		if blk:
			if burnt and game.block_rubble[i] == 0:
				game.block_rubble[i] = 1
				game.town.on_tile_collapsed(i)
			var want: Mesh = BuildingKit.rubble_mesh() if burnt else game.block_intact[i]
			if blk.mesh != want:
				blk.mesh = want
			blk.set_instance_shader_parameter("char_amount", charv)
			blk.set_instance_shader_parameter("heat", grid.intensity[i])
			blk.set_instance_shader_parameter("oil", 1.0 if roof_oil else 0.0)
		var l: Label3D = game.fire_labels[i]
		var heat := grid.intensity[i]
		if heat <= 0.0:
			l.visible = false
			if game.fire_fx_keys[i] != "" and game.fx_enabled and grid.fuel[i] > 0.0:
				if not game.simple_fire:
					FireFxScript.steam_puff(game.world, (game.fire_fx[i] as Node3D).position)  # put out: a puff of steam
				game.audio.play_at("steam", (game.fire_fx[i] as Node3D).position, -4.0)
			_set_fire_fx(i, "", Vector3.ZERO)
			(game.fire_lights[i] as OmniLight3D).visible = false
			for k in 4:
				_set_fx_slot(game.side_fx, game.side_fx_keys, i * 4 + k, "", Vector3.ZERO)
			continue
		var t := grid.ftype[i]
		var base_pos: Vector3 = game.cell_to_world(grid.cell_of(i)) + Vector3(0, top, 0) \
			+ grid.bin_spot.get(grid.cell_of(i), Vector3.ZERO)
		_hot.append(i)
		# The fire type is read from the effect itself, no labels:
		#   normal = clean flames, oil = heavy black smoke, electrical = blue sparks.
		var on_roof := grid.bld[i] >= 0 and not burnt
		var variant := variant_of(i)
		_set_fire_fx(i, "%s|%d" % [variant, t], base_pos, heat)
		_link(i, variant, top)
		(game.fire_lights[i] as OmniLight3D).visible = false
		lit_pos[i] = base_pos
		_refresh_side(i, heat, top, on_roof)
		l.visible = false
	game.ground.commit()
	_place_lights(lit_pos)
	if game.vegetation:
		game.vegetation.refresh(null if new_world else tiles)
	if not new_world and grid.building_destroyed == _shown_destroyed:
		return
	_shown_destroyed = grid.building_destroyed.duplicate()
	for b in grid.building_names.size():
		var l: Label3D = game.building_labels[b]
		var txt: String = grid.building_names[b]
		if grid.building_destroyed[b]:
			txt += " (collapsed)"
			l.modulate = Color(0.6, 0.6, 0.6)
		else:
			l.modulate = Color(1, 1, 1)
		l.text = txt


## Every tile that burns, burnt at the last refresh, or changed since (all of them in a new
## world), and remembers the grid as it is now. Looks at the tiles that burn or burnt, and
## searches the whole map only when something has changed elsewhere too.
func _tiles_to_refresh() -> PackedInt32Array:
	var grid: FireGrid = game.grid
	var heat := grid.intensity
	var fuel := grid.fuel
	var burned := grid.ever_burned
	var world: int = game.world.get_instance_id()
	var everything := world != _shown_world or _shown_heat.size() != heat.size()
	var spill := {}  # tiles where fuel was spilt or cleaned up
	for c: Vector2i in grid.spill_set:
		if not _shown_spill.has(c):
			spill[grid.idx(c)] = true
	for c: Vector2i in _shown_spill:
		if not grid.spill_set.has(c) and grid.in_bounds(c):
			spill[grid.idx(c)] = true
	var out := PackedInt32Array()
	var burning := grid.burning_tiles()
	if not everything:
		var near := {}  # tiles that burn, burnt or had fuel spilt
		for i in burning:
			near[i] = true
		for i in _shown_burning:
			near[i] = true
		near.merge(spill)
		for i: int in near:
			_shown_fuel[i] = fuel[i]
			_shown_burned[i] = burned[i]
			out.append(i)
		out.sort()
	if everything or fuel != _shown_fuel or burned != _shown_burned:
		for i in heat.size():
			if everything or fuel[i] != _shown_fuel[i] or burned[i] != _shown_burned[i]:
				out.append(i)
		out.sort()
	_shown_world = world
	_shown_burning = burning
	_shown_heat = heat.duplicate()
	_shown_fuel = fuel.duplicate()
	_shown_burned = burned.duplicate()
	_shown_spill = grid.spill_set.duplicate()
	return out


func flicker_sparks() -> void:
	for l in game.get_tree().get_nodes_in_group("spark_lights"):
		(l as OmniLight3D).light_energy = 0.15 if randf() < 0.6 else randf_range(0.8, 2.2)
	# Fire glow flickers around its base energy.
	var now := Time.get_ticks_msec() / 1000.0
	for k in _lit:
		var fl = game.fire_lights[k] if k < game.fire_lights.size() else null
		if is_instance_valid(fl) and fl.visible:
			var base: float = fl.get_meta("base", 1.0)
			fl.light_energy = base * (0.8 + 0.12 * sin(now * 13.0 + k) + 0.08 * sin(now * 31.0 + k * 2.3))


## One glow per cluster of up to D.FIRE_LIGHT_TILES burning tiles on the same surface
## (as _link_fire joins flames): at the cluster's centre, sized by its summed heat,
## coloured by the type most of its heat burns with. Keeps the light count down.
func _place_lights(lit_pos: Dictionary) -> void:
	var grid: FireGrid = game.grid
	if game.simple_fire:
		return  # ultra low: the cones glow on their own
	var taken := {}
	for i: int in lit_pos:
		if taken.has(i):
			continue
		var variant := variant_of(i)
		var group: Array[int] = [i]
		taken[i] = true
		var k := 0
		while k < group.size() and group.size() < D.FIRE_LIGHT_TILES:
			var c := grid.cell_of(group[k])
			for d in FireGrid.DIRS:
				var n: Vector2i = c + d
				if group.size() >= D.FIRE_LIGHT_TILES or not grid.in_bounds(n):
					continue
				var j := grid.idx(n)
				if taken.has(j) or not lit_pos.has(j) or variant_of(j) != variant \
						or (variant == "roof" and grid.bld[j] != grid.bld[i]):
					continue
				group.append(j)
				taken[j] = true
			k += 1
		var heat := 0.0
		var pos := Vector3.ZERO
		var votes := [0.0, 0.0, 0.0]
		for j in group:
			heat += grid.intensity[j]
			pos += lit_pos[j]
			votes[grid.ftype[j]] += grid.intensity[j]
		var t := 0
		for f in 3:
			if votes[f] > votes[t]:
				t = f
		_set_light(i, minf(heat, D.FIRE_LIGHT_HEAT_CAP), pos / group.size(), t)


## Visible fire lights (one per cluster of burning tiles).
func light_count() -> int:
	var n := 0
	for fl in game.fire_lights:
		if (fl as OmniLight3D).visible:
			n += 1
	return n


## Glow of a burning tile: bigger and brighter the hotter it is, lighting the walls,
## the street and units around it. Electrical fires glow blue-white.
func _set_light(i: int, heat: float, base_pos: Vector3, type: int) -> void:
	var fl: OmniLight3D = game.fire_lights[i]
	fl.visible = true
	_lit.append(i)
	fl.position = base_pos + Vector3(0, 0.9, 0)
	fl.omni_range = 3.5 + heat * 3.5
	fl.light_color = Color(0.6, 0.75, 1.0) if type == D.Fire.ELECTRIC else Color(1.0, 0.55, 0.22)
	var base := 0.8 + heat * 2.4
	fl.set_meta("base", base)
	fl.light_energy = base


## A burning building tile also burns out through its exterior walls: flames at
## window height on each face that borders the outside (not on interior faces).
## Small fires stay on the roof; walls light up once the tile is well alight.
func _refresh_side(i: int, heat: float, top: float, on_roof: bool) -> void:
	var grid: FireGrid = game.grid
	for k in 4:
		var key := ""
		var pos := Vector3.ZERO
		if on_roof and _burns_out(i, k, heat):
			key = "side|%d" % grid.ftype[i]
			pos = _side_pos(i, k, top)
		_set_fx_slot(game.side_fx, game.side_fx_keys, i * 4 + k, key, pos, heat)


## Do flames come out of wall k (FireGrid.DIRS) of burning building tile i at this heat?
func _burns_out(i: int, k: int, heat: float) -> bool:
	if heat < D.SIDE_FIRE_MIN_HEAT or game.simple_fire:
		return false
	var grid: FireGrid = game.grid
	var n: Vector2i = grid.cell_of(i) + FireGrid.DIRS[k]
	return not grid.in_bounds(n) or grid.bld[grid.idx(n)] != grid.bld[i]


func _side_pos(i: int, k: int, top: float) -> Vector3:
	var d: Vector2i = FireGrid.DIRS[k]
	return game.cell_to_world(game.grid.cell_of(i)) + Vector3(d.x, 0, d.y) * (TILE * 0.5 + 0.2) + Vector3(0, _window_y(i, top), 0)


## Where burning tile i shows flames to someone looking along `to_camera` (from the fire to the camera), as
## [foot (world), height, half width] each: on the roof or the ground, and out of the walls facing the viewer.
func flames_of(i: int, to_camera: Vector3) -> Array:
	var grid: FireGrid = game.grid
	var heat := grid.intensity[i]
	var c := grid.cell_of(i)
	var top: float = game._tile_top(i)
	var variant := variant_of(i)
	var shape: Dictionary = FireFxScript.SHAPE[variant]
	var size := float(shape.size) * lerpf(0.55, 1.25, heat)  # as fire_fx.gd sizes them
	var foot: Vector3 = game.cell_to_world(c) + Vector3(0, top + float(shape.get("lift", 0.0)), 0) \
		+ grid.bin_spot.get(c, Vector3.ZERO)
	var out := [[foot, size, float(shape.spread) * 0.5 + size * 0.4]]
	if variant != "roof":
		return out
	shape = FireFxScript.SHAPE["side"]
	size = float(shape.size) * lerpf(0.55, 1.25, heat)
	for k in 4:
		var d: Vector2i = FireGrid.DIRS[k]
		if Vector3(d.x, 0, d.y).dot(to_camera) > 0.05 and _burns_out(i, k, heat):
			out.append([_side_pos(i, k, top), size, float(shape.spread) + size * 0.4])
	return out


## Height of the flames bursting from tile i's walls: the middle of the top storey's
## windows (the storey under the burning roof), on any building height.
func _window_y(i: int, top: float) -> float:
	var storeys: int = maxi(1, game.tile_storeys[i]) if i < game.tile_storeys.size() else 1
	return minf(top, (storeys - 1) * game.FLOOR_HEIGHT + game.FLOOR_HEIGHT * 0.55)


## Which fire effect tile i burns with: "roof", "car" (a wreck), "bin" or "ground".
func variant_of(i: int) -> String:
	var grid: FireGrid = game.grid
	if grid.bld[i] >= 0 and grid.fuel[i] > 0.0:
		return "roof"
	if grid.bin_fire_set.has(grid.cell_of(i)):
		return "bin"
	return "car" if grid.blocked_set.has(grid.cell_of(i)) and not grid.hay_set.has(grid.cell_of(i)) else "ground"


## Let tile i's flames reach over to burning neighbours on the same surface (same
## building roof, or both on the ground), so neighbouring fires join up.
func _link(i: int, variant: String, top: float) -> void:
	var grid: FireGrid = game.grid
	var fx = game.fire_fx[i]
	if fx == null or variant == "car" or variant == "bin":
		return
	var c := grid.cell_of(i)
	var linked: Array[bool] = []
	var dy: Array[float] = []
	for d in FireFxScript.LINK_DIRS:
		var n: Vector2i = c + d
		var ok := false
		var h := 0.0
		if grid.in_bounds(n):
			var j := grid.idx(n)
			ok = grid.intensity[j] > 0.0 and variant_of(j) == variant \
				and (variant != "roof" or grid.bld[j] == grid.bld[i])
			if ok:
				h = game._tile_top(j) - top
		linked.append(ok)
		dy.append(h)
	fx.set_links(linked, dy)


## The fire effect on tile i (fire_fx.gd): made when the tile lights or changes
## variant / fire type, sized with its heat every refresh, removed when it goes out.
func _set_fire_fx(i: int, key: String, pos: Vector3, heat := 0.0) -> void:
	_set_fx_slot(game.fire_fx, game.fire_fx_keys, i, key, pos, heat)


## key: "<variant>|<fire type>" ("" = none); "|s" is added for the ultra-low cone, so
## a quality change rebuilds every effect.
func _set_fx_slot(fx_list: Array, keys: Array[String], i: int, key: String, pos: Vector3, heat := 0.0) -> void:
	if not game.fx_enabled:
		key = ""
	elif key != "" and game.simple_fire:
		key += "|s"
	if keys[i] == key:
		if key != "":
			(fx_list[i] as Node3D).position = pos
			fx_list[i].set_heat(heat)
		return
	if fx_list[i] != null and is_instance_valid(fx_list[i]):
		(fx_list[i] as Node).queue_free()
	fx_list[i] = null
	keys[i] = key
	if key == "":
		return
	var fx: Node3D = FireFxScript.new()
	fx.setup(key.get_slice("|", 0), int(key.get_slice("|", 1)), key.ends_with("|s"))
	game.world.add_child(fx)
	fx.position = pos
	fx.set_heat(heat)
	fx_list[i] = fx


## Ultra low quality on/off (settings.gd apply): swaps the effects of fires already
## burning, and puts the fire lights out.
func set_simple(on: bool) -> void:
	var grid: FireGrid = game.grid
	if on == game.simple_fire:
		return
	game.simple_fire = on
	if grid == null or game.fire_fx_keys.size() != grid.intensity.size():
		return
	for fl in game.fire_lights:
		(fl as OmniLight3D).visible = false
	refresh()


## How loud the fires should sound: the heat burning near the middle of the view.
func loudness() -> float:
	var grid: FireGrid = game.grid
	var sum := 0.0
	var mid := Vector2(game.cam_target.x, game.cam_target.z)
	var reach: float = 18.0 + game.camera.size * 0.6
	for i in _hot:
		var h := grid.intensity[i] if i < grid.intensity.size() else 0.0
		if h > 0.0:
			var p: Vector3 = game.cell_to_world(grid.cell_of(i))
			var d := Vector2(p.x, p.z).distance_to(mid)
			sum += h * clampf(1.0 - d / reach, 0.0, 1.0)
	return clampf(sum / 5.0, 0.0, 1.0)
