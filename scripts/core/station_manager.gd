extends RefCounted
## The fire station between and during shifts: the bank and bays (build, buy, sell, save),
## the fleet rolled into the bays, bay status for the HUD, and the selected vehicle's
## agent and carrier crew role (rescue or attack). The station building itself is
## fire_station.gd; bank and station_vehicles stay on main (saved, read everywhere).

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const FireGrid = preload("res://scripts/core/fire_grid.gd")
const HoseCrewScript = preload("res://scripts/units/hose_crew.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const FireEngineScript = preload("res://scripts/units/fire_engine.gd")
const HorseCarriageScript = preload("res://scripts/units/horse_carriage.gd")
const RescueCrewScript = preload("res://scripts/units/rescue_crew.gd")
const AttackCrewScript = preload("res://scripts/units/attack_crew.gd")

var game: Node
var _last_bay_tap := -1      # bay card last pressed (select_bay: a double tap moves the camera there)
var _last_bay_tap_ms := 0


func _init(g: Node) -> void:
	game = g


## Number of bays standing (built), from the saved station.
func bays_built() -> int:
	return game.station_vehicles.size()


## Vehicle kinds the station needs to handle every incident and has none of: "engine", "carrier" (who does
## what: unit_help.gd HELPERS; people only a ladder truck reaches need one in the station to turn up).
## Nothing is missing in practice, the tutorial or on the test map, which bring their own vehicles.
func missing_kinds() -> Array[String]:
	var out: Array[String] = []
	if game.practice:
		return out
	for kind: String in ["engine", "carrier"]:
		if not game.station_vehicles.any(func(t: String): return D.vehicle_kind(t) == kind):
			out.append(kind)
	return out


## Bay k is under construction (mid-mission).
func bay_building(k: int) -> bool:
	return game.station != null and game.station.is_building(k)


func bay_build_left(k: int) -> float:
	return float(game.station.bays[k].build_left) if game.station != null and k < game.station.bays.size() else 0.0


## Cost of the next bay, or -1 when the station is complete (or a bay is already going up).
func next_bay_cost() -> int:
	var k := bays_built()
	if k >= mini(D.MAX_BAYS, _bay_slots()) or (game.in_mission() and bay_building(k)) or bay_lock(k) > 0:
		return -1
	return int(D.BAY_COSTS[k])


## Stars the big bar needs before bay k (0-based) can be built; 0 = open.
func bay_lock(k: int) -> int:
	if not D.BAY_MARKS.has(k) or game.career.has_mark(D.BAY_MARKS[k]):
		return 0
	return int(D.bar_mark(D.BAY_MARKS[k]).stars)


## Stars the big bar needs before district id can be played; 0 = open. A town is picked
## on New game (a new career), so it opens for every slot once any slot's bar passed its
## mark (or a slot from before stars already played it).
func district_lock(id: String) -> int:
	if not D.DISTRICT_MARKS.has(id) or game.career.has_mark(D.DISTRICT_MARKS[id]):
		return 0
	var mid: String = D.DISTRICT_MARKS[id]
	var need := int(D.bar_mark(mid).stars)
	for k in range(1, game.saves.SLOTS + 1):
		if k == game.saves.active or not game.saves.slot_used(k):
			continue
		var shifts := int(game.saves.get_slot_value(k, "meta", "shifts", 0))
		var lt := int(game.saves.get_slot_value(k, "career", "lifetime", -1))
		if lt < 0:  # from before stars: it keeps the town it plays
			if str(game.saves.get_slot_value(k, "settings", "district", "elm")) == id or shifts >= need:
				return 0
		elif lt >= need or mid in Array(game.saves.get_slot_value(k, "career", "kept", [])):
			return 0
	return need


func _bay_slots() -> int:
	var grid: FireGrid = game.grid
	return grid.station_bays.size() if grid else D.MAX_BAYS


## Build the next bay. Between missions it stands at once; during a mission it goes
## up over D.BAY_BUILD_TIME (empty until a vehicle is bought for it).
func build_bay() -> bool:
	var cost := next_bay_cost()
	if cost < 0:
		return false
	if _cash() < cost:
		game.callout(tr("radio.station.no_money_bay") % D.num(cost), "coin")
		return false
	_spend(cost)
	var k := bays_built()
	if game.in_mission() and game.station:
		game.station.start_construction(k)
		game.callout(tr("radio.station.bay_construction") % [k + 1, int(D.BAY_BUILD_TIME)], "bay")
	else:
		game.station_vehicles.append("")
		save_station()
	return true


## A bay finished building during the mission.
func _on_bay_built(k: int) -> void:
	while game.station_vehicles.size() <= k:
		game.station_vehicles.append("")
	game.incident_dir.refresh_fire_cap()
	game.callout(tr("radio.station.bay_ready") % (k + 1), "bay")


## Stars still needed before vehicle type t is in the shop (0: it is).
func vehicle_lock(t: String) -> int:
	var lock := str(D.VEHICLE_INFO.get(t, {}).get("lock", ""))
	if lock == "" or game.career.has_mark(lock):
		return 0
	return maxi(1, int(D.bar_mark(lock).get("stars", 0)) - game.career.lifetime)


## Buy vehicle type `kind` (D.VEHICLE_INFO id) for empty bay k. During a mission it is
## delivered straight into the bay.
func buy_vehicle(k: int, kind: String) -> bool:
	if k < 0 or k >= bays_built() or game.station_vehicles[k] != "" or not D.VEHICLE_INFO.has(kind):
		return false
	if vehicle_lock(kind) > 0:
		return false
	var cost := int(D.VEHICLE_INFO[kind].cost)
	if _cash() < cost:
		game.callout(tr("radio.station.no_money_vehicle") % [tr(D.VEHICLE_INFO[kind].name), D.num(cost)], "coin")
		return false
	_spend(cost)
	game.station_vehicles[k] = kind
	if game.in_mission():
		spawn_vehicle(kind, k)
		game.callout(tr("radio.station.vehicle_delivered") % [tr(D.VEHICLE_INFO[kind].name), k + 1], "bay", bay_vehicle(k))
	else:
		save_station()
	return true


## Sell the vehicle in bay k (between missions only) for part of its price.
func sell_vehicle(k: int) -> bool:
	if game.in_mission() or k < 0 or k >= bays_built() or game.station_vehicles[k] == "":
		return false
	game.bank += int(int(D.VEHICLE_INFO[game.station_vehicles[k]].cost) * D.VEHICLE_RESALE)
	game.station_vehicles[k] = ""
	save_station()
	return true


## What swapping the vehicle in bay k for type t costs (negative: it pays you): t's
## price less what the old one sells for.
func swap_cost(k: int, t: String) -> int:
	var old: String = game.station_vehicles[k]
	var back := int(int(D.VEHICLE_INFO[old].cost) * D.VEHICLE_RESALE) if D.VEHICLE_INFO.has(old) else 0
	return int(D.VEHICLE_INFO[t].cost) - back


## Swap the vehicle in bay k for type t (between missions only, like selling).
func swap_vehicle(k: int, t: String) -> bool:
	if game.in_mission() or k < 0 or k >= bays_built() or not D.VEHICLE_INFO.has(t):
		return false
	var old: String = game.station_vehicles[k]
	if old == "" or old == t or vehicle_lock(t) > 0:
		return false
	var cost := swap_cost(k, t)
	if cost > game.bank:
		return false
	game.bank -= cost
	game.station_vehicles[k] = t
	save_station()
	return true


## Money to spend: the mission's purse while playing, else the bank.
func _cash() -> int:
	return int(game.money) if game.in_mission() else game.bank


func _spend(cost: int) -> void:
	if game.in_mission():
		game.money -= cost
	else:
		game.bank -= cost


## Debug: n more money to spend: into the shift's purse during one, else into the bank (saved).
func debug_add_money(n: int) -> void:
	_spend(-n)
	if not game.in_mission():
		save_station()


func load_station() -> void:
	game.bank = int(game.saves.get_value("station", "bank", D.START_BANK))
	var v: Array = game.saves.get_value("station", "bays", D.START_VEHICLES)
	game.station_vehicles.clear()
	for x in v:
		var t := str(x)
		# A type this build doesn't know comes back as today's vehicle of that kind.
		game.station_vehicles.append(t if t == "" or D.VEHICLE_INFO.has(t) else _fallback_vehicle(t))
	while game.station_vehicles.size() < D.STATION_START_BAYS:
		game.station_vehicles.append("")


## Today's vehicle of the kind a saved type id belongs to (by its prefix), for a type this build doesn't know.
func _fallback_vehicle(t: String) -> String:
	for kind in ["carrier", "ladder"]:
		if t.begins_with(kind):
			return kind
	return "engine"


func save_station() -> void:
	if game.practice:
		return
	game.saves.set_values({"station/bank": game.bank, "station/bays": game.station_vehicles})  # never from a test run


## A brand-new station: two bays (an engine and a troop carrier) and the starting bank.
func reset_station() -> void:
	game.bank = D.START_BANK
	game.station_vehicles.assign(D.START_VEHICLES)
	save_station()


## What stands in each bay this run: the player's station; the menu city shows at
## least two engines and a carrier (extra bays only on the map, never saved).
func fleet() -> Array[String]:
	var f: Array[String] = game.station_vehicles.duplicate()
	if not game.demo:
		return f
	for want in ["engine", "engine", "carrier"]:
		var have := 0
		for t in f:
			if D.vehicle_kind(t) == want:
				have += 1
		var need := (2 if want == "engine" else 1) - have
		if need <= 0:
			continue
		var k := f.find("")
		if k >= 0:
			f[k] = want
		elif f.size() < D.MAX_BAYS:
			f.append(want)
	return f


## Mission start: every vehicle stands in its bay.
func roll_in_vehicles() -> void:
	var f := fleet()
	for k in f.size():
		if f[k] != "":
			spawn_vehicle(f[k], k)


## A vehicle of `kind` parked in bay k (-1: no bay of its own; it stands in the first
## bay and leaves the map when it gets back). Carriers come with their crew aboard.
func spawn_vehicle(kind: String, k := -1) -> Node3D:
	var grid: FireGrid = game.grid
	var tile: Vector2i = grid.station_bays[maxi(k, 0)]
	if D.vehicle_kind(kind) == "engine":
		var e: Node3D = HorseCarriageScript.new() if kind == "engine_horse" else FireEngineScript.new()
		e.bay = k
		e.vtype = kind
		game.world.add_child(e)
		e.setup(game, tile)
		_settle_in_bay(e, k)
		if kind == "engine_horse" and k >= 0 and game.station:
			game.station.add_stable(k)
		e.at_home = true
		e.light_bar.active = false
		e._update_label()
		game.units.append(e)
		var a: Node3D = AttackCrewScript.new()
		a.bay = k
		game.world.add_child(a)
		a.ride_with(game, e)
		e.attack = a
		game.units.append(a)
		if int(D.vstat(kind, "crews")) >= 2:  # a second hand line
			var a2: Node3D = AttackCrewScript.new()
			a2.bay = k
			game.world.add_child(a2)
			a2.ride_with(game, e)
			e.attack2 = a2
			game.units.append(a2)
		return e
	var crew: Node3D = RescueCrewScript.new()
	crew.bay = k
	game.world.add_child(crew)
	var van: Node3D = game.make_transport(kind)
	crew.riding = van
	crew.visible = false
	crew.setup(game, tile)
	game.units.append(crew)
	van.park_home(game, k, crew)
	if k < 0:
		van.bay = -1  # leaves the map when it gets back, like a van without a bay
	_settle_in_bay(van, k)
	return van


## A vehicle placed in its own bay stands with its body pulled forward to the door at
## once (mobile_unit._bay_pull keeps it there) instead of creeping there as the shift starts.
func _settle_in_bay(v: Node3D, k: int) -> void:
	if k >= 0 and v.model != null:
		v.model.position.z = -D.BAY_PULL_FORWARD


## The vehicle standing in (or belonging to) bay k, or null.
func bay_vehicle(k: int) -> Node3D:
	for n in game.units + game.transports:
		if is_instance_valid(n) and n.bay == k and n.drives():
			return n
	return null


## What bay k's vehicle is set to: the engine's agent, the carrier crew's job.
func bay_setting(k: int) -> String:
	var v := bay_vehicle(k)
	if v == null:
		return ""
	if v.kind == MobileUnitScript.Kind.ENGINE:
		return tr(D.AGENT_NAMES[v.agent])
	if carrier_role(v) == "attack":
		return "Attack, " + tr(D.AGENT_NAMES[v.dropped.agent])
	return "Rescue"


## Short status of bay k for the HUD.
func bay_status(k: int) -> String:
	if bay_building(k):
		return tr("bay.status.building") % ceili(bay_build_left(k))
	if k >= bays_built():
		return tr("bay.status.not_built")
	var v := bay_vehicle(k)
	if v == null:
		return tr("station.bay_empty") if game.station_vehicles[k] == "" else tr("bay.status.lost")
	if v.at_home:
		if v.kind == MobileUnitScript.Kind.TRANSPORT and not v.loaded:
			return tr("bay.status.in_bay_no_crew")
		return tr("bay.status.in_bay")
	if v.returning or v.backing > 0:
		return tr("bay.status.returning")
	return tr("bay.status.out")


## Keys 1-5 / bay cards: select the vehicle of bay k (and look at it).
## Bottom-bar card (or number key) for bay k: select its vehicle; a second press
## within D.DOUBLE_TAP_TIME moves the camera to it.
func select_bay(k: int) -> void:
	var v := bay_vehicle(k)
	if v == null:
		return
	var now := Time.get_ticks_msec()
	if k == _last_bay_tap and v == game.selected and now - _last_bay_tap_ms <= int(D.DOUBLE_TAP_TIME * 1000.0):
		game.focus_camera(v.position)
		_last_bay_tap = -1
		return
	_last_bay_tap = k
	_last_bay_tap_ms = now
	game._set_selected(v)


## Tab / Shift+Tab: select the next (dir 1) or previous (-1) vehicle, in bay order. A crew on
## foot counts as its vehicle; with nothing selected it starts at the first (last) bay.
func select_next(dir := 1) -> void:
	var n := bays_built()
	if n == 0:
		return
	var s = game.selected
	var k: int = s.bay if s != null and is_instance_valid(s) and s.bay >= 0 else (-1 if dir > 0 else n)
	for i in n:
		k = posmod(k + dir, n)
		var v := bay_vehicle(k)
		if v != null:
			game._set_selected(v)
			return


## C: next agent for the selected engine (or its attack crew), or the selected carrier's
## crew when it is on attack.
func cycle_agent() -> void:
	var s: Node3D = game.selected
	if s == null or not is_instance_valid(s):
		return
	if s.kind == MobileUnitScript.Kind.ATTACK and s._engine_ok():
		s = s.engine
	if s.kind == MobileUnitScript.Kind.ENGINE:
		s.cycle_agent()
		return
	if s.get("ladder") != null:
		s.job.set_agent(game.next_agent(s.job.agent))
		return
	var crew := _carrier_crew(s)
	if crew is HoseCrewScript:
		crew.set_agent(game.next_agent(crew.agent))
		game.callout(tr("radio.carrier.switched_agent") % tr(D.AGENT_NAMES[crew.agent]), Icons.agent(crew.agent), crew)


## What the action bar offers for the selection: {kind: "engine" | "carrier" | "crew" | "",
## agent: current agent (-1 none), role: "rescue" / "attack" (carriers)}.
func selection_actions() -> Dictionary:
	var out := {"kind": "", "agent": -1, "role": ""}
	var s: Node3D = game.selected
	if s == null or not is_instance_valid(s):
		return out
	if s.kind == MobileUnitScript.Kind.ATTACK and s._engine_ok():
		s = s.engine
	if s.kind == MobileUnitScript.Kind.ENGINE:
		out.kind = "engine" if s.carries(D.Agent.FOAM) else "water_only"  # nothing to pick
		out.agent = s.agent
		return out
	if s.get("ladder") != null:  # rescue or attack mode, and whether water reaches the gun
		out.kind = "ladder"
		out.role = "attack" if s.ladder.mode == s.ladder.Mode.ATTACK else "rescue"
		out.agent = s.job.agent
		out["gun"] = s.ladder.gun_out()  # also in rescue mode, while it fights a fire
		out["water"] = s.job.water_state()
		# Normal and harder: the Legs and Board buttons (lit once done; Board waits for the legs).
		out["manual"] = s.job.manual()
		out["legs"] = s.job.legs_down()
		out["crew"] = s.job.crew_aboard()
		out["can_board"] = s.ladder.is_deployed() and not s.ladder.busy()
		return out
	var crew := _carrier_crew(s)
	if crew != null:
		out.kind = "carrier"
		out.role = wanted_role(crew.van)
		if out.role == "attack":
			out.agent = crew.agent if crew is HoseCrewScript else crew.van.wanted_agent
		return out
	out.kind = "crew"
	return out


## Action bar: pick agent a for the selected engine (or the carrier crew's hand line;
## a carrier on rescue switches to attack with that agent).
func set_selected_agent(a: int) -> void:
	if a == D.Agent.CO2 and not game.incident_on("electric"):
		return
	var s: Node3D = game.selected
	if s == null or not is_instance_valid(s):
		return
	if s.kind == MobileUnitScript.Kind.ATTACK and s._engine_ok():
		s = s.engine
	if s.kind == MobileUnitScript.Kind.ENGINE:
		if s.agent != a and s.carries(a):
			s.set_agent(a)
			game.callout(tr("radio.engine.switched_agent") % tr(D.AGENT_NAMES[a]), Icons.agent(a), s)
		return
	if s.get("ladder") != null:
		s.job.set_agent(a)
		return
	var crew := _carrier_crew(s)
	if crew == null:
		return
	if crew is HoseCrewScript and wanted_role(crew.van) == "attack":
		if crew.agent != a:
			crew.set_agent(a)
			game.callout(tr("radio.carrier.switched_agent") % tr(D.AGENT_NAMES[a]), Icons.agent(a), crew)
	else:
		request_role(crew.van, "attack", a)


## Action bar: "rescue" or "attack" for the selected carrier's crew.
func set_selected_role(role: String) -> void:
	if game.selected == null or not is_instance_valid(game.selected):
		return
	if game.selected.get("ladder") != null:
		_set_ladder_mode(game.selected, role)
		return
	var crew := _carrier_crew(game.selected)
	if crew != null:
		request_role(crew.van, role)


## The crew of a troop carrier, from the carrier or the crew itself (null otherwise).
func _carrier_crew(s: Node3D) -> Node3D:
	if s.kind == MobileUnitScript.Kind.TRANSPORT:
		var c = s.dropped
		return c if c != null and is_instance_valid(c) and c.alive else null
	if (s.kind == MobileUnitScript.Kind.CREW or s is HoseCrewScript) and s.van != null and is_instance_valid(s.van):
		return s
	return null


## T: the selected carrier's crew switches between rescue and attack (hand line).
func toggle_role() -> void:
	if game.selected == null or not is_instance_valid(game.selected):
		return
	var lt = game.selected.get("ladder")
	if lt != null:
		_set_ladder_mode(game.selected, "rescue" if lt.mode == lt.Mode.ATTACK else "attack")
		return
	var crew := _carrier_crew(game.selected)
	if crew == null:
		return
	request_role(crew.van, "rescue" if wanted_role(crew.van) == "attack" else "attack")


## "rescue" or "attack" for a carrier's crew.
func carrier_role(van: Node3D) -> String:
	var c = van.dropped
	if c != null and is_instance_valid(c) and c is HoseCrewScript:
		return "attack"
	return "rescue"


## The role the player picked for a carrier's crew: the one they have, or the one they
## switch to as soon as they are free.
func wanted_role(van: Node3D) -> String:
	return van.wanted_role if van.wanted_role != "" else carrier_role(van)


## The player picks `role` for carrier `van`'s crew. A crew that can't change now (carrying a
## victim, inside a building, getting in) keeps the order and switches once it can.
func request_role(van: Node3D, role: String, a := D.Agent.WATER) -> void:
	van.wanted_role = ""
	if carrier_role(van) == role:
		return
	if _role_wait(van.dropped) != "":
		van.wanted_role = role
		van.wanted_agent = a
		game.callout(tr("radio.carrier.role_soon"), "hourglass", van)
		return
	set_carrier_role(van, role, a)


## Why crew c can't change its kit right now (a callout key), "" if it can.
func _role_wait(c: Node3D) -> String:
	if c == null or not is_instance_valid(c):
		return ""
	if c.get("carrying") != null:
		return "radio.carrier.victim_first"
	if c.boarding != null or (c.riding == null and not c.at_home and game.grid.bld[game.grid.idx(c.cell)] >= 0):
		return "radio.carrier.wait_still"
	return ""


## Carrier crews that were busy when the player picked another role switch once they are free.
func _switch_waiting_roles() -> void:
	for van in game.transports.duplicate():
		if not is_instance_valid(van) or van.wanted_role == "":
			continue
		var c = van.dropped
		if c == null or not is_instance_valid(c) or not c.alive:
			van.wanted_role = ""
		elif _role_wait(c) == "":
			request_role(van, van.wanted_role, van.wanted_agent)


## Switch carrier `van`'s crew to `role` ("rescue" or "attack" with agent a). They change
## kit on board, in the bay, or where they are on foot (not while _role_wait says so).
func set_carrier_role(van: Node3D, role: String, a := D.Agent.WATER) -> bool:
	var old: Node3D = van.dropped
	if old == null or not is_instance_valid(old) or not old.alive or carrier_role(van) == role:
		return false
	var wait := _role_wait(old)
	if wait != "":
		game.callout(tr(wait), "hourglass", van)
		return false
	van.wanted_role = ""
	var aboard: bool = old.riding == van
	var home_wait: bool = old.at_home
	var going_home: bool = old.returning
	var c: Vector2i = old.cell
	var n: Node3D
	if role == "attack":
		n = HoseCrewScript.new()
		n.bay = old.bay
		n.van = van
		if aboard or home_wait:
			n.riding = van
			n.visible = false
		game.world.add_child(n)
		n.dispatch(game, c, Vector2i(-1, -1) if (aboard or home_wait) else c, a)
		game.crews.append(n)
	else:
		n = RescueCrewScript.new()
		n.bay = old.bay
		n.van = van
		if aboard or home_wait:
			n.riding = van
			n.visible = false
		game.world.add_child(n)
		n.setup(game, c)
		game.units.append(n)
	n.position = old.position
	if van.crew == old:
		van.crew = n
	van.dropped = n
	if home_wait and not van.at_home:
		n.riding = null
		n.at_home = true
	game.units.erase(old)
	game.crews.erase(old)
	if game.selected == old:
		game._set_selected(n)
	old.alive = false
	old.queue_free()
	# Straight to work: from a parked carrier they get out for it; on the way home they walk on.
	if role == "rescue":
		n.eager = true
	if aboard:
		if van.st == van.St.PARKED and van.ladder == null and n.find_job():
			van._unload()
	elif going_home:
		n.order_return()
	elif not home_wait:
		n.start_job()
	game.callout(tr("radio.carrier.role") % (tr("radio.carrier.role_attack") % tr(D.AGENT_NAMES[a]) if role == "attack" else tr("radio.carrier.role_rescue")), role, van)
	return true


## Tick construction and doors.
func tick(dt: float) -> void:
	if game.station == null:
		return
	for k in game.station.advance(dt):
		_on_bay_built(k)
	if game.practice_yard:
		game.practice_yard.advance(dt)
	_switch_waiting_roles()


## Legs button / key G: the selected ladder truck puts its legs down (Normal and harder), or packs up.
func ladder_legs() -> void:
	var s: Node3D = game.selected
	if s != null and is_instance_valid(s) and s.get("ladder") != null and (s.job.manual() or s.job.legs_down()):
		s.job.toggle_legs()  # Easy sets up by itself: there the button only packs up


## Board button / key B: the selected ladder truck's crew steps into the basket (Normal and harder), or
## comes off it, and the truck packs up.
func ladder_board() -> void:
	var s: Node3D = game.selected
	if s != null and is_instance_valid(s) and s.get("ladder") != null and (s.job.manual() or s.job.crew_aboard()):
		s.job.board_crew()  # Easy boards by itself: there the button only takes the crew off (and packs up)


## The ladder truck's mode (board Ladder 4): "rescue" folds the deck gun, "attack" raises it once
## the legs are down. Locked while someone rides in the basket.
func _set_ladder_mode(van: Node3D, role: String) -> void:
	var rig = van.ladder
	if not rig.set_mode(rig.Mode.ATTACK if role == "attack" else rig.Mode.RESCUE):
		game.callout(tr("radio.ladder.basket_busy_mode"), "hourglass", van)
		return
	game.callout(tr("radio.ladder.mode") % (tr("radio.ladder.mode_attack") if role == "attack" else tr("radio.ladder.mode_rescue")), "mode_" + role, van)
