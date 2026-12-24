extends "res://tests/test_base.gd"
## Missions: fire load and caps, flare-ups, the full mission run, water supply, hose crews, engines and vans.

const WaterPointScript = preload("res://scripts/world/water_point.gd")


# ------------------------------------------------------------------ mission

func _quiet_building() -> int:
	for b in game.grid.building_names.size():
		var hot := false
		for t in game.grid.building_tiles[b]:
			if game.grid.is_burning(t):
				hot = true
		if not hot and not game.grid.building_destroyed[b]:
			return b
	return -1


func _yard_next_to(b: int) -> Vector2i:
	for t in game.grid.building_tiles[b]:
		for d in FireGrid.DIRS:
			var n: Vector2i = t + d
			if game.grid.in_bounds(n) and game.grid.mat[game.grid.idx(n)] == D.Mat.YARD and game.crew_at(n) == null:
				return n
	return Vector2i(-1, -1)


## Fewer fire lights (one per cluster of 3 tiles), an incident cap that grows with the
## station (crashes count), and arrows for fires behind the HUD, kept apart.
func _fire_load_tests() -> void:
	_quiet_start()
	var g: FireGrid = game.grid
	var row: Array[Vector2i] = []
	for y in g.h:
		for x in g.w - 6:
			var ok := true
			for k in 6:
				var c := Vector2i(x + k, y)
				ok = ok and g.bld[g.idx(c)] < 0 and not g.blocked_set.has(c)
			if ok:
				for k in 6:
					row.append(Vector2i(x + k, y))
				break
		if not row.is_empty():
			break
	for c in row:
		g.intensity[g.idx(c)] = 0.6
		g.ftype[g.idx(c)] = D.Fire.NORMAL
	game._refresh_tiles()
	check("6 burning tiles in a row light 2 fire lights", game.fire_light_count() == 2, "%d" % game.fire_light_count())
	for c in row:
		g.intensity[g.idx(c)] = 0.0
	game._refresh_tiles()
	check("lights go out with the fire", game.fire_light_count() == 0)
	# A refresh only goes over tiles that burn or changed.
	game._refresh_tiles()
	check("nothing burns, nothing changed: no tile is refreshed", game.fire_vis._tiles_to_refresh().is_empty())
	var ri := g.idx(row[0])
	var fuel0 := g.fuel[ri]
	var burned0 := g.ever_burned[ri]
	g.fuel[ri] = fuel0 * 0.5
	g.ever_burned[ri] = 1
	g.spill_set[row[1]] = true
	game._refresh_tiles()
	check("a tile that lost fuel looks charred", float(game.ground.get_tile(ri, "char_amount")) > 0.1)
	check("a tile with spilt fuel shows oil", float(game.ground.get_tile(g.idx(row[1]), "oil")) > 0.9)
	g.fuel[ri] = fuel0
	g.ever_burned[ri] = burned0
	g.spill_set.erase(row[1])
	game._refresh_tiles()
	check("both look clean again once that is undone", float(game.ground.get_tile(ri, "char_amount")) == 0.0
		and float(game.ground.get_tile(g.idx(row[1]), "oil")) == 0.0)
	_incident_cap_tests()
	_quiet_start()
	g = game.grid
	var before: int = game.incident_dir.incidents()
	game.incident_dir.accident(0, false)
	check("a crash counts toward the incident cap", game.incident_dir.incidents() == before + 1, "%d -> %d" % [before, game.incident_dir.incidents()])
	# Arrows: a fire hidden behind the bay bar gets one.
	_quiet_start()
	g = game.grid
	var ind = game.hud.fire_indicators
	game.hud.show_game()
	game.focus_camera(game.cell_to_world(Vector2i(g.w / 2, g.h / 2)))  # not wherever an earlier suite left it
	var bar: Rect2 = game.hud.toolbar.get_global_rect()
	var cam: Camera3D = game.camera
	var hit := Vector2i(-1, -1)
	var spots: Array[Vector2] = []
	for k in range(0, int(bar.size.x * 0.5), 50):  # across the whole bar, from the middle out
		for dx in [k, -k] if k > 0 else [0]:
			for dy in [0.0, -0.3, 0.3]:
				spots.append(bar.get_center() + Vector2(dx, dy * bar.size.y))
	for sp in spots:
		var o := cam.project_ray_origin(sp)
		var n := cam.project_ray_normal(sp)
		var w := o + n * ((1.0 - o.y) / n.y)  # where the arrow aims (1 m up)
		var c: Vector2i = game.world_to_cell(w)
		if g.in_bounds(c) and g.bld[g.idx(c)] >= 0 and bar.has_point(cam.unproject_position(game.cell_to_world(c) + Vector3(0, 1, 0))):
			hit = c
			break
	if hit.x >= 0:
		g.intensity[g.idx(hit)] = 0.5
		ind._process(0.0)
		var found := false
		for s in ind.sites:
			found = found or (s.pos as Vector3).distance_to(game.cell_to_world(hit)) < game.TILE * 3.0
		check("a fire behind the bay bar gets an arrow", found, "%d arrows" % ind.sites.size())
		g.intensity[g.idx(hit)] = 0.0
	else:
		check("a fire behind the bay bar gets an arrow (no building under the bar)", false, "bar %s" % bar)
	var list := [{"screen": Vector2(400, 300)}, {"screen": Vector2(400, 300)}, {"screen": Vector2(410, 305)}]
	ind.spread(list, Rect2(0, 0, 1600, 900), 80.0)
	var worst := 9999.0
	for a in 3:
		for b in range(a + 1, 3):
			worst = minf(worst, (list[a].screen as Vector2).distance_to(list[b].screen))
	check("overlapping arrows are pushed 2 sizes apart", worst >= 79.0, "%.1f px" % worst)


## Difficulty incident caps (user, 2026-12-08): Easy one at a time, Normal at most two
## (the second only with 3+ vehicles and one ready in its bay), Hard grows with bays.
func _incident_cap_tests() -> void:
	_quiet_start()
	var g: FireGrid = game.grid
	var saved: Array = game.station_vehicles.duplicate()
	var diff0: int = game.difficulty
	var set_out := func(out: bool) -> void:
		for k in game.station_mgr.bays_built():
			var v = game.station_mgr.bay_vehicle(k)
			if v:
				v.at_home = not out
	game.difficulty = 1
	game.incident_dir.refresh_fire_cap()
	check("Normal, start station (2 vehicles): one incident at a time", game.incident_dir.incident_cap() == 1,
		"%d (%d vehicles)" % [game.incident_dir.incident_cap(), game.incident_dir.vehicles_owned()])
	while game.station_mgr.bays_built() < D.MAX_BAYS:
		game.station_vehicles.append("")
	game.incident_dir.refresh_fire_cap()
	check("Normal, 5 bays but only 2 vehicles: still one at a time", game.incident_dir.incident_cap() == 1, "%d" % game.incident_dir.incident_cap())
	for k in game.station_mgr.bays_built():
		if game.station_vehicles[k] == "":
			game.station_vehicles[k] = "engine"
			game.station_mgr.spawn_vehicle("engine", k)
	game.incident_dir.refresh_fire_cap()
	check("Normal, full station, all ready: two at once, never more", game.incident_dir.incident_cap() == 2,
		"%d (%d ready)" % [game.incident_dir.incident_cap(), game.incident_dir.vehicles_ready()])
	check("Normal, full station: burning tiles capped for two sites", g.max_burning == int(D.DIFFICULTY[1].max_tiles_cap),
		"%d" % g.max_burning)
	set_out.call(true)
	check("Normal: every vehicle out at the first incident, no second one", game.incident_dir.incident_cap() == 1, "%d" % game.incident_dir.incident_cap())
	game.station_mgr.bay_vehicle(0).at_home = true
	check("Normal: one engine back in its bay, a second incident may come", game.incident_dir.incident_cap() == 2, "%d" % game.incident_dir.incident_cap())
	# A due alarm waits while the cap is reached.
	set_out.call(true)
	game.incident_dir.accident(0, false)
	game.schedule = [{"t": 0.0, "kind": "flareup"}]
	game.incident_dir.run_schedule()
	check("Normal: a due alarm waits while no vehicle is free", game.alarm_waiting and game.schedule.size() == 1)
	set_out.call(false)
	game.difficulty = 0
	check("Easy: a full station still means one incident at a time", game.incident_dir.incident_cap() == 1, "%d" % game.incident_dir.incident_cap())
	game.difficulty = 2
	var hard: Dictionary = D.DIFFICULTY[2]
	set_out.call(true)
	game.incident_dir.refresh_fire_cap()
	var extra: int = D.MAX_BAYS - 2
	check("Hard unchanged: grows with every bay, vehicles out or not",
		game.incident_dir.incident_cap() == int(hard.max_sites) + extra / int(hard.bays_per_site)
		and g.max_burning == int(hard.max_tiles) + extra * int(hard.tiles_per_bay), "%d / %d" % [game.incident_dir.incident_cap(), g.max_burning])
	game.difficulty = diff0
	game.station_vehicles.assign(saved)


## The clock star's target (main.par_time): the time that passes with nothing going on, plus the time of
## each call that starts, by its kind.
func _par_tests() -> void:
	var dir = game.incident_dir
	var scale := float(D.DIFFICULTY[1].par_scale)
	var added := func(start: Callable) -> float:
		var before: float = game.par_time
		start.call()
		return game.par_time - before
	# Two shifts whose first call comes 25 s apart: the targets are 25 s apart too.
	var pars := []
	for wait in [10.0, 35.0]:
		game.start_mission(1, 42)
		game.next_call_at = wait
		run_until(func(): return game.alarms_run > 0, 60.0)
		pars.append(game.par_time)
	check("clock star: a longer pause raises the target by the same time", absf(pars[1] - pars[0] - 25.0) < 0.3, str(pars))
	var going: float = game.par_time
	run_until(func(): return false, 5.0)
	check("... while a call is on, the target stands still", dir.incidents() > 0 and is_equal_approx(game.par_time, going),
		"%.1f -> %.1f" % [going, game.par_time])
	# Each kind adds its own time, once, whatever was scheduled.
	_quiet_start()
	var fire: float = added.call(func(): dir.outbreak(0, 0))
	var rescue: float = added.call(func(): dir.outbreak(0, 2))
	check("clock star: a house fire adds its time, more with people trapped", is_equal_approx(fire, D.PAR_TIMES.outbreak * scale)
		and is_equal_approx(rescue, fire + 2.0 * D.PAR_TIMES.trapped * scale), "%.1f, %.1f" % [fire, rescue])
	var cat: float = added.call(func(): dir.cat_call())
	var crash: float = added.call(func(): dir.accident(1, false))
	check("... a crash adds more than a cat in a tree", cat > 0.0 and crash > cat, "%.1f, %.1f" % [cat, crash])
	game.out_at.clear()
	var again: float = added.call(func(): dir.dispatch({"kind": "flareup"}))
	check("... a flare-up that becomes a new house fire counts once, as that", is_equal_approx(again, fire), "%.1f" % again)
	# The same call takes longer on Easy than on Hard.
	var by_diff := []
	for diff in 3:
		game.start_mission(diff, 42)
		by_diff.append(added.call(func(): dir.outbreak(0, 0)))
	check("... most on Easy, least on Hard", by_diff[0] > by_diff[1] and by_diff[1] > by_diff[2], str(by_diff))
	# A storm adds the time it lasts; its calls run meanwhile and add a share of theirs.
	_quiet_start()
	var front: float = added.call(func(): dir.storm())
	check("a storm adds the time it lasts", is_equal_approx(front, D.STORM_RAMP + D.STORM_TIME + D.STORM_CLEAR), "%.1f" % front)
	var bolt: float = added.call(func(): game.storm._start_call())
	check("... and a share for each storm call", is_equal_approx(bolt, D.PAR_TIMES.roof * D.PAR_STORM_SHARE * scale), "%.1f" % bolt)


## Flare-ups relight only a spot put out lately; otherwise a fresh fire in a building that
## has not burned yet (not the same house over and over).
## Alarm size: bigger buildings hold more people, every crashed car has someone in it.
func _occupant_tests() -> void:
	var dir = game.incident_dir
	var g: FireGrid = game.grid
	var smallest := -1
	var biggest := -1
	var extras: Array[int] = []
	for b in g.building_names.size():
		extras.append(dir.occupant_extra(b))
		if smallest < 0 or g.building_tiles[b].size() < g.building_tiles[smallest].size():
			smallest = b
		if biggest < 0 or g.building_tiles[b].size() * game.tile_storeys[g.idx(g.building_tiles[b][0])] \
				> g.building_tiles[biggest].size() * game.tile_storeys[g.idx(g.building_tiles[biggest][0])]:
			biggest = b
	check("a small building holds nobody extra, the biggest holds more", extras[smallest] == 0 and extras[biggest] > 0
		and extras.all(func(e): return e >= 0 and e <= D.OCCUPANT_EXTRA_MAX),
		"small %d (%d tiles), big %d (%d tiles)" % [extras[smallest], g.building_tiles[smallest].size(), extras[biggest], g.building_tiles[biggest].size()])
	var counts := {}
	for k in 60:
		counts[dir.crash_occupants(1, 2)] = true
		counts[-dir.crash_occupants(1, 1) - 1] = true
	check("a two-car crash has someone in each car, sometimes a passenger; one car at most two",
		counts.keys().all(func(n): return (n >= 2 and n <= 4) or (n <= -2 and n >= -3)) and counts.has(3) and counts.has(-3),
		"%s" % [counts.keys()])
	check("a crash nobody is trapped in stays that way", dir.crash_occupants(0, 2) == 0)


func _flareup_tests() -> void:
	var g = game.grid
	var burned := {}
	for i in g.intensity.size():
		if g.ever_burned[i] == 1:
			burned[g.bld[i]] = true
		g.intensity[i] = 0.0
	game.out_at.clear()
	game.incident_dir.flareup()
	var lit := -1
	for i in g.intensity.size():
		if g.intensity[i] > 0.0:
			lit = g.bld[i]
	check("flare-up with nothing put out lately: a new fire in a building that never burned",
		lit >= 0 and not burned.has(lit), "building %d" % lit)
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	var spot: Vector2i = g.building_tiles[lit][0]
	g.fuel[g.idx(spot)] = 1.0
	game.out_at[spot] = game.mission_time - 10.0
	game.incident_dir.flareup()
	var other := -1
	for i in g.intensity.size():
		if g.intensity[i] > 0.0:
			other = g.bld[i]
	check("flare-up never hits the house of the last fire again: a new fire elsewhere",
		not g.is_burning(spot) and other >= 0 and other != lit, "building %d" % other)
	for i in g.intensity.size():
		g.intensity[i] = 0.0
	game.out_at[spot] = game.mission_time - 10.0
	game.incident_dir.flareup()
	check("flare-up relights a spot put out seconds ago", g.is_burning(spot))
	g.intensity[g.idx(spot)] = 0.0
	game.out_at[spot] = game.mission_time - D.FLAREUP_WINDOW - 5.0
	game.incident_dir.flareup()
	check("... but not one put out long ago", not g.is_burning(spot) and not game.out_at.has(spot))


func _mission_tests() -> void:
	_fire_load_tests()
	# Time of day picked in the menu: fixed options hold, "Day to night" moves on.
	var saved_tod: int = game.load_time_of_day()
	game.set_time_of_day(2)  # Night
	game.start_mission(1, 42)
	check("night mission starts dark", game.daylight.night > 0.95, "night %.2f" % game.daylight.night)
	game.set_time_of_day(0)  # Day
	game.start_mission(1, 42)
	run_until(func(): return false, 30.0)
	game.mission_time = 280.0
	game.step(DT)
	check("day mission stays light", game.daylight.night < 0.01, "night %.2f" % game.daylight.night)
	game.set_time_of_day(3)  # Day to night
	game.start_mission(1, 42)
	var light0: float = game.daylight.night
	game.mission_time = 280.0
	game.step(DT)
	check("day-to-night mission gets dark", light0 < 0.01 and game.daylight.night > 0.95, "%.2f -> %.2f" % [light0, game.daylight.night])
	game.set_time_of_day(saved_tod)
	game.start_mission(1, 42)
	run_until(func(): return false, D.FIRST_CALL_WAIT - 1.0)
	check("a shift starts calm: no alarm in the first seconds", game.alarms_run == 0 and game.incident_dir.incidents() == 0
		and game.victims.is_empty() and game.is_playing(), "%d alarms at %.1fs" % [game.alarms_run, game.mission_time])
	run_until(func(): return game.alarms_run > 0, 5.0)
	check("... then the first alarm comes", game.alarms_run == 1 and absf(game.mission_time - D.FIRST_CALL_WAIT) < 0.3,
		"at %.1fs" % game.mission_time)
	check("... and the second keeps its place in the schedule", is_equal_approx(float(game.schedule[0].t), float(D.SCHEDULE[1].t)),
		"%.1f" % float(game.schedule[0].t))
	check("initial outbreak burning", game.grid.burning_count() >= 1)
	check("initial victims spawned", game.victims.size() >= 2, "%d victims" % game.victims.size())
	_occupant_tests()
	_par_tests()
	_flareup_tests()
	game.start_mission(1, 42)

	# Fire-type cues come from the effect itself (fire_fx.gd).
	game.fx_enabled = true
	var cues := {}
	for hz in [D.Fire.OIL, D.Fire.ELECTRIC, D.Fire.NORMAL]:
		var bb := _building_with(game.grid, hz)
		var tc: Vector2i = game.grid.building_tiles[bb][0]
		game.grid.ignite(tc, -1, 0.9, false, false, true)
		game._refresh_tiles()
		cues[hz] = game.fire_fx[game.grid.idx(tc)]
	check("fire effect: flames, embers and smoke particles", cues[D.Fire.NORMAL] != null
		and (cues[D.Fire.NORMAL] as Node).find_children("*", "GPUParticles3D", true, false).size() >= 3)
	var fx_n: Node3D = cues[D.Fire.NORMAL]
	if fx_n != null:
		fx_n.set_heat(0.1)
		var small: float = fx_n.flames.amount_ratio
		fx_n.set_heat(1.0)
		check("fire effect grows with the heat", fx_n.flames.amount_ratio > small and fx_n.heat == 1.0)
	check("no imported effects: nothing refers to the old Vefects pack", _no_vefects())
	check("oil fire = black smoke column", cues[D.Fire.OIL] != null and cues[D.Fire.OIL].get_node_or_null("BlackSmoke") != null)
	check("electrical fire = sparks", cues[D.Fire.ELECTRIC] != null and cues[D.Fire.ELECTRIC].get_node_or_null("ElectricSparks") != null)
	check("normal fire = plain flames", cues[D.Fire.NORMAL] != null and cues[D.Fire.NORMAL].get_node_or_null("BlackSmoke") == null \
		and cues[D.Fire.NORMAL].get_node_or_null("ElectricSparks") == null)
	# Ultra low quality: one plain cone per burning tile, nothing costly; swapped live.
	var q0: int = game.settings.get_value("quality")
	var lights0: int = game.fire_light_count()
	game.settings.values.quality = 0  # not set_value: tests never save settings
	game.settings.apply()
	var heavy := func(n: Node) -> int:
		return n.find_children("*", "GPUParticles3D", true, false).size() + n.find_children("*", "CPUParticles3D", true, false).size() \
			+ n.find_children("*", "OmniLight3D", true, false).size()
	var all_cones := true
	var all_light := true
	for hz in cues:
		var tc: Vector2i = game.grid.building_tiles[_building_with(game.grid, hz)][0]
		var fx_s: Node3D = game.fire_fx[game.grid.idx(tc)]
		all_cones = all_cones and fx_s != null and fx_s.cone != null and fx_s.get_child_count() == 1
		all_light = all_light and fx_s != null and heavy.call(fx_s) == 0
	check("ultra low: each burning tile is one glowing cone", all_cones)
	check("ultra low: no particles, no lights in the fire", all_light)
	check("ultra low: no fire glow lights, no wall flames", game.fire_light_count() == 0 and game.side_fx.all(func(f): return f == null))
	var fx_c: Node3D = game.fire_fx[game.grid.idx(game.grid.building_tiles[_building_with(game.grid, D.Fire.NORMAL)][0])]
	if fx_c != null and fx_c.cone != null:
		fx_c.set_heat(0.1)
		var low_h: float = fx_c.cone.scale.y
		fx_c.set_heat(1.0)
		check("ultra low: the cone grows with the heat", fx_c.cone.scale.y > low_h)
		check("ultra low: cones share one mesh and an animated material", fx_c.cone.mesh == fx_c._cone_mesh
			and fx_c.cone.material_override is ShaderMaterial
			and (fx_c.cone.material_override as ShaderMaterial).shader == FireFx.CONE_SHADER)
		var tips := {}
		for t in [D.Fire.NORMAL, D.Fire.OIL, D.Fire.ELECTRIC]:
			tips[str(FireFx.CONE_LOOK[t].base) + str(FireFx.CONE_LOOK[t].tip)] = true
		check("ultra low: each fire type has its own cone colours", tips.size() == 3)
	game.settings.values.quality = q0
	game.settings.apply()
	var back: Node3D = game.fire_fx[game.grid.idx(game.grid.building_tiles[_building_with(game.grid, D.Fire.NORMAL)][0])]
	check("back from ultra low: flames, embers and smoke again", back != null and back.cone == null
		and back.find_children("*", "GPUParticles3D", true, false).size() >= 3 and game.fire_light_count() == lights0, "lights %d / %d" % [game.fire_light_count(), lights0])
	# Agent spray shader (water / foam / CO2) on hose crews.
	game.money = 5000.0
	for ag in 3:
		var spot := _yard_next_to(_building_with(game.grid, ag))
		check("%s crew deployed with fx" % D.AGENT_NAMES[ag], game.deploy_hose_crew(spot, ag) != null)
		var tw: Node3D = game.crews[game.crews.size() - 1]
		var fx: Node3D = tw.spray_fx
		var ok_fx: bool = fx != null and fx.jet != null and fx.jet.draw_pass_1.surface_get_material(0) is ShaderMaterial
		check("%s crew has spray particles with shader" % D.AGENT_NAMES[ag], ok_fx)
		if ok_fx:
			fx.aim(Vector3(0, 1, 0), Vector3(6, 0, 0))
			check("%s stream emits and arcs to target" % D.AGENT_NAMES[ag], fx.jet.emitting and fx.jet_pm.initial_velocity_min > 0.0 and fx.splash.emitting,
				"v=%.1f life=%.2f" % [fx.jet_pm.initial_velocity_min, fx.jet.lifetime])
	for sp in [["agent_spray", "color_core"], ["ground", "grass_a"], ["building", "glass_lit"]]:
		var sh: Shader = load("res://shaders/%s.gdshader" % sp[0])
		var names: Array[String] = []
		for u in sh.get_shader_uniform_list():
			names.append(String(u.name))
		check("%s shader compiles" % sp[0], names.has(sp[1]), "%d uniforms" % names.size())
	var blk: MeshInstance3D = null
	for bm in game.block_meshes:
		if bm != null:
			blk = bm
			break
	check("buildings use the building shader", blk != null and blk.material_override is ShaderMaterial)
	check("ground uses the ground shader", game.ground.meshes.size() > 0 and game.ground.meshes[0].material_override is ShaderMaterial)
	check("the ground is a few meshes, not one per tile", game.ground.meshes.size() <= 3, "%d meshes" % game.ground.meshes.size())
	game.fx_enabled = false
	game._refresh_tiles()

	# Wall fires: a well-alight building tile burns out through its exterior walls only.
	game.fx_enabled = true
	var wb := 0
	var wt: Vector2i = game.grid.building_tiles[wb][4]  # centre of a 3x3 building: no exterior face
	var we: Vector2i = game.grid.building_tiles[wb][0]  # corner: two exterior faces
	game.grid.ignite(wt, -1, 0.9, false, false, true)
	game.grid.ignite(we, -1, 0.9, false, false, true)
	game._refresh_tiles()
	var faces := func(c: Vector2i) -> int:
		var n := 0
		for k in 4:
			if game.side_fx[game.grid.idx(c) * 4 + k] != null:
				n += 1
		return n
	check("burning corner tile has flames on its 2 outer walls", faces.call(we) == 2, "%d faces" % faces.call(we))
	check("inner building tile has no wall flames", faces.call(wt) == 0)
	game.fx_enabled = false
	game._refresh_tiles()

	# Rescue: trapped victim via crew, mobile victim walks out.
	game.start_mission(1, 42)
	game.money = 5000.0
	var b := _quiet_building()
	var tiles: Array = game.grid.building_tiles[b]
	var trapped: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[tiles.size() - 1])
	var mobile: Node3D = game.spawn_victim(VictimScript.Kind.MOBILE, tiles[0])
	var trapped2: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, tiles[tiles.size() - 1])  # same room
	check("trapped victim shows the beacon and badge above the roof", trapped.beam.visible and trapped.badge.visible
		and trapped.badge.global_position.y > game._tile_top(game.grid.idx(trapped.cell)), "badge y %.1f" % trapped.badge.global_position.y)
	var win: Dictionary = trapped._window()
	check("... and a window on an outside wall it can be seen from glows, sized to that window's glass",
		trapped.window_glow.visible == not win.is_empty() and (win.is_empty()
		or (trapped.window_glow.global_position.distance_to(win.centre) < 0.05 and win.size.x > 0.2 and win.size.y > 0.3)),
		"%s" % [win])
	check("... the kit's window modules have windows to glow in", not BuildingKitScript.module_windows("wall_window_a").is_empty()
		and not BuildingKitScript.module_windows("wall_window_b_g").is_empty())
	check("... the same beacon as every victim in need (one shared badge)", trapped.badge.texture == trapped2.badge.texture)
	check("right-click anywhere on the building finds the trapped victim", game.victim_near(tiles[0]) != null
		and game.victim_near(tiles[1]) != null and game.victim_near(tiles[1]).is_active())
	check("trapped victim waves for help or lies injured", UnitKitScript.playing(trapped.body) in ["wave", "down"])
	var crew: Node3D = _crew_to(_yard_next_to(b))
	check("rescue crew dispatched", crew != null)
	check("rescue crew starts at the fire station", crew != null and game.grid.station_set.has(crew.cell), "at %s" % crew.cell)
	check("crew accepts rescue order", crew != null and crew.order_rescue(trapped))
	var on_stretcher := [false]
	# Every step into or out of the building goes through its door, and they search before lifting (FIREGAME-133).
	var walk := {"prev": crew.cell, "walls": [], "doors": 0, "searched": false}
	var out := run_until(func():
		on_stretcher[0] = on_stretcher[0] or (crew.carrying == trapped and crew.model_name == "rescue_carry" \
			and absf(trapped.position.y - VictimScript.STRETCHER_HEIGHT) < 0.01)
		walk.searched = walk.searched or (crew.searching == trapped and crew.carrying == null)
		if crew.cell != walk.prev:
			var into_b: bool = game.grid.bld[game.grid.idx(crew.cell)] == b
			if into_b != (game.grid.bld[game.grid.idx(walk.prev)] == b):
				if game.door_step_ok(walk.prev, crew.cell):
					walk.doors += 1
				else:
					walk.walls.append("%s>%s" % [walk.prev, crew.cell])
			walk.prev = crew.cell
		return trapped.st == VictimScript.St.WAITING, 120.0)
	check("crew carries the victim out on a stretcher", out and on_stretcher[0])
	check("crew goes in and comes out through the door", walk.doors == 2 and walk.walls.is_empty(), "%d door steps, walls %s" % [walk.doors, walk.walls])
	check("crew searches the building before lifting the victim", walk.searched)
	var drop: Vector2i = trapped.cell
	check("victim put down at a safe kerb outside", game.is_drop_tile(drop) and game.grid.bld[game.grid.idx(drop)] < 0, "at %s" % drop)
	# A burning building keeps every kerb within DROP_BUILDING_RADIUS tiles free of victims.
	var hot_i: int = game.grid.idx(tiles[0])
	var heat_was: float = game.grid.intensity[hot_i]
	game.grid.intensity[hot_i] = 1.0
	game._hot_frame = -1
	var near_ok := true
	var far_ok := false
	for i in game.grid.mat.size():
		var c: Vector2i = game.grid.cell_of(i)
		if not game.is_drop_tile(c):
			continue
		var gap := 99
		for t in tiles:
			gap = mini(gap, maxi(absi(c.x - t.x), absi(c.y - t.y)))
		near_ok = near_ok and gap > D.DROP_BUILDING_RADIUS
		far_ok = true
	check("no drop-off kerb next to (or across the street from) a burning building", near_ok and far_ok)
	game.grid.intensity[hot_i] = heat_was
	# A fire service vehicle parked on the one-lane road in front pulls over to the far kerb.
	var front := Vector2i(-1, -1)
	for t in game.grid.building_tiles.reduce(func(acc, bt): return acc + bt, []):
		for d in FireGrid.DIRS:
			var r: Vector2i = t + d
			var ax: Vector2i = game.grid.lane_dir(r) if game.grid.is_street(r) else Vector2i.ZERO
			if ax != Vector2i.ZERO and not game.grid.is_junction(r) and Vector2i(-ax.y, ax.x).abs() == d.abs() \
					and game.grid.mat[game.grid.idx(r + d)] != D.Mat.ROAD and front.x < 0:
				front = r
				hot_i = game.grid.idx(t)
	heat_was = game.grid.intensity[hot_i]
	if front.x >= 0:
		game.grid.intensity[hot_i] = 1.0
		var parked: Node3D = game.station_mgr.spawn_vehicle("engine")
		var fire_side := Vector3(game.grid.cell_of(hot_i).x - front.x, 0.0, game.grid.cell_of(hot_i).y - front.y)
		var away_ok := true
		for turn in [0.0, PI]:  # whichever way along the road it faces
			parked.cell = front
			parked.rotation.y = atan2(float(game.grid.lane_dir(front).x), float(game.grid.lane_dir(front).y)) + turn
			parked._far_kerb_cell = Vector2i(-1, -1)
			var kerb: Vector3 = parked.global_transform.basis.x * parked._kerb_sign(true)
			away_ok = away_ok and kerb.dot(fire_side) < -0.5
		check("a fire service vehicle parks at the kerb across the road from the fire", away_ok, "at %s" % front)
		game.units.erase(parked)
		parked.free()
	else:
		check("a fire service vehicle parks at the kerb across the road from the fire", false, "no one-lane road in front")
	game.grid.intensity[hot_i] = heat_was
	game._hot_frame = -1
	var lies: Vector2i = game.world_to_cell(trapped.position)
	check("... lying on the sidewalk beside it, not in the road", not game.grid.is_street(lies)
		and not game.grid.walk_sides(lies).is_empty() and (lies - drop).length() == 1.0, "at %s, kerb %s" % [lies, drop])
	check("crew heads back in for the other person in the building", crew.target_victim == trapped2, "target %s" % crew.target_victim)
	check("victim not put down on a vehicle's tile (crew van parked at the kerb)", (game.transports + game.units).all(
		func(n): return not is_instance_valid(n) or not n.drives() or n.cell != drop),
		"at %s, van at %s" % [drop, crew.van.cell if crew.van and is_instance_valid(crew.van) else Vector2i(-1, -1)])
	if crew.van and is_instance_valid(crew.van):
		var van_at: Vector2i = crew.van.cell
		crew.van.cell = drop
		check("a kerb with a parked vehicle on it is no drop-off spot", not game.is_drop_tile(drop))
		crew.van.cell = van_at
	check("crew puts the stretcher away", crew.model_name == "rescue_crew" and crew.carrying == null)
	check("ambulance leaves the hospital", game.ambulances.size() == 1 and game.grid.hospital_set.has(game.ambulances[0].cell))
	var parked: Node3D = game.hospital_parked.get(game.ambulances[0].home) if game.ambulances.size() > 0 else null
	check("the parked ambulance model in its bay is gone while it is out; the other bay keeps its one",
		parked != null and not parked.visible and game.hospital_parked.values().any(func(n): return n.visible))
	var amb: Node3D = game.ambulances[0] if game.ambulances.size() > 0 else null
	check("ambulance picks up the victim: rescued", run_until(func(): return trapped.st == VictimScript.St.SAVED, 60.0))
	check("ambulance parked next to the victim", amb != null and Vector2(amb.cell - drop).length() <= 1.0)
	var backed := [false]
	check("ambulance drives back into the hospital", amb != null and run_until(func():
		backed[0] = backed[0] or amb.backing == 2
		return not game.ambulances.has(amb), 90.0) and amb.cell == amb.home)
	check("... backing in, nose out, like the fire engines", backed[0])
	var bay0: Vector2i = game.grid.hospital_bays[0]
	var from: Vector2i = bay0 + Vector2i(3, 6)  # a few tiles down the road in front of the hospital
	if game.grid.is_street(from):
		var far: Node3D = load("res://scripts/units/ambulance.gd").new()
		game.world.add_child(far)
		far.setup(game, from)
		far.home = bay0
		far.st = far.St.RETURNING
		far._plan()
		check("an ambulance a few tiles from its hospital takes the short way, not once round the block",
			not far.path.is_empty() and far.path.size() <= 10 + D.HOME_DETOUR_MAX, "%d tiles" % far.path.size())
		far.queue_free()
	check("... and parks in its bay again", parked != null and parked.visible)
	check("mobile victim reached an exit", run_until(func(): return mobile.st == VictimScript.St.SAVED, 60.0))
	check("... and the second trapped person is carried out too", run_until(func(): return trapped2.is_out() or trapped2.st == VictimScript.St.SAVED, 120.0), "st %d crew at %s" % [trapped2.st, crew.cell])

	# Rescue crews stay out of buildings that hold no victim.
	var rc2: Node3D = _crew_to(Vector2i(1, 3))  # west of building A
	check("crew won't walk into an empty building", rc2 != null and not rc2.order_move(game.grid.building_tiles[0][4]))
	check("crew routes around buildings", rc2 != null and rc2.order_move(Vector2i(6, 3)))
	var through := false
	if rc2:
		for pc in rc2.path:
			if game.grid.bld[game.grid.idx(pc)] >= 0:
				through = true
	check("crew route avoids building tiles", rc2 != null and not through)

	# Hose crew: deploy, relocate, set up again.
	var oil_b := _building_with(game.grid, D.Fire.OIL)
	check("hose crew deployed", game.deploy_hose_crew(_yard_next_to(oil_b), D.Agent.FOAM) != null)
	var hc: Node3D = game.crews[game.crews.size() - 1]
	var other := -1  # nearest other building (the map is big: the last one may be far away)
	var oil_c: Vector2i = game.grid.building_tiles[oil_b][0]
	var best_d := INF
	for k in game.grid.building_names.size():
		var dk := Vector2(game.grid.building_tiles[k][0] - oil_c).length()
		if k != oil_b and k != b and dk < best_d:
			best_d = dk
			other = k
	var newc := _yard_next_to(other)
	check("hose crew accepts relocation", hc.order_move(newc), "to %s" % newc)
	check("hose crew relocated and set up", run_until(func(): return hc.is_deployed() and hc.cell == newc, 60.0))

	_water_tests()

	# Middle mouse drag turns the camera around the view centre.
	var yaw0: float = game.camera.rotation.y
	var centre0: Vector3 = game.cam_target
	var mmb := InputEventMouseButton.new()
	mmb.button_index = MOUSE_BUTTON_MIDDLE
	mmb.pressed = true
	game._unhandled_input(mmb)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(200, 0)
	game._unhandled_input(drag)
	mmb.pressed = false
	game._unhandled_input(mmb)
	game._unhandled_input(drag)  # released: no more turning
	var turned: float = absf(angle_difference(game.camera.rotation.y, yaw0))
	var looks_at_centre: bool = (game.camera.position - game.cam_distance * game.camera.basis.z).distance_to(centre0) < 0.01
	check("middle mouse drag turns the camera (and only while held)", absf(turned - 1.0) < 0.01 and looks_at_centre, "turned %.2f rad" % turned)
	game.camera.rotation.y = yaw0
	game.view.update_camera()

	# Day to night: afternoon sun at the start, dark with night lights on later.
	game.time_of_day = 3  # "Day to night" (not saved; restored below)
	game.start_mission(1, 42)
	var dl: Node3D = game.daylight
	var lamp: OmniLight3D = game.street_lamps[0] if game.street_lamps.size() > 0 else null
	check("mission starts in afternoon sun", dl.night == 0.0 and dl.sun.visible and dl.sun.light_energy > 1.0)
	check("street lamps along the roads, off by day", game.street_lamps.size() >= 8 and not lamp.visible,
		"%d lamps" % game.street_lamps.size())
	var fc: Vector2i = game.grid.building_tiles[0][0]
	game.grid.ignite(fc, -1, 0.8, false, false, true)
	game._refresh_tiles()
	var fl: OmniLight3D = game.fire_lights[game.grid.idx(fc)]
	check("burning tile glows (fire light)", fl.visible and fl.light_energy > 1.0 and fl.omni_range > 5.0)
	game.money = 5000.0
	var neng: Node3D = _engine_to(_yard_next_to(1))
	var spots: Array = neng.find_children("*", "SpotLight3D", true, false)
	dl.update(120.0)
	check("golden hour: sun lower and warmer, lamps still off", dl.sun.rotation_degrees.x > -30.0 and dl.night == 0.0 and not lamp.visible)
	dl.update(300.0)
	check("night: sun down, moon up", not dl.sun.visible and dl.moon.visible and dl.night == 1.0)
	check("night: street lamps on", lamp.visible and lamp.light_energy > 1.0)
	check("night: engine headlights on", spots.size() == 2 and (spots[0] as SpotLight3D).light_energy > 1.0)
	check("night: building windows lit (shader)", is_equal_approx(float(game.building_mat.get_shader_parameter("night")), 1.0))

	# Electrical fire cuts the power nearby: lamps and windows go dark, then come back.
	game.start_mission(1, 42)
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.schedule = [{"t": 99999.0, "kind": "flareup"}]
	game.mission_time = 300.0  # night
	var elec_b := _building_with(game.grid, D.Fire.ELECTRIC)
	var elec_c: Vector2i = game.grid.building_tiles[elec_b][0]
	var near_lamp: OmniLight3D = null
	var far_lamp: OmniLight3D = null
	for l in game.street_lamps:
		var dist := Vector2((l.get_meta("cell") as Vector2i) - elec_c).length()
		if dist <= D.POWER_OUTAGE_RADIUS - 1.0 and near_lamp == null:
			near_lamp = l
		elif dist > D.POWER_OUTAGE_RADIUS + 3.0 and far_lamp == null:
			far_lamp = l
	game.grid.ignite(elec_c, -1, 0.6, false, false, true)
	for k in 20:
		game.step(0.1)
	var eblk: MeshInstance3D = game.block_meshes[game.grid.idx(elec_c)]
	check("electrical fire: lamps nearby go dark", near_lamp != null and not near_lamp.visible and near_lamp.light_energy == 0.0,
		"lamp %s" % (near_lamp.get_meta("cell") if near_lamp else "none"))
	check("electrical fire: lamps far away stay on", far_lamp != null and far_lamp.visible)
	check("electrical fire: windows nearby go dark", float(eblk.get_instance_shader_parameter("power")) == 0.0 and not game.has_power(elec_c))
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	for k in 20:
		game.step(0.1)
	check("fire out: power back, lamps and windows on again", near_lamp.visible and near_lamp.light_energy > 1.0
		and float(eblk.get_instance_shader_parameter("power")) == 1.0 and game.has_power(elec_c))
	game.time_of_day = game.load_time_of_day()

	# Fast-forward drops back to 1x when the next alarm fires.
	game.start_mission(1, 11)
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0  # first fire out: on Normal a 2-vehicle station takes one at a time
	game.toggle_fast_forward()
	var alarms_before: int = game.schedule.size()
	run_until(func(): return game.schedule.size() < alarms_before, 400.0)
	check("fast-forward turns off on new alarm", game.schedule.size() < alarms_before and not game.fast_forward)

	# Buildings: whole storeys, one door each; vegetation on yards.
	var whole := true
	for bk in game.grid.building_names.size():
		var hgt: float = game.building_heights[bk]
		if not game.grid.building_is_house[bk] and absf(hgt / game.FLOOR_HEIGHT - roundf(hgt / game.FLOOR_HEIGHT)) > 0.001:
			whole = false
	check("apartment heights are whole storeys", whole, str(game.building_heights))
	var pitched := true
	for c in game.house_roofs:
		var ti: int = game.grid.idx(c)
		pitched = pitched and game._tile_top(ti) > game.tile_storeys[ti] * game.FLOOR_HEIGHT
	var g = game.grid
	for c in g.garage_set:
		# One storey; a two-tile garage has its one door on the half nearer the road.
		var half: Vector2i = Vector2i(-1, -1)
		for d in g.DIRS:
			if g.garage_set.has(c + d) and g.bld[g.idx(c + d)] == g.bld[g.idx(c)]:
				half = c + d
		var doors: int = int(game.garage_doors.has(c)) + (int(game.garage_doors.has(half)) if half.x >= 0 else 0)
		pitched = pitched and game.tile_storeys[g.idx(c)] == 1 and doors == 1
	check("houses have pitched roofs, garages one storey with one door", pitched and not game.house_roofs.is_empty())
	check("every building has a door facing out", game.doors.size() == game.grid.building_names.size())
	var kit_ok := true
	var roof_ok := true
	for i in game.block_meshes.size():
		var bm: MeshInstance3D = game.block_meshes[i]
		if bm == null:
			continue
		if bm.mesh == null or bm.mesh.get_surface_count() == 0:
			kit_ok = false
			continue
		var top: float = game._tile_top(i)
		# Roof slab top sits at the building height; parapets and props may stick out above.
		var aabb: AABB = bm.mesh.get_aabb()
		if game.grid.fuel[i] > 0.0 and aabb.end.y < top - 0.01:
			roof_ok = false
	check("building tiles use kit meshes", kit_ok)
	check("kit roofs reach the building height", roof_ok)
	check("trees and grass tufts on yards", game.vegetation.trees.size() > 5 and game.vegetation.tuft_mm.instance_count > 100,
		"%d trees, %d tufts" % [game.vegetation.trees.size(), game.vegetation.tuft_mm.instance_count])
	# Real-size trees are fitted to their spot: none reaches into a building, the station or the
	# hospital below that tile's height (island trees stand in road circles, away from buildings).
	var veg = game.vegetation
	var clips: Array = []
	var slim := 0
	for c in veg.trees:
		var t: MeshInstance3D = veg.trees[c]
		if not t.has_meta("fitted"):
			continue
		if str(t.get_meta("model")) == veg.SLIM_TREE:
			slim += 1
		if not veg.fits(str(t.get_meta("model")), t.scale.x, t.scale.y / t.scale.x, t.position, veg.obstacles(c)):
			clips.append(c)
	check("no tree reaches into a building, the station or the hospital", clips.is_empty(), "%s" % [clips])
	check("... and the town still has trees, some of them slim ones by the walls", veg.trees.size() > 20 and slim > 0,
		"%d trees, %d slim" % [veg.trees.size(), slim])
	var tc: Vector2i = game.vegetation.trees.keys()[0]
	var tree_mi: MeshInstance3D = game.vegetation.trees[tc]
	var healthy_mesh: Mesh = tree_mi.mesh
	game.grid.fuel[game.grid.idx(tc)] = 0.0
	game.vegetation.refresh()
	check("burnt yard swaps the tree for a dead one", tree_mi.mesh != healthy_mesh and tree_mi.mesh.get_surface_count() > 0)

	# A tile collapsing mid-building turns to rubble and its neighbours grow walls on that side.
	game.start_mission(1, 42)
	var mid: Vector2i = game.grid.building_tiles[0][4]  # centre of the 3x3 building A
	var mi: int = game.grid.idx(mid)
	game.grid.fuel[mi] = 0.0
	game._refresh_tiles()
	check("collapsed tile shows rubble", (game.block_meshes[mi] as MeshInstance3D).mesh == BuildingKitScript.rubble_mesh())
	var closed := true
	for d in game.grid.DIRS:
		var nb: MeshInstance3D = game.block_meshes[game.grid.idx(mid + d)]
		if nb.mesh.get_aabb().position.y > 0.01:
			closed = false
	check("neighbours of a collapsed tile get walls down to the ground", closed)

	# Unit models come from the Blender kit; the engine's accent part keeps its fixed colour
	# when the agent changes (the icon over the engine shows the agent).
	game.money = 5000.0
	var keng: Node3D = _engine_to(_yard_next_to(1))
	keng.set_agent(D.Agent.FOAM)
	var accent_ok := false
	var agent_paint := false
	for s in keng.model.mesh.get_surface_count():
		var am := keng.model.get_surface_override_material(s) as StandardMaterial3D
		if am and am.albedo_color.is_equal_approx(D.GEAR_COLOR):
			accent_ok = true
		if am and am.albedo_color.is_equal_approx(D.AGENT_COLORS[D.Agent.FOAM]):
			agent_paint = true
	check("engine uses the kit model with a fixed accent colour", accent_ok and not agent_paint)
	var models_ok := true
	for mname in ["victim_down", "rescue_carry", "ambulance", "station_bay", "roller_door", "station_office", "station_tower", "construction_site", "hospital"]:
		var kmi: MeshInstance3D = UnitKitScript.make(mname, game.make_mat(Color.WHITE))
		models_ok = models_ok and kmi.mesh != null and kmi.mesh.get_surface_count() > 0
		kmi.free()
	check("kit has victim, stretcher team, ambulance, fire station modules and hospital models", models_ok)
	# Crews are rigged: skeleton, skinned mesh, looping idle + walk that swing the legs.
	var rig_ok := true
	for rname in ["hose_crew", "rescue_crew", "rescue_carry"]:
		var rm: Node3D = UnitKitScript.make_rigged(rname, game.make_mat(Color.WHITE))
		root.add_child(rm)
		var sk: Skeleton3D = rm.find_children("*", "Skeleton3D", true, false)[0]
		var ap: AnimationPlayer = rm.get_node("Anim")
		var leg := sk.find_bone(rname + ".f0.leg.L")
		var has_anims: bool = ap.has_animation("idle") and ap.has_animation("walk") \
			and ap.get_animation("walk").loop_mode == Animation.LOOP_LINEAR
		ap.play("walk")
		ap.seek(0.25, true)  # quarter cycle: legs at full swing
		ap.advance(0.0)
		var swing := sk.get_bone_pose_rotation(leg).get_angle() if leg >= 0 else 0.0
		var skinned := UnitKitScript.mesh_of(rm).skin != null or UnitKitScript.mesh_of(rm).get_parent() == sk
		rig_ok = rig_ok and has_anims and leg >= 0 and swing > 0.3 and skinned
		if not rig_ok:
			print("  rig %s: anims %s leg %d swing %.2f" % [rname, has_anims, leg, swing])
		rm.free()
	check("crews are rigged with idle and walk cycles", rig_ok)
	var wcrew: Node3D = _crew_to(_yard_next_to(1))
	wcrew.dismount(wcrew.cell, wcrew.position)
	wcrew._last_pos = wcrew.position
	wcrew.position += Vector3(0.05, 0, 0)
	wcrew._animate_walk(1.0 / 60.0)
	var wap: AnimationPlayer = wcrew.model.get_node("Anim")
	check("walking crew plays its walk cycle, faster when moving faster", wap.current_animation == "walk" and wap.speed_scale > 1.0,
		"%s x%.2f" % [wap.current_animation, wap.speed_scale])
	wcrew._animate_walk(0.2)
	check("standing crew goes back to idle", wap.current_animation == "idle")

	check("engine reaches further than a hose crew", D.ENGINE_RANGE > D.HANDLINE_RANGE)
	# The player picks the engine's agent; the wrong one holds fire instead of feeding it.
	game.start_mission(1, 7)
	game.money = 5000.0
	game.grid.spread_mult = 0.0  # one burning tile each: the check is the agent, not the pace
	for ft in [D.Fire.OIL, D.Fire.ELECTRIC, D.Fire.NORMAL]:
		var eb := _building_with(game.grid, ft)
		var etiles: Array = game.grid.building_tiles[eb]
		var ec: Vector2i = etiles[0]
		game.grid.ignite(ec, -1, 0.6, false, false, true)
		var eng: Node3D = _engine_to(_yard_next_to(eb))
		if ft != D.Fire.NORMAL:
			# Water on oil / electrical: the engine and its attack crew hold fire.
			run_until(func(): return eng.path.is_empty() and eng.attack.is_out() and eng.attack.path.is_empty(), 30.0)
			var burning0: int = game.grid.burning_count()
			for k in 30:
				eng.advance(0.1)
				eng.attack.advance(0.1)
			check("engine on Water holds fire on %s (no splash, no spread)" % D.FIRE_NAMES[ft], eng.target.x < 0
				and eng.attack.holding and game.grid.burning_count() == burning0, "target %s holding %s" % [eng.target, eng.attack.holding])
		eng.set_agent(ft)
		check("engine's attack crew follows its agent", eng.attack._agent() == ft)
		var put_out := run_until(func(): return not game.grid.is_burning(ec), 240.0)
		check("engine set to %s puts out the %s fire" % [D.AGENT_NAMES[ft], D.FIRE_NAMES[ft]], eng != null and eng.agent == ft and put_out, "%d burning, ec %s %.2f, target %s, crew %s, tank %s" % [game.grid.burning_count(), ec, game.grid.intensity[game.grid.idx(ec)], eng.target, eng.attack.target, eng.get("tank")])

	# Tank: an engine parked out of hose reach sprays from its tank, runs dry, refills at a source, comes back.
	game.start_mission(1, 7)
	game.money = 5000.0
	var dry := Vector2i(-1, -1)
	var dry_b := -1
	for bi in game.grid.building_tiles.size():
		var yc := _yard_next_to(bi)
		if yc.x >= 0 and game.find_supply(yc, null, true).is_empty():
			dry = yc
			dry_b = bi
			break
	check("map has a yard out of hose reach", dry.x >= 0)
	if dry.x >= 0:
		var tank_tile: Vector2i = game.grid.building_tiles[dry_b][0]
		game.grid.ignite(tank_tile, -1, 1.0, false, false, true)
		var teng: Node3D = _engine_to(dry)
		teng.set_agent(game.grid.ftype[game.grid.idx(tank_tile)])
		check("dry engine starts with a full tank", teng.tank == D.ENGINE_TANK)
		check("dry engine sprays from its tank", run_until(func(): return teng.cell == teng.park and teng.tank < D.ENGINE_TANK, 60.0),
			"at %s tank %.1f" % [teng.cell, teng.tank])
		var near_fire := false
		for y in range(teng.cell.y - 1, teng.cell.y + 2):
			for x in range(teng.cell.x - 1, teng.cell.x + 2):
				near_fire = near_fire or (Vector2i(x, y) == tank_tile)
		check("engine parks at least 2 tiles from the fire", not near_fire, "asked %s, parked %s" % [dry, teng.cell])
		check("a parked engine's tile is taken for every other vehicle", game.vehicle_claims(teng.cell, null)
			and not game.vehicle_claims(teng.cell, teng))
		game.grid.ignite(tank_tile, -1, 1.0, false, false, true)
		teng.tank = 0.3
		check("empty engine drives off to refill", run_until(func(): return teng.run == FireEngineScript.Run.TO_REFILL \
			or teng.run == FireEngineScript.Run.FILLING, 10.0), "run %d tank %.2f" % [teng.run, teng.tank])
		check("engine refills and returns to its spot", run_until(func(): return teng.run == FireEngineScript.Run.NONE \
			and teng.cell == teng.park and teng.path.is_empty() and teng.tank > D.ENGINE_TANK * 0.5, 90.0),
			"at %s run %d tank %.1f" % [teng.cell, teng.run, teng.tank])


## Whole shifts from start to end: unattended, won, endless, and the city behind the menu.
func _shift_tests() -> void:
	game.endless = false  # not the mode of the player's save
	# Unattended: must end, cap must hold, alarms must queue.
	game.start_mission(1, 42)
	game.money = 0.0
	var cap: int = D.DIFFICULTY[1].max_tiles
	var peak := 0
	var held := false
	var t := 0.0
	while game.is_playing() and t < 1200.0:
		game.step(DT)
		t += DT
		peak = maxi(peak, game.grid.burning_count())
		held = held or game.alarm_waiting
	check("fire load never exceeds cap", peak <= cap, "peak %d of %d tiles" % [peak, cap])
	check("alarms held back at capacity", held)
	check("unattended mission ends", not game.is_playing(), "won=%s t=%.0fs lost=%d bld=%d" % [game.won, game.mission_time, game.victims_lost, game.buildings_lost])
	check("score computed", game.last_score >= 0, "score %d" % game.last_score)

	game.start_mission(0, 99)
	game.schedule.clear()
	for i in game.grid.intensity.size():
		game.grid.intensity[i] = 0.0
	game.step(DT)
	check("all fires out after last alarm = victory", game.won and not game.is_playing(), "burning %d, crashes %d, cats %d, bins %d, trees %d, grass %d, gas %d, floods %d, storm %s" % [game.grid.burning_count(),
		game.accidents.size(), game.cat_calls.size(), game.bin_fires.size(), game.fallen_trees.size(), game.grass_fires.size(),
		game.gas_leaks.size(), game.floods.size(), game.storm != null])

	# Endless mode: alarms never run out, all fires out doesn't end it, only losses or End shift.
	game.endless = true
	game.start_mission(0, 99)
	run_until(func(): return game.alarms_run > 0, 20.0)
	check("endless: the first alarm waits too", absf(game.mission_time - D.FIRST_CALL_WAIT) < 0.3, "at %.1fs" % game.mission_time)
	game.money = 99999.0
	var queued_ok := true
	var alarms_seen := 0
	var gap_last := 0.0
	var t_end := 0.0
	while t_end < 1500.0 and game.is_playing():
		# Keep the block safe so only the alarm queue matters.
		for i in game.grid.intensity.size():
			game.grid.intensity[i] = 0.0
		for v in game.victims.duplicate():
			game.on_victim_saved(v, false)
		for w in game.accidents.duplicate():
			game.incident_dir.on_accident_cleared(w)  # crashes count toward the incident cap too
		game.step(1.0)
		t_end += 1.0
		queued_ok = queued_ok and game.schedule.size() >= 1
	alarms_seen = game.alarms_run
	check("endless: still on shift after 25 minutes with every fire out", game.is_playing() and queued_ok,
		"%d alarms, playing %s" % [alarms_seen, game.is_playing()])
	check("endless: alarms keep coming past the mission schedule", alarms_seen > D.SCHEDULE.size() + 10, "%d alarms" % alarms_seen)
	# The newest alarm's planned gap (an alarm that has to wait is pushed later, which
	# would shorten the gap measured between queued times).
	if not game.schedule.is_empty():
		gap_last = float(game.schedule.back().get("gap", 0.0))
	check("endless: alarms come faster as the shift goes on", gap_last < D.ENDLESS_START_GAP and gap_last >= D.ENDLESS_MIN_GAP, "gap %.1fs" % gap_last)
	game.end_shift()
	check("endless: End shift scores the run", not game.is_playing() and game.last_score > 0
		and game.score_lines.any(func(l): return l.begins_with("Alarms answered")), "score %d" % game.last_score)
	game.endless = true
	game.start_mission(1, 7)
	game.victims_lost = 99
	game.step(DT)
	check("endless: losses still end the shift", not game.is_playing() and not game.won)
	game.endless = false

	# The city behind the main menu: the autopilot runs an endless Easy shift.
	var bank0: int = game.bank
	var vehicles0: Array = game.station_vehicles.duplicate()
	game.start_mission(1, 7, true)  # varies by town: over seeds 7-10 one (8) keeps a single fire all along
	check("menu city: counts as the menu, not a mission", game.is_in_menu() and not game.in_mission() and game.difficulty == 0)
	var engines0: Array = game.units.filter(func(u): return u.kind == MobileUnitScript.Kind.ENGINE)
	check("menu city: shows at least two engines and a carrier", engines0.size() >= 2 and game.transports.size() >= 1,
		"%d engines, %d carriers" % [engines0.size(), game.transports.size()])
	check("menu city: opens on a block already well alight", game.grid.burning_count() >= 4, "%d tiles" % game.grid.burning_count())
	var left: Array = [-1.0, -1.0]
	var burn_secs := 0.0
	var dt_run := 0.0
	while dt_run < 400.0:
		game.demo_think(DT)
		game.step(DT)
		dt_run += DT
		if game.grid.burning_count() > 0:
			burn_secs += DT
		for k in mini(2, engines0.size()):
			if left[k] < 0.0 and not engines0[k].at_home:
				left[k] = dt_run
	check("menu city: the first engine rolls out at once", left[0] >= 0.0 and left[0] < 2.0, "at %.1fs" % left[0])
	check("menu city: the second follows right behind", left[1] > left[0] + 1.5 and left[1] < left[0] + 6.0, "at %.1fs" % left[1])
	check("menu city: something is burning at least half the time", burn_secs > 0.5 * dt_run, "%.0f of %.0fs, %d lost" % [burn_secs, dt_run, game.buildings_lost])
	check("menu city: alarms keep coming and it never ends", game.alarms_run >= 3 and game.is_playing(), "%d alarms" % game.alarms_run)
	check("menu city: the station is left alone", game.bank == bank0 and game.station_vehicles == vehicles0)
	_music_tests()


## Music moods (music.gd): advanced by hand, without players.
func _music_tests() -> void:
	var Music = load("res://scripts/audio/music.gd")
	var M = Music.Mood
	check("music: the menu track plays behind the menu city", game.audio.music.mood_of(game) == M.MENU)
	game.demo = false
	for m in Music.TRACKS:
		for t in Music.TRACKS[m]:
			var probe = Music.new()
			var s: AudioStreamOggVorbis = probe.stream(t)
			check("music %s: loops unless it plays once, loop start inside the track" % t,
				s.get_length() > 50.0 and s.loop == (m != M.DONE) and s.loop_offset < s.get_length() - 60.0 * int(s.loop_offset > 0.0),
				"%.1fs, from %.2fs" % [s.get_length(), s.loop_offset])
			probe.free()

	var mu = Music.new()
	var run := func(secs: float, call_open: bool) -> void:
		var t := 0.0
		while t < secs:
			mu.advance(0.05, mu.shift_mood(call_open))
			t += 0.05
	mu.advance(0.05, M.MENU)
	run.call(6.0, false)
	check("music: a shift opens with a quiet track, the menu track is gone",
		mu.mood == M.QUIET and mu.track in Music.TRACKS[M.QUIET] and mu.fades.keys() == [mu.track])
	run.call(0.3, true)
	run.call(1.0, false)
	check("music: a call count that flickers does not switch the track", mu.mood == M.QUIET)
	run.call(3.0, true)
	var call_track: String = mu.track
	check("music: a call brings a call track", mu.mood == M.CALL and call_track in Music.TRACKS[M.CALL])
	run.call(400.0, true)
	check("music: the same track stays while any call is open", mu.track == call_track and mu.fades.keys() == [call_track])
	run.call(1.0, false)
	run.call(1.0, true)
	check("music: a call that comes as the last one ends keeps the track", mu.track == call_track and mu.mood == M.CALL)
	run.call(2.5, false)
	var done_track: String = mu.track
	check("music: the last call done fades over to a call-completed track", mu.mood == M.DONE
		and done_track in Music.TRACKS[M.DONE] and mu.fades.has(call_track) and mu.fades[done_track] > 0.0 and mu.fades[done_track] < 1.0)
	run.call(20.0, false)
	check("music: ... which then plays alone", mu.mood == M.DONE and mu.fades.keys() == [done_track])
	run.call(50.0, false)
	check("music: ... once, then a quiet track", mu.mood == M.QUIET and mu.fades.keys() == [mu.track])
	run.call(3.0, true)
	run.call(5.0, false)
	run.call(3.0, true)
	check("music: a new call cuts the call-completed track short", mu.mood == M.CALL)
	mu.leave_shift()
	run.call(3.0, false)
	check("music: a shift left during a call does not count it as completed", mu.mood == M.QUIET)
	var heard := {}
	for i in 60:
		run.call(1.0, true)
		heard[mu.track] = true
		run.call(2.0, false)
		heard[mu.track] = true
		mu.leave_shift()
		mu.mood = M.NONE
		run.call(0.1, false)
		heard[mu.track] = true
	check("music: every track of a mood gets its turn", heard.size() == 6, "%d of 6" % heard.size())
	mu.free()


## Water supply, hose crews, engines and transports: one self-contained scenario each,
## on a fresh map with no fire, so one scenario's crews never meddle with the next.
func _water_tests() -> void:
	_water_reach()
	_water_closest()
	_water_hose_crew()
	_water_tap()
	_water_engine()
	_water_sent_off_early()
	_water_refill_on_source()
	_water_head_on()
	_water_rides()
	_water_vans()
	_exit_side_tests()


## Fresh map, no fire, money to spare; prints the scenario name so failures are easy to place.
func _scenario(name: String) -> FireGrid:
	print("  --- %s" % name)
	_quiet_start()
	game.money = 9000.0
	return game.grid


## A hose crew deployed at tile c, dropped off and charged (wet).
func _wet_crew_at(c: Vector2i) -> Node3D:
	game.deploy_hose_crew(c, D.Agent.WATER)
	var a: Node3D = game.crews[game.crews.size() - 1]
	run_until(func(): return a.wet and a.cell == c, 150.0)
	return a


## Every building burns in turn: for each of its tiles, and for the building as a whole, the engine's parking
## spot has a water source in reach of the basic hose, and so has a place a hose crew can spray from.
func _check_all_wet() -> void:
	var g: FireGrid = game.grid
	var had: Array = game.career.nodes
	game.career.nodes = had.filter(func(id: String) -> bool: return id != "hose")
	var engine := {}  # tile -> a source in reach (find_supply is slow: once per tile)
	var crew := {}
	var wet := func(c: Vector2i, known: Dictionary, for_engine: bool) -> bool:
		if not known.has(c):
			known[c] = not game.find_supply(c, null, for_engine).is_empty()
		return known[c]
	var bad: Array[String] = []
	for b in g.building_names.size():
		var tiles: Array = g.building_tiles[b]
		for t: Vector2i in tiles:
			g.intensity[g.idx(t)] = 1.0
		if not wet.call(Autopilot._engine_spot(game, tiles), engine, true):
			bad.append("%s: engine" % g.building_names[b])
		for t: Vector2i in tiles:
			if not wet.call(Autopilot._engine_spot(game, [t]), engine, true):
				bad.append("%s %s: engine" % [g.building_names[b], t])
			var ok := false
			for y in range(-3, 4):
				for x in range(-3, 4):
					var c := t + Vector2i(x, y)
					ok = ok or (Vector2(x, y).length() <= D.HANDLINE_RANGE - 0.5 and g.in_bounds(c) \
						and not g.lake_set.has(c) and game.can_deploy_crew(c) and not game.fire_close(c) and wet.call(c, crew, false))
			if not ok:
				bad.append("%s %s: crew" % [g.building_names[b], t])
		for t: Vector2i in tiles:
			g.intensity[g.idx(t)] = 0.0
	check("water in hose reach at every building", game.hose_reach() == D.HOSE_REACH and bad.is_empty(),
		"%d without: %s" % [bad.size(), ", ".join(bad.slice(0, 8))])
	game.career.nodes = had


func _water_reach() -> void:
	game.district = "random"
	game.city_seed = 26995  # 22 building tiles had no water here before hydrant_plan.gd
	_scenario("every building can be fought: a random city")
	_check_all_wet()
	game.district = "elm"
	game.city_seed = 1
	var g := _scenario("every building can be fought: Elm Park")
	_check_all_wet()

	# Supply lines keep to the sidewalks: no more road tiles than the shortest line, fewer
	# where a sidewalk way is in reach, and the hose lies on the paved strip.
	var more_road := 0
	var fewer_road := 0
	var lines := 0
	var road_of := func(p: Array) -> int:
		var n := 0
		for k in range(1, p.size() - 1):
			n += 1 if g.is_street(p[k]) else 0
		return n
	for i in range(0, g.mat.size(), 3):
		var c := g.cell_of(i)
		if not g.is_street(c):
			continue
		var r: Dictionary = game.find_supply(c, null, true)
		if r.is_empty() or r.path.size() < 4:
			continue
		var goal: Vector2i = r.path[r.path.size() - 1]
		var short: Array[Vector2i] = g.bfs_path(c, {goal: true}, game.hose_passable)
		lines += 1
		var a: int = road_of.call(r.path)
		var b: int = road_of.call(short)
		if a > b:
			more_road += 1
		elif a < b:
			fewer_road += 1
	check("supply lines never take more road than the shortest line", lines > 20 and more_road == 0,
		"%d lines, %d with more road" % [lines, more_road])
	check("... and keep off the road where a sidewalk way is in reach", fewer_road > 0, "%d of %d lines" % [fewer_road, lines])
	var off_strip := 0
	var strips := 0
	for i in g.mat.size():
		var c := g.cell_of(i)
		var sides: Array[int] = g.walk_sides(c)
		if sides.size() != 1:
			continue
		strips += 1
		var d: Vector2i = g.DIRS[sides[0]]
		var rel: Vector3 = game.hose_spot(c) - game.cell_to_world(c)
		var out := rel.x * d.x + rel.z * d.y  # towards the road
		if out < game.TILE * 0.5 - D.SIDEWALK_W - 0.01:
			off_strip += 1
	check("a hose on a sidewalk tile lies on its paved strip", strips > 0 and off_strip == 0, "%d of %d off the strip" % [off_strip, strips])

	# No source in reach: can't set up.
	var saved_points: Array = game.water_points.duplicate()
	game.water_points.clear()
	check("no source in reach = can't place a hose crew", game.deploy_hose_crew(Vector2i(5, 3), D.Agent.WATER) == null)
	game.water_points = saved_points


## Two hydrants on the street along rows 14 and 15, nothing else: `near` across the street from
## `at`, `far` a little further along its own side. Returns [near, far].
func _two_hydrants(near: Vector2i, far: Vector2i) -> Array:
	var out := []
	for c in [near, far]:
		var wp := WaterPointScript.new()
		game.world.add_child(wp)
		wp.setup(game, c, D.Src.HYDRANT)
		out.append(wp)
	game.water_points.assign(out)
	return out


func _water_closest() -> void:
	var g := _scenario("the closest hydrant, even across the street")
	var saved_points: Array = game.water_points.duplicate()
	# A hose crew on the sidewalk: 6 tiles to the hydrant across, 7 to the one on its side.
	var at := Vector2i(31, 13)
	var pts := _two_hydrants(Vector2i(35, 15), Vector2i(37, 14))
	var tidy: Array[Vector2i] = g.cheap_path(at, {pts[0].cell: true, pts[1].cell: true}, game.hose_passable, game.hose_cost)
	check("the farther hydrant has the tidier way", not tidy.is_empty() and tidy.back() == pts[1].cell, "%s" % [tidy])
	var r: Dictionary = game.find_supply(at)
	check("hose crew: a near hydrant across the street beats a farther one on its side", r.get("src") == pts[0], "%s" % r)
	var on_road: Array = r.get("path", []).slice(1, -1).filter(func(c): return g.is_street(c))
	check("... the line keeps to the sidewalk and crosses only once", r.path.size() == 7 and on_road.size() == 1, "%s" % [r.path])
	var full: Array[Node3D] = []
	for k in D.OUTLETS_HYDRANT:
		var e: Node3D = game.station_mgr.spawn_vehicle("engine")
		e.supply = pts[0]
		full.append(e)
	check("... with no outlet left there: the next closest", game.find_supply(at).get("src") == pts[1])
	for e in full:
		e.supply = null
	pts[0].broken = true
	check("... the same with a broken one", game.find_supply(at).get("src") == pts[1])
	pts[0].broken = false
	game.deploy_hose_crew(at, D.Agent.WATER)
	var crew: Node3D = game.crews.back()
	check("... a crew sent there couples up across the street", run_until(func(): return crew.riding == null, 90.0)
		and crew.supply == pts[0], "src %s" % crew.supply)
	game.dismiss_crew(crew)

	# An engine in the lane along row 15: the near hydrant is on the other lane's side.
	at = Vector2i(31, 15)
	game.water_points.clear()
	for k in range(-4, 5):
		game.traffic.clear_tile(at + Vector2i(k, 0))  # a car pulled over there would take the parking spot
	var eng: Node3D = _engine_to(at)
	check("... it is sent to that tile", eng.goal == at, "goal %s" % eng.goal)
	run_until(func(): return eng.path.is_empty() and eng.cell == at, 90.0)
	pts = _two_hydrants(Vector2i(34, 14), Vector2i(36, 15))
	tidy = g.road_path(at, {pts[0].cell: true, pts[1].cell: true}, game.hose_passable)
	check("the farther hydrant is the easier drive", not tidy.is_empty() and tidy.back() == pts[1].cell, "%s" % [tidy])
	r = game.find_supply(at, eng, true)
	check("engine: its crew takes the near hydrant across the street", r.get("src") == pts[0], "%s" % r)
	check("... and so does an engine that drives its line back", r.has("drive") and game.drive_supply(r).src == pts[0], "%s" % r)
	eng.tank = 0.0
	eng._plan_refill()
	check("... and one that drives off to refill", eng.cell == at and eng.run == FireEngineScript.Run.TO_REFILL and eng.goal == pts[0].cell,
		"at %s run %d goal %s" % [eng.cell, eng.run, eng.goal])
	game.water_points.assign(saved_points)


func _water_hose_crew() -> void:
	var g := _scenario("hose crew lays its line and sprays")
	# Crew A lays a line to the nearest source (a hydrant); it doesn't spray until charged.
	game.deploy_hose_crew(Vector2i(11, 5), D.Agent.WATER)
	var a: Node3D = game.crews[game.crews.size() - 1]
	var van: Node3D = a.riding
	check("hose crew rides out of the fire station in a transport", van != null and g.station_set.has(a.cell)
		and a.dest == Vector2i(11, 5) and not a.visible and not a.in_traffic())
	check("no hose crew on the station lot", not game.can_deploy_crew(g.station_tiles[0]))
	check("transport drops the crew off at the kerb", run_until(func(): return a.riding == null, 90.0)
		and g.mat[g.idx(van.cell)] == D.Mat.ROAD and not g.station_set.has(van.cell) and a.visible,
		"van at %s" % [van.cell])
	var drop_d := absi(van.cell.x - 11) + absi(van.cell.y - 5)
	check("drop-off is the kerb nearest the crew's spot", drop_d <= 3, "%d tiles away" % drop_d)
	check("crew lays a supply line to the nearest source", a.supply in game.water_points and a.st == HoseCrewScript.St.TO_SOURCE, "path %s" % [a.hose_path])
	run_until(func(): return a.cell != van.cell, 10.0)
	check("transport parks out of the traffic", van.st == van.St.PARKED and not van.in_traffic() and not game.tile_taken(van.cell, null))
	var fire_c: Vector2i = g.building_tiles[1][4]
	g.ignite(fire_c, D.Fire.NORMAL, 0.6, false, true, true)
	var heat0: float = g.intensity[g.idx(fire_c)]
	game.step(0.5)
	check("no spraying while the line is being laid", g.intensity[g.idx(fire_c)] >= heat0)
	var src_tile: Vector2i = a.hose_path[a.hose_path.size() - 1]
	check("crew walks to the water source before laying hose",
		run_until(func(): return a.st == HoseCrewScript.St.LAYING, 20.0) and a.cell == src_tile, "at %s, source %s" % [a.cell, src_tile])
	check("crew lays the hose walking back to its spot", run_until(func(): return a.is_deployed(), 20.0) and a.cell == Vector2i(11, 5))
	check("crew walks to the source, lays hose back, gets water", run_until(func(): return a.wet, 40.0), "st %d" % a.st)
	check("continuous stream knocks the fire down", run_until(func(): return not g.is_burning(fire_c), 80.0))

	# Wrong agent: a charged water crew next to an oil fire holds its fire.
	var oil_c := Vector2i(-1, -1)
	for bt in g.building_tiles[1]:
		if Vector2(bt - a.cell).length() <= D.HANDLINE_RANGE - 0.5:
			oil_c = bt
	g.ignite(oil_c, D.Fire.OIL, 0.5, false, true, true)
	var oil0: float = g.intensity[g.idx(oil_c)]
	var burning0: int = g.burning_count()
	for k in 20:
		a.advance(0.1)  # spray logic only; no fire growth in between
	check("water crew holds fire on oil instead of making it worse", a.target.x < 0 and a.holding
		and g.intensity[g.idx(oil_c)] <= oil0 and g.burning_count() == burning0, "target %s holding %s" % [a.target, a.holding])
	check("... its chip stays until another agent or no such fire", not a._agent_fits(D.Agent.WATER) and a._agent_fits(D.Agent.FOAM))
	g.intensity[g.idx(oil_c)] = 0.0
	check("... and goes with the fire", a._agent_fits(D.Agent.WATER))

	# Moving within hose reach of the same source: take the line along, no new trip.
	run_until(func(): return a.wet, 40.0)
	var src0: Node = a.supply
	check("crew moves within reach dragging its hose", a.order_move(Vector2i(11, 7)) and a.dragging and a.supply == src0)
	var fetched := [false]
	var moved_wet := run_until(func():
		fetched[0] = fetched[0] or a.st == HoseCrewScript.St.TO_SOURCE
		return a.wet and a.cell == Vector2i(11, 7), 10.0)
	check("dragged hose: water again without a new trip to the source", moved_wet and not fetched[0] and a.supply == src0,
		"st %d wet %s fetched %s" % [a.st, a.wet, fetched[0]])
	check("sent on while dragging: the line stays coupled", a.order_move(Vector2i(11, 5)) and run_until(func(): return a.st == HoseCrewScript.St.MOVING, 5.0)
		and a.order_move(Vector2i(12, 7)) and a.dragging and a.supply == src0)
	fetched[0] = false
	check("... all the way to the new spot", run_until(func():
		fetched[0] = fetched[0] or a.supply != src0
		return a.wet and a.cell == Vector2i(12, 7), 15.0) and not fetched[0] and a.hose_path[0] == a.cell, "at %s st %d" % [a.cell, a.st])
	a._plan_route()  # (a new trip to the source)
	check("sent on while laying the hose: they walk on with it", run_until(func(): return a.st == HoseCrewScript.St.LAYING, 30.0)
		and a.order_move(Vector2i(11, 7)) and a.dragging and a.supply != null)
	var src1: Node = a.supply
	fetched[0] = false
	check("... and it is charged at the new spot", run_until(func():
		fetched[0] = fetched[0] or a.supply != src1
		return a.wet and a.cell == Vector2i(11, 7), 30.0) and not fetched[0], "at %s st %d" % [a.cell, a.st])
	check("moving out of hose reach fetches water again", a.order_move(Vector2i(2, 13)) and not a.dragging)
	run_until(func(): return a.st == HoseCrewScript.St.TO_SOURCE, 5.0)


func _water_tap() -> void:
	var g := _scenario("second crew taps a charged line")
	var a: Node3D = _wet_crew_at(Vector2i(11, 5))
	check("first crew charged at its spot", a.wet and a.cell == Vector2i(11, 5))
	# Crew B taps into A's charged line (wye) instead of running back to the hydrant.
	var tap_tile := Vector2i(-1, -1)
	for i in g.mat.size():
		var n := g.cell_of(i)
		if game.can_deploy_crew(n) and not a.hose_path.has(n):
			var fs: Dictionary = game.find_supply(n)
			if not fs.is_empty() and fs.src == a:
				tap_tile = n
				break
	game.deploy_hose_crew(tap_tile, D.Agent.FOAM)
	var b: Node3D = game.crews[game.crews.size() - 1]
	run_until(func(): return b.riding == null, 90.0)  # rides out in a transport first
	check("second crew taps the charged line", b.supply == a, "at %s, src %s" % [tap_tile, b.supply])
	check("tapped crew gets water", run_until(func(): return b.wet, 40.0))
	game.dismiss_crew(a)
	a.free()  # the harness never reaches the end of a frame, so free it now like the real game would
	game.step(0.05)
	check("dismissing the relay crew cuts the tapped crew's water at once", not b.wet, "st=%d supply=%s line=%s" % [b.st, b.supply, b.line_done])
	check("tapped crew reconnects elsewhere", run_until(func(): return b.wet, 40.0), "src %s" % b.supply)


## Driven straight onto a hydrant (no fire there): the engine fills its tank on the spot.
func _water_refill_on_source() -> void:
	_scenario("engine parked on a hydrant refills")
	var hyd = null
	var best := 1.0e9
	for wp in game.water_points:  # nearest hydrant to the station
		if wp.kind == D.Src.HYDRANT:
			var d: float = Vector2(wp.cell - Vector2i(24, 26)).length()
			if d < best:
				best = d
				hyd = wp
	check("map has a hydrant", hyd != null)
	if hyd == null:
		return
	var eng: Node3D = _engine_to(hyd.cell)
	check("engine can be sent onto the hydrant", eng != null)
	if eng == null:
		return
	eng.tank = D.ENGINE_TANK * 0.3
	check("engine stops on the hydrant and fills up there", run_until(func(): return eng.cell == hyd.cell and eng.run == FireEngineScript.Run.FILLING, 60.0),
		"at %s run %d (hydrant %s)" % [eng.cell, eng.run, hyd.cell])
	check("tank full, filling done", run_until(func(): return eng.tank >= D.ENGINE_TANK and eng.run == FireEngineScript.Run.NONE, 60.0),
		"tank %.1f" % eng.tank)
	check("it stays where it was parked", eng.cell == hyd.cell and eng.path.is_empty())


## A lasting fire near tile (16, 9), just out of deck gun reach: keeps an engine parked there on scene.
func _fire_out_of_reach(g: FireGrid) -> void:
	for i in g.mat.size():
		var n := g.cell_of(i)
		var dd: Vector2i = n - Vector2i(16, 9)
		if g.mat[i] != D.Mat.ROAD and not g.water_at.has(n) and dd.x == D.INCIDENT_RADIUS - 1 and absi(dd.y) <= 3 \
				and Vector2(dd).length() > D.ENGINE_RANGE + 1.0:
			g.ignite(n, D.Fire.NORMAL, 0.5, false, true, true)
			g.fuel[i] = 1000.0  # burns on for the rest of the test
			check("a fire nearby keeps the engine on scene", g.is_burning(n))
			break


func _water_engine() -> void:
	var g := _scenario("engine lays a line, feeds crews, relays")
	# Engine with water aboard parks at its spot; a crew member lays the line from the hydrant.
	# An incident nearby (just out of deck gun reach) keeps it on scene working.
	_fire_out_of_reach(g)
	var eng: Node3D = _engine_to(Vector2i(16, 9))
	check("engine rolls out of the fire station", eng != null and g.station_set.has(eng.cell))
	check("engine with a full tank parks first, crew walks the hose", run_until(func(): return eng.run == FireEngineScript.Run.CREW_LAYING, 30.0)
		and eng.cell == Vector2i(16, 9) and eng.layer != null and eng.layer.visible, "at %s run %d" % [eng.cell, eng.run])
	# One steady pace along the line: every step covers the same ground, however far apart
	# the spots along the hose lie (sidewalk, corners, the engine itself).
	var pace := 0.05
	var worst := 0.0
	var t := 0.0
	while t < float(eng.lay_end):
		var t2: float = eng._lay_move(t, float(eng.lay_end), pace)
		if t2 < float(eng.lay_end) and (floori(t2) == floori(t) or is_equal_approx(t2, ceilf(t))):  # within one segment, not the last step
			worst = maxf(worst, absf(eng._lay_point(t).distance_to(eng._lay_point(t2)) - pace * game.tile_size))
		t = t2
	check("the hose crew walks the line at one steady pace", worst < 0.01, "off by %.3f m" % worst)
	# The line is laid from the engine out to the hydrant (FIREGAME-139): it runs from the
	# engine to the crew member while they walk out.
	run_until(func(): return eng.lay_pos >= 1.0 or eng.lay_phase != FireEngineScript.Lay.OUT, 10.0)
	var pts: PackedVector3Array = eng.supply_line.points
	check("crew pays out the line from the engine as they walk to the hydrant", eng.lay_phase == FireEngineScript.Lay.OUT
		and pts.size() >= 2 and pts[0].distance_to(eng.global_position) < 0.01 and pts[pts.size() - 1].distance_to(eng.layer.global_position) < 0.5,
		"phase %d, %d points" % [eng.lay_phase, pts.size()])
	# Water flows from the coupling on, not only once the crew member is back (FIREGAME-203).
	eng.tank = eng.tank_max() * 0.3
	var low: float = eng.tank
	var early := [false]  # supplied or refilled before the line was coupled
	run_until(func():
		if eng.lay_phase == FireEngineScript.Lay.OUT:
			early[0] = early[0] or eng.wet or eng.line_done or eng.is_supply_ready() or eng.tank > low
		return eng.lay_phase == FireEngineScript.Lay.BACK, 30.0)
	check("no water while the crew still walks out with the hose", not early[0] and eng.tank <= low, "tank %.1f of %.1f" % [eng.tank, low])
	check("crew couples at the hydrant and walks back", run_until(func(): return eng.lay_phase == FireEngineScript.Lay.BACK, 30.0)
		and eng.cell == Vector2i(16, 9), "pos %.1f of %d" % [eng.lay_pos, eng.lay_end])
	check("coupled: water flows while the crew member walks back", run_until(func(): return eng.wet, 5.0)
		and eng.run == FireEngineScript.Run.CREW_LAYING and eng.layer.visible and eng.is_supply_ready(), "run %d wet %s" % [eng.run, eng.wet])
	low = eng.tank
	run_until(func(): return false, 0.5)
	check("... the tank fills meanwhile", eng.tank > low and eng.run == FireEngineScript.Run.CREW_LAYING, "%.1f -> %.1f, run %d" % [low, eng.tank, eng.run])
	check("... and the texts say so", "filling tank" in eng.label.text and "walking back" in eng.display_name()
		and "filling the tank" in eng.display_name(), "%s | %s" % [eng.label.text.replace("\n", " / "), eng.display_name()])
	var early_feed: Dictionary = game.find_supply(Vector2i(15, 9))
	check("... and crews can already draw on the engine", not early_feed.is_empty() and early_feed.src == eng)
	check("crew climbs back aboard once the line is laid", run_until(func(): return eng.run == FireEngineScript.Run.NONE, 30.0)
		and not eng.layer.visible)
	check("engine has red and blue roof beacons", eng.beacons.size() == 2 and eng.beacon_lights.size() == 2)
	check("engine fetches water from a hydrant", run_until(func(): return eng.wet, 40.0), "src %s" % eng.supply)
	var feed: Dictionary = game.find_supply(Vector2i(15, 9))
	check("engine is a water source for nearby crews", not feed.is_empty() and feed.src == eng)
	# A second engine with no hydrant or pond in reach relays from the hooked-up one,
	# coupling up beside it (not under it).
	var relay_spot := Vector2i(-1, -1)
	for i in g.mat.size():
		var rc: Vector2i = g.cell_of(i)
		if g.mat[i] != D.Mat.ROAD or g.station_set.has(rc) or g.is_burning(rc) or rc == eng.cell:
			continue
		var only_eng: Dictionary = game.find_supply(rc, null, true)
		if only_eng.is_empty() or only_eng.src != eng:
			continue
		relay_spot = rc
		break
	check("a spot exists where the nearest engine supply is the hooked-up engine", relay_spot.x >= 0)
	if relay_spot.x >= 0:
		game.money = 5000.0
		var eng2: Node3D = _engine_to(relay_spot)
		eng2.tank = 0.0  # empty tank: the engine drives to the source itself
		eng2.order_move(relay_spot)
		var beside := [false]  # array: lambdas capture locals by value
		var couple_at := [Vector2i(-1, -1)]
		check("second engine drives beside the first to couple up", run_until(func():
			if eng2.run == FireEngineScript.Run.LAYING and couple_at[0].x < 0:
				couple_at[0] = eng2.cell
				beside[0] = eng2.cell != eng.cell and absi(eng2.cell.x - eng.cell.x) + absi(eng2.cell.y - eng.cell.y) == 1
			return eng2.run == FireEngineScript.Run.LAYING, 60.0) and beside[0], "coupled at %s, eng at %s" % [couple_at[0], eng.cell])
		check("coupling up doesn't fill the tank at once", eng2.tank < D.ENGINE_TANK * 0.5, "tank %.1f" % eng2.tank)
		check("second engine relays water from the first", run_until(func(): return eng2.wet, 60.0) and eng2.supply == eng,
			"src %s" % eng2.supply)
		check("relay line ends at the source engine", eng2.hose_path[eng2.hose_path.size() - 1] == eng.cell)
		var t_wet: float = eng2.tank
		run_until(func(): return false, 1.0)
		check("... hooked up, the tank climbs back up bit by bit", eng2.tank > t_wet and eng2.tank < D.ENGINE_TANK,
			"%.1f -> %.1f" % [t_wet, eng2.tank])
		check("... and the label shows it filling", "filling tank" in eng2.label.text, eng2.label.text.replace("\n", " / "))
		check("tank full in the end", run_until(func(): return eng2.tank >= D.ENGINE_TANK, 30.0), "tank %.1f" % eng2.tank)
		# The source engine rolls up its line and stays parked: nothing comes through it any more.
		eng._unhook()
		eng2._idle(0.01)
		check("the source engine without a line of its own: the second lets go and looks for other water", eng2.supply != eng)
		eng2.order_return()
		run_until(func(): return not game.units.has(eng2), 60.0)
	eng.order_move(Vector2i(24, 7))
	check("engine that drives off loses its hookup", not eng.wet and not eng.is_supply_ready())


## Ordered off while the crew member walks back from the coupling: the line is shut and rolled up
## first, and the engine leaves only with them aboard.
func _water_sent_off_early() -> void:
	var g := _scenario("engine sent off while its crew walks back from the hydrant")
	_fire_out_of_reach(g)
	var eng: Node3D = _engine_to(Vector2i(16, 9))
	run_until(func(): return eng.run == FireEngineScript.Run.CREW_LAYING, 30.0)
	eng.tank = 0.0
	check("tank dry on the way out: the engine waits for the line", run_until(func(): return eng.lay_phase == FireEngineScript.Lay.BACK, 30.0)
		and eng.run == FireEngineScript.Run.CREW_LAYING and eng.tank <= 0.0, "run %d tank %.1f" % [eng.run, eng.tank])
	check("... and has water again before the crew member is back", run_until(func(): return eng.tank > 0.0, 5.0)
		and eng.wet and eng.run == FireEngineScript.Run.CREW_LAYING, "run %d wet %s" % [eng.run, eng.wet])
	var stood: Vector2i = eng.cell
	eng.order_move(Vector2i(24, 7))
	check("sent off then: it packs up first, the water is off", eng.run == FireEngineScript.Run.PACKING and eng.rolling
		and not eng.wet and not eng.is_supply_ready())
	var left_early := [false]
	check("... and drives once the crew member is aboard", run_until(func():
		left_early[0] = left_early[0] or (eng.layer.visible and eng.cell != stood)
		return eng.cell != stood, 60.0) and not left_early[0] and not eng.layer.visible)


func _water_head_on() -> void:
	_scenario("engines meeting head-on")
	# Hitboxes: two engines meeting head-on along a road never share a tile.
	game.money = 5000.0
	var e1: Node3D = _engine_to(Vector2i(3, 8))
	var e2: Node3D = _engine_to(Vector2i(22, 7))
	var settled := func(): return e1.path.is_empty() and e2.path.is_empty() and e1.run == FireEngineScript.Run.NONE and e2.run == FireEngineScript.Run.NONE
	run_until(settled, 60.0)
	e1.order_move(Vector2i(21, 8))
	e2.order_move(Vector2i(4, 7))
	var overlaps := 0
	var t := 0.0
	while t < 60.0 and not (settled.call() and e1.cell == Vector2i(21, 8)):
		var was := [e1.cell, e2.cell]
		game.step(DT)
		t += DT
		if e1.cell == e2.cell or (e1.cell == was[1] and e2.cell == was[0] and e1.cell != e2.cell):
			overlaps += 1  # same tile, or swapped tiles (drove through each other)
	check("units never drive through each other", overlaps == 0, "%d overlapping steps" % overlaps)
	check("head-on engines get past each other", e1.cell == Vector2i(21, 8) and e2.cell == Vector2i(4, 7),
		"e1 %s  e2 %s after %.0fs" % [e1.cell, e2.cell, t])


func _water_rides() -> void:
	_scenario("crews ride out, relocate and go home")
	# Transport goes back to the station once its crew is dismissed.
	game.deploy_hose_crew(Vector2i(11, 5), D.Agent.WATER)
	var dc: Node3D = game.crews[game.crews.size() - 1]
	var dvan: Node3D = dc.riding
	run_until(func(): return dc.riding == null and dc.cell != dvan.cell, 90.0)
	game.dismiss_crew(dc)
	check("transport drives home when its crew is dismissed",
		run_until(func(): return not game.transports.has(dvan), 90.0), "van at %s st %d" % [dvan.cell, dvan.st])
	# Rescue crews ride out too.
	var rcrew: Node3D = _crew_to(Vector2i(11, 5))
	check("rescue crew rides out in a transport and walks on from the kerb",
		rcrew != null and rcrew.riding != null and run_until(func(): return rcrew.riding == null and rcrew.cell == Vector2i(11, 5), 90.0),
		"crew at %s" % [rcrew.cell if rcrew else Vector2i(-1, -1)])
	# Short moves are walked; long ones the crew rides its van.
	var rvan: Node3D = rcrew.van if rcrew else null
	check("rescue crew walks a short move, van stays parked", rcrew != null and rcrew.order_move(Vector2i(11, 6))
		and rcrew.boarding == null and rvan != null and rvan.st == rvan.St.PARKED)
	run_until(func(): return rcrew.cell == Vector2i(11, 6), 10.0)
	var far := Vector2i(44, 47)
	check("rescue crew calls its van for a long move", rcrew.order_move(far) and rcrew.boarding == rvan
		and rvan.st == rvan.St.PICKUP)
	check("crew gets back into the van", run_until(func(): return rcrew.riding == rvan, 30.0),
		"crew at %s, van at %s st %d" % [rcrew.cell, rvan.cell, rvan.st])
	check("van drops the crew near the far spot and they walk on",
		run_until(func(): return rcrew.riding == null and rcrew.cell == far, 120.0),
		"crew at %s, van at %s" % [rcrew.cell, rvan.cell])
	var rdrop := absi(rvan.cell.x - far.x) + absi(rvan.cell.y - far.y)
	check("van parked near the new spot", rdrop <= 4, "%d tiles away" % rdrop)
	# Hose crews too: pack up, ride, set up again far away.
	game.deploy_hose_crew(Vector2i(11, 6), D.Agent.WATER)
	var hcr: Node3D = game.crews[game.crews.size() - 1]
	run_until(func(): return hcr.is_deployed(), 120.0)
	var hfar := Vector2i(42, 46)
	check("hose crew relocating far rides its van", hcr.order_move(hfar)
		and run_until(func(): return hcr.riding != null, 30.0), "st %d" % hcr.st)
	check("hose crew sets up at the far spot", run_until(func(): return hcr.is_deployed() and hcr.cell == hfar, 150.0),
		"at %s st %d" % [hcr.cell, hcr.st])


## The carrier drives its crew to someone in building b (elm) and stops with the doors opening:
## {van, crew, v, kerb}.
func _doors_open_at(b: int) -> Dictionary:
	game.station_mgr.reset_station()
	_quiet_start()
	var van: Node3D = game.station_mgr.bay_vehicle(1)
	var v: Node3D = game.spawn_victim(VictimScript.Kind.TRAPPED, game.grid.building_tiles[b][0])
	van.order_move(v.cell, v)
	run_until(func(): return van.st == van.St.UNLOADING, 90.0)
	return {"van": van, "crew": van.crew, "v": v, "kerb": van._kerb_of(van.cell)}


## A crew gets out of its carrier on the side with the shorter walk to its job (FIREGAME-259).
func _exit_side_tests() -> void:
	print("  --- the crew gets out on the side nearer its job")
	var s := _doors_open_at(20)  # the carrier stops across the road from this house
	var van: Node3D = s.van
	var crew: Node3D = s.crew
	var v: Node3D = s.v
	run_until(func(): return crew.riding == null, 5.0)
	check("someone across the road: the crew gets out on the road side", crew.cell == van.cell - s.kerb,
		"van %s, kerb %s, out at %s" % [van.cell, s.kerb, crew.cell])
	check("... beside the carrier, not in it", not van.covers(crew.cell) and not van.stands_over(crew.position))
	check("... for a short walk", crew.path.size() <= 2, "%d tiles" % crew.path.size())
	var under := [0]
	check("... that never leads through the carrier", run_until(func():
		under[0] += int(van.stands_over(crew.position))
		return crew.cell == v.cell, 10.0) and under[0] == 0, "%d steps in it" % under[0])

	s = _doors_open_at(0)  # it stops right in front of this one
	van = s.van
	crew = s.crew
	run_until(func(): return crew.riding == null, 5.0)
	check("someone on the kerb side: the crew gets out there", crew.cell == van.cell + s.kerb and crew.path.size() <= 2,
		"van %s, kerb %s, out at %s, %d tiles" % [van.cell, s.kerb, crew.cell, crew.path.size()])

	s = _doors_open_at(20)
	van = s.van
	crew = s.crew
	crew.target_victim = null
	crew.scene = {}
	crew.ride_dest = Vector2i(-1, -1)
	game.on_victim_saved(s.v, false)
	run_until(func(): return crew.riding == null, 5.0)
	check("nothing to do: the crew gets out on the kerb side", crew.cell == van.cell + s.kerb,
		"van %s, kerb %s, out at %s" % [van.cell, s.kerb, crew.cell])

	s = _doors_open_at(20)
	van = s.van
	crew = s.crew
	crew.ride_to(van.cell - s.kerb * 2)
	run_until(func(): return crew.riding == null, 5.0)
	check("sent to a spot across the road: out on the road side too", crew.cell == van.cell - s.kerb,
		"van %s, kerb %s, out at %s" % [van.cell, s.kerb, crew.cell])
	run_until(func(): return van.st == van.St.PARKED and crew.path.is_empty(), 10.0)
	check("... and back in from there", crew.order_board(van) and run_until(func(): return crew.riding == van, 20.0))


func _water_vans() -> void:
	_scenario("vans: move, load, send home")
	# Vans: beacons on while parked; the player moves them, loads a crew, sends units home.
	game.deploy_hose_crew(Vector2i(11, 5), D.Agent.WATER)
	var mc: Node3D = game.crews[game.crews.size() - 1]
	var mv: Node3D = mc.riding
	run_until(func(): return mv.st == mv.St.PARKED and mc.cell != mv.cell, 90.0)
	check("parked van keeps its beacons flashing", mv.st == mv.St.PARKED and mv.light_bar.active)
	var far_spot := Vector2i(27, 23)
	var start_cell: Vector2i = mv.cell
	check("player can move a parked van", mv.order_move(far_spot)
		and run_until(func(): return mv.st == mv.St.PARKED and mv.cell != start_cell, 90.0)
		and absi(mv.cell.x - far_spot.x) + absi(mv.cell.y - far_spot.y) <= 4, "van at %s" % [mv.cell])
	check("moved van parks out of traffic with beacons on", not mv.in_traffic() and mv.light_bar.active)
	run_until(func(): return mc.is_deployed(), 30.0)
	check("crew moved onto the van gets in", mc.order_board(mv)
		and run_until(func(): return mc.riding == mv, 90.0) and mv.loaded and mv.st == mv.St.PARKED and not mc.visible,
		"riding %s st %d" % [mc.riding != null, mv.st])
	var spot2 := Vector2i(11, 5)
	check("van carries the loaded crew and drops them at the new spot", mv.order_move(spot2)
		and run_until(func(): return mc.riding == null and mc.visible and mc.is_deployed() and mc.cell == spot2, 120.0),
		"crew at %s st %d" % [mc.cell, mc.st])
	check("R: hose crew packs up, rides home in its van", mc.order_return()
		and run_until(func(): return not game.crews.has(mc) and not game.transports.has(mv), 150.0))
	var reng: Node3D = _engine_to(Vector2i(11, 7))
	run_until(func(): return reng.path.is_empty() and reng.cell == Vector2i(11, 7), 60.0)
	check("R: engine drives back into the station", reng.order_return()
		and run_until(func(): return not game.units.has(reng), 90.0))
	var rc3: Node3D = _crew_to(Vector2i(11, 5))
	run_until(func(): return rc3.riding == null and rc3.path.is_empty(), 90.0)
	var rvan3: Node3D = rc3.van
	check("R: rescue crew goes home (by van) and the van with it", rc3.order_return()
		and run_until(func(): return not game.units.has(rc3) and not game.transports.has(rvan3), 150.0))


## True if no script or shader of the game mentions the old Vefects asset pack.
func _no_vefects() -> bool:
	for dir in ["res://scripts", "res://shaders"]:
		for f in _files_in(dir):
			if FileAccess.get_file_as_string(f).contains("Vefects"):
				print("  Vefects mentioned in ", f)
				return false
	return not FileAccess.get_file_as_string("res://project.godot").contains("Vefects")


func _files_in(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") or f.ends_with(".gdshader") or f.ends_with(".gdshaderinc"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_files_in(dir + "/" + d))
	return out
