extends RefCounted
## Can the unit the player sends to an incident help there, and if not, who can? camera_input.gd asks at
## every order; ui/help_signal.gd shows the answer as pictures at the incident.
##
## A site is what is still to be done at the tapped incident: {at: the world point to show the signal at,
## needs: open jobs (see below), walkers: people there who walk out by themselves, agent: what puts out a
## fire that water makes worse, open_air: not a building}. {} where there is nothing to do.
## A unit that can do any one of the needs helps. The needs:
##   rescue: someone at ground level to bring out (a crash too); high: someone only the ladder truck reaches;
##   cat; saw / lift: a fallen tree; evac: residents of a gas leak; shut: a valve or cones, for any crew;
##   pump: a flood's pumps; fuel: spilt fuel to foam over; fire / fire_dry: a fire water helps against, and
##   one it makes worse; small: a bin or grass fire a rescue crew puts out too.

const D = preload("res://scripts/core/game_data.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const HoseCrewScript = preload("res://scripts/units/hose_crew.gd")
const Icons = preload("res://scripts/ui/icons.gd")

## Who to show for each need, best first, as [vehicle kind, role]; people come before things.
const HELPERS := {
	"rescue": [["carrier", "rescue"]],
	"high": [["ladder", "rescue"]],
	"cat": [["carrier", "rescue"], ["ladder", "rescue"]],
	"evac": [["carrier", "rescue"]],
	"shut": [["engine", ""], ["carrier", "rescue"]],
	"saw": [["carrier", "rescue"]],
	"pump": [["engine", ""]],
	"fuel": [["engine", ""]],
	"fire_dry": [["engine", ""]],
	"fire": [["engine", ""]],
}
const MAX_HELPERS := 2


## {ok: unit `sel` helps at `site` (or there is nothing to do), role: the same vehicle helps in its other
## role, sent and helpers: who was sent and who can help, as {type: vehicle type, badge: icon name or ""}}.
static func check(game: Node, sel: Node3D, site: Dictionary) -> Dictionary:
	var fine := {"ok": true, "role": false, "sent": {}, "helpers": []}
	var who := describe(game, sel)
	if who.is_empty() or site.is_empty() or (site.needs as Array).is_empty():
		return fine
	if (site.needs as Array).any(func(n): return _can(who, n, site)):
		return fine
	if site.walkers and who.kind == "carrier" and who.role == "rescue":
		return fine  # they fetch people who would find the way out themselves
	var out := {"ok": false, "role": false, "sent": _card(who, site), "helpers": []}
	if who.role != "":
		var other := who.duplicate()
		other.role = "attack" if who.role == "rescue" else "rescue"
		if (site.needs as Array).any(func(n): return _can(other, n, site)):
			out.role = true
			out.helpers = [_card(other, site)]
			return out
	out.helpers = _helpers(game, site)
	return out


## The unit as a helper: {vehicle: the vehicle it belongs to (a crew on foot counts as its vehicle), kind,
## type, role ("" for engines), water_only, switches: sent by the player it takes up the rescue role by
## itself where that is needed, manual}. {} for one that does no jobs.
static func describe(game: Node, sel: Node3D) -> Dictionary:
	if sel == null or not is_instance_valid(sel):
		return {}
	var out := {"vehicle": sel, "kind": "engine", "type": "engine", "role": "", "water_only": false, "switches": false, "manual": false}
	if sel.kind == MobileUnitScript.Kind.ENGINE or sel.kind == MobileUnitScript.Kind.ATTACK:
		var e = sel if sel.kind == MobileUnitScript.Kind.ENGINE else sel.engine
		if e == null or not is_instance_valid(e):
			return {}
		out.vehicle = e
		out.type = e.vtype
		out.water_only = not e.carries(D.Agent.FOAM)
		return out
	if sel.get("ladder") != null:
		out.kind = "ladder"
		out.type = sel.vtype
		out.role = "attack" if sel.ladder.mode == sel.ladder.Mode.ATTACK else "rescue"
		out.manual = sel.job.manual()
		return out
	var van = sel if sel.kind == MobileUnitScript.Kind.TRANSPORT else sel.get("van")
	out.kind = "carrier"
	out.type = "carrier"
	out.role = "attack" if sel is HoseCrewScript else "rescue"
	if van != null and is_instance_valid(van):
		if van.dropped == null or not is_instance_valid(van.dropped) or not van.dropped.alive:
			return {}  # its crew is lost: no picture of a vehicle explains that
		out.vehicle = van
		out.type = van.vtype
		out.role = game.station_mgr.wanted_role(van)
		out.switches = van == sel
	return out


static func _can(who: Dictionary, need: String, site: Dictionary) -> bool:
	var rescue: bool = who.role == "rescue"
	match who.kind:
		"engine":
			return need in ["fire", "shut", "pump"] or (need in ["fire_dry", "fuel"] and not who.water_only)
		"carrier":
			if need in ["fire", "fire_dry", "fuel"]:
				return not rescue
			if need in ["rescue", "small"]:
				return rescue
			return need in ["cat", "saw", "evac", "shut"] and (rescue or who.switches)
		"ladder":
			# Away from buildings it only fights a fire once the player sets it up by hand (Normal and harder).
			if need in ["fire", "fire_dry"]:
				return not rescue and (who.manual or not site.open_air)
			# People inside a building come to a window for it (ladder_job.gd _window_here).
			return need in ["cat", "lift"] or (rescue and (need == "high" or (need == "rescue" and not site.open_air)))
	return false


## The vehicle to send for one need (see HELPERS), as its picture {type, badge}.
static func helper_for(game: Node, need: String) -> Dictionary:
	return _helpers(game, {"needs": [need], "agent": -1})[0]


## Up to MAX_HELPERS vehicles for the most urgent needs: those in the station if there are any.
static func _helpers(game: Node, site: Dictionary) -> Array:
	var owned: Array = []
	var others: Array = []
	for need in HELPERS:
		if not site.needs.has(need):
			continue
		for h in HELPERS[need]:
			var who := {"kind": h[0], "type": h[0], "role": h[1], "water_only": false}
			var here := false
			for t: String in game.station_mgr.fleet():
				if D.vehicle_kind(t) == h[0] and not "attack_water" in D.vehicle_jobs(t):
					who.type = t
					here = true
					break
			var card := _card(who, site)
			var list := owned if here else others
			if not (owned + others).any(func(c): return c.type == card.type):
				list.append(card)
	return (owned if not owned.is_empty() else others).slice(0, MAX_HELPERS)


## Picture of vehicle `who`: its type, with its role or (an engine at a fire where it matters) the agent.
static func _card(who: Dictionary, site: Dictionary) -> Dictionary:
	var badge := ""
	match who.kind:
		"carrier":
			badge = who.role
		"ladder":
			badge = "mode_" + who.role
		"engine":
			if site.agent >= 0 and not who.water_only:
				badge = Icons.agent(site.agent)
	return {"type": who.type, "badge": badge}


## The site under screen point `screen`, looked up in the order the send_to_* functions of camera_input.gd
## (`view`) take their taps. `sel`: the unit being sent; the site is on the tile its order goes to.
static func site_at(game: Node, view: RefCounted, screen: Vector2, sel: Node3D = null) -> Dictionary:
	var grid = game.grid
	var w: Node3D = view.wreck_under(screen, false)
	if w != null:
		var crash := _site(w.centre())
		_add_people(crash, w.victims)
		for c in w.tiles + w.spills:
			_add_fire(crash, grid, c)
			if grid.spill_set.has(c) and not crash.needs.has("fuel"):
				crash.needs.append("fuel")
				crash.agent = D.Agent.FOAM
		if not crash.needs.is_empty():  # (else it only waits for the tow truck)
			return crash
	var k: Node3D = view.cat_under(screen)
	if k != null:
		return _site(k.centre(), ["cat"])
	var f: Node3D = view.bin_under(screen)
	if f != null:
		var bin := _site(f.centre(), ["small"])
		_add_fire(bin, grid, f.tile)
		return bin
	f = view.fallen_under(screen)
	if f != null:
		return _site(f.centre(), ["saw", "lift"])
	f = view.grass_under(screen)
	if f != null:
		return _site(f.centre(), ["small", "fire"])
	var c: Vector2i = view.order_cell(sel, screen)
	if not grid.in_bounds(c) or grid.station_set.has(c) or grid.hospital_set.has(c):
		return {}
	f = view.gas_under(screen)
	if f != null and f.st == f.St.LEAKING:
		var gas := _site(f.centre())
		_add_tasks(gas, f.tasks)
		return gas
	var flood: Node3D = view.flood_under(screen)
	if flood != null:
		var wet := _site(game.cell_to_world(c))
		_add_tasks(wet, flood.tasks)
		return wet
	var b: int = grid.bld[grid.idx(c)]
	var site := _site(game.cell_to_world(c) + Vector3(0.0, game._tile_top(grid.idx(c)), 0.0))
	site.open_air = b < 0
	if f != null:
		_add_tasks(site, f.tasks)  # after the bang: the valve, and the fire below
	for t in (grid.building_tiles[b] if b >= 0 else [c]):
		_add_fire(site, grid, t)
	_add_people(site, game.victims.filter(func(v): return is_instance_valid(v) \
		and (v.cell == c or (b >= 0 and grid.bld[grid.idx(v.cell)] == b))))
	return site


static func _site(at: Vector3, needs: Array = []) -> Dictionary:
	return {"at": at, "needs": needs, "walkers": false, "agent": -1, "open_air": true}


static func _add_people(site: Dictionary, people: Array) -> void:
	for v in people:
		if not is_instance_valid(v) or not v.is_active():
			continue
		if v.needs_ladder():
			site.needs.append("high")
		elif v.needs_rescue():
			site.needs.append("rescue")
		else:
			site.walkers = true


static func _add_fire(site: Dictionary, grid: RefCounted, c: Vector2i) -> void:
	if not grid.is_burning(c):
		return
	if grid.agent_helps(c, D.Agent.WATER):
		site.needs.append("fire")
	else:
		site.needs.append("fire_dry")
		site.agent = D.Agent.CO2 if grid.ftype[grid.idx(c)] == D.Fire.ELECTRIC else D.Agent.FOAM


## The open tasks of a gas leak or a flood (site_tasks.gd).
static func _add_tasks(site: Dictionary, tasks: RefCounted) -> void:
	for tk in tasks.tasks:
		if tk.open():
			site.needs.append("pump" if tk.engine_only else ("shut" if tk.any_crew else "evac"))
