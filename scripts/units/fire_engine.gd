extends "res://scripts/units/mobile_unit.gd"
## Fire engine. Drives on roads (and yards when the detour is long). It carries a
## tank (D.ENGINE_TANK seconds of spray) and starts spraying from it as soon as it
## parks. For a lasting supply it drives to a hydrant, pond or hooked-up engine
## (relay) in hose reach of its parking spot, couples up, and drives back laying the supply line behind it; hooked
## up it sprays without limit and tops the tank back up. Unhooked with an empty tank
## it drives to the nearest source to refill, then comes back. Parked with water in
## the tank, it keeps spraying and sends a crew member on foot to lay the line from
## the engine to the source instead; they couple it there, walk back and climb aboard. The water
## flows from the coupling on, while they are still walking back. It carries Water, Foam and CO2;
## the player picks which (cycle_agent). The deck gun holds fire on fire types the agent would make worse. A hooked-up engine also feeds nearby hose crews.
## Crews: the hose crew (`layer`) lays the supply line and rolls it up again; the attack
## crew (attack_crew.gd) works a hand line off the engine (the Oldtimer carries two).
## Its type (vtype, D.VEHICLE_INFO) sets the tank, deck gun, speed and extra hose: an
## engine without a tank sprays only once hooked up, one without a deck gun only through
## its hand lines. The engine never drives off
## without them: any move first packs up (Run.PACKING), then carries on (`pending`).
## A flood takes no water: there it lays no supply line and does not leave to refill (flood_only).

const HoseLineScript = preload("res://scripts/fx/hose_line.gd")
const BeaconsScript = preload("res://scripts/fx/beacons.gd")
const HeadlightsScript = preload("res://scripts/fx/headlights.gd")
## Where the deck gun's stream leaves its nozzle, in the kit's base drawing of the engine
## (placed on each engine's real-scale model by D.vehicle_point).
const DECK_GUN_TIP := Vector3(0, 1.2, -0.56)

const FIRE_PARK_TRIES := 6  # parking spots tried for a fire the player picked

enum Run { NONE, TO_SOURCE, LAYING, TO_REFILL, FILLING, CREW_LAYING, PACKING }
enum Lay { OUT, BACK, ROLL_OUT, ROLL_BACK }

var agent: int = D.Agent.WATER
var retarget := 0.0
var target := Vector2i(-1, -1)
var fire_first := Vector2i(-1, -1)  # the burning tile the player sent it to: sprayed before any other
var flood_job = null  # the flood the player sent it to (untyped: may be a freed node), until its next order
## Water supply.
var supply: Node = null
var hose_path: Array[Vector2i] = []
var line_done := false
var wet := false               # hooked up to a charged supply line
var tank: float = D.ENGINE_TANK  # seconds of spray left onboard
var hook_timer := 0.0
var run: int = Run.NONE
var park := Vector2i(-1, -1)          # where the engine sets up after fetching water
var laid: Array[Vector2i] = []
var supply_line: MeshInstance3D
## Emergency lights: red/blue beacons on the roof, flashing in turn.
var light_bar: Node3D
var headlights: Node3D       # headlights, and the work lamps of the vehicles that have them
var beacons: Array = []        # [MeshInstance3D red, MeshInstance3D blue]
var beacon_lights: Array = []  # [OmniLight3D red, OmniLight3D blue]
var spray_fx: Node3D
## Deck gun turret (kit model "<model>_gun", on the body at its swivel pivot): it swivels and
## tilts toward the target while the engine stays put. null on engines without a deck gun.
var gun: Node3D = null
var gun_yaw := 0.0    # radians, left of straight ahead (the body's -Z)
var gun_pitch := 0.0  # radians, up from the drawn barrel
var _gun_tip := Vector3.ZERO  # nozzle in the turret's own space
var feeding: Node3D = null  # a ladder truck drawing on this engine's tank (ladder_job.gd): no own spraying while its gun has a fire
## Small name tag over the icon of a vehicle that has a nickname (D.VEHICLE_NICKNAME); null for the others.
var nickname_tag: Label3D = null
## Hose reel on the back: shown while the hose crews are aboard, gone while they are out with it.
var reel: MeshInstance3D
## Crew member on foot laying the supply line while the engine sprays from its tank.
var layer: Node3D = null
var layer_icon: Sprite3D = null  # the supply-line crew's status picture and text (see _layer_status)
var layer_label: Label3D = null
var lay_phase: int = Lay.OUT
var lay_pos := 0.0                # position along hose_path in tiles (0 = engine)
var lay_end := 0                  # hose_path index where they couple up
var rolling := false              # hose crew out rolling up the line (packing)
## Attack crew on the hand line (rides on the engine), and whether the player sent them
## back aboard here (then they stay aboard until the engine moves on).
var attack: Node3D = null
var attack2: Node3D = null  # second hand line (types with crews = 2)
var attack_held := false
## What to do once both crews are back aboard (set while packing up).
var pending: Callable = Callable()
var _clear_for := 0.0  # seconds parked on scene with no incident left nearby
var _hold_said := -100.0
var _hold_agent := -1  # the agent its wrong-agent message stands for, -1 while there is none
var _held_for := 0.0   # seconds its hand lines have held back for the agent, with nothing else to spray at

const HOLD_AGAIN := 15.0  # seconds at least between two wrong-agent messages
const CREW_HOLD_TIME := 1.0  # a hand line changing from one fire to the next is no problem yet


func _init() -> void:
	kind = Kind.ENGINE
	vtype = "engine"
	speed = D.ENGINE_SPEED


## Stat `key` of this engine's type (D.VEHICLE_INFO).
func stat(key: String) -> Variant:
	return D.vstat(vtype, key)


func has_deck_gun() -> bool:
	return bool(stat("deck_gun"))


## Supply-line tiles this engine's crew can lay beyond the usual reach.
func hose_extra() -> int:
	return int(stat("hose"))


## The accent part (stripe, centre lamp) keeps one fixed colour; the agent
## in use shows in the icon over the engine.
func _make_model() -> Node3D:
	return UnitKit.make(str(stat("model")), game.make_mat(D.GEAR_COLOR))


func size_id() -> String:
	return vtype if D.VEHICLE_SIZE.has(vtype) else "engine"


func _setup_extra() -> void:
	tank = tank_max()
	supply_line = HoseLineScript.new()
	add_child(supply_line)
	# Red and blue light bar on the cab roof (front = -Z), plus coloured glow.
	light_bar = BeaconsScript.new()
	light_bar.setup(model, "engine", size_id())  # on the model: turns with it
	beacons = light_bar.beacons
	beacon_lights = light_bar.lights
	# Headlights, on as it gets dark.
	headlights = HeadlightsScript.new()
	model.add_child(headlights)  # turns with the body
	headlights.setup(model as MeshInstance3D, game.daylight, size_id())
	if D.VEHICLE_NICKNAME.has(vtype):
		nickname_tag = Label3D.new()
		nickname_tag.text = D.VEHICLE_NICKNAME[vtype]
		nickname_tag.layers = D.LABEL_LAYER  # hidden in the menu city
		nickname_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		nickname_tag.no_depth_test = true
		nickname_tag.pixel_size = 0.008
		nickname_tag.font_size = 30
		nickname_tag.outline_size = 8
		nickname_tag.modulate = Color(1, 1, 1, 0.85)
		nickname_tag.position.y = label.position.y + 1.45  # above the agent icon
		add_child(nickname_tag)
	if has_deck_gun():
		var gun_model := str(stat("model")) + "_gun"
		gun = UnitKit.make(gun_model, game.make_mat(D.GEAR_COLOR))
		gun.name = "DeckGun"
		gun.position = UnitKit.origin(gun_model)
		model.add_child(gun)  # body space: the engine parks, the turret aims
		_gun_tip = D.deck_gun_tip(size_id(), DECK_GUN_TIP) - gun.position
	reel = UnitKit.make(size_id() + "_reel", game.make_mat(D.GEAR_COLOR))  # drawn for this engine's size
	reel.name = "Reel"
	model.add_child(reel)  # engine space, turns with the body
	set_agent(agent)


func _frame() -> void:
	light_bar.flash()
	headlights.set_work(not at_home and path.is_empty())
	headlights.set_door(game.station, bay)
	sync_reel()
	if gun and (target.x < 0 or not path.is_empty()):
		_turn_gun(0.0, 0.0, get_process_delta_time())  # nothing to spray at, or driving: back to straight ahead


func sync_reel() -> void:
	if reel:
		reel.visible = not crews_out()


func drives() -> bool:
	return true


func parks_along_road() -> bool:
	return true


## On the road between jobs (or to a hydrant), not laying, filling or packing up a hose.
func gives_way() -> bool:
	return run == Run.NONE or run == Run.TO_SOURCE or run == Run.TO_REFILL


func display_name() -> String:
	var water := ""
	if run == Run.PACKING:
		water = tr("unit.engine.packing")
	elif run == Run.TO_SOURCE:
		water = tr("unit.engine.to_source") % _supply_name()
	elif run == Run.LAYING:
		water = tr("unit.engine.laying")
	elif run == Run.TO_REFILL:
		water = tr("unit.engine.to_refill")
	elif run == Run.FILLING:
		water = tr("unit.engine.filling")
	elif run == Run.CREW_LAYING:
		water = tr("unit.engine.crew") % (tr("unit.engine.crew_laying") % _supply_name() if lay_phase == Lay.OUT else tr(own_text("unit.engine.crew_walking")))
		if line_coupled():
			water += _line_text()
	elif at_home:
		water = tr("unit.engine.in_bay")
	elif returning or backing > 0:
		water = tr("unit.engine.returning")
	elif not path.is_empty():
		water = tr("unit.engine.driving")
	elif supply == null and flood_only(cell):
		water = tr("unit.engine.at_flood")
	elif supply == null:
		water = (tr("unit.engine.tank_no_supply") if tank_max() > 0.0
			else tr("unit.engine.no_tank_no_supply")) % game.hose_reach(self)
	else:
		water = _line_text()
	var name := tr(str(stat("name")))
	if tank_max() <= 0.0:
		return tr("unit.engine.name") % [name, tr(D.AGENT_NAMES[agent]), water]
	return tr("unit.engine.name_tank") % [name, tr(D.AGENT_NAMES[agent]), water, roundi(tank_frac() * 100.0)]


## What the coupled supply line is doing: being charged, filling the tank, or "" once the tank is full.
func _line_text() -> String:
	if not line_done:
		return tr("unit.engine.charging")
	return tr("unit.engine.hooked_filling") if wet and tank < tank_max() else ""


## "hydrant", "pond", "lake" or "fire engine" (relaying from another engine), translated.
func _supply_name() -> String:
	if supply == null or not is_instance_valid(supply):
		return tr("supply.source")
	if supply.get("kind") == Kind.ENGINE:
		return tr("supply.engine")
	return supply.supply_name()


func tank_frac() -> float:
	return clampf(tank / tank_max(), 0.0, 1.0) if tank_max() > 0.0 else 0.0


func order_hint() -> String:
	return tr("hint.engine") % [roundi(tank_max()), D.OUTLETS_ENGINE]


func set_agent(a: int) -> void:
	var changed := a != agent or spray_fx == null
	agent = a
	if changed:
		_hold_said = -100.0  # wrong again: say so at once
		_hold_agent = -1
		_held_for = 0.0
		if spray_fx:
			spray_fx.queue_free()
		spray_fx = game.make_spray_fx(self, a)
	target = Vector2i(-1, -1)
	for crew in attack_crews():
		crew.agent_changed()
	_update_label()


## The engine and its hand lines no longer stand at a fire with `was`, the agent that does not help there.
func _agent_fits(was: int) -> bool:
	if agent != was or at_home or not path.is_empty() or target.x >= 0:
		return true
	if has_deck_gun() and (game.grid.find_target(cell, gun_range()).x >= 0
			or game.grid.find_target(cell, gun_range(), D.Agent.FOAM).x >= 0):
		return false
	return _crew_held_fire().x < 0


## The fire a hand line holds back from because of the agent while no stream of this engine has anything to
## spray at; (-1, -1) if there is none.
func _crew_held_fire() -> Vector2i:
	var crews := attack_crews()
	if target.x >= 0 or crews.any(func(a): return a.target.x >= 0):
		return Vector2i(-1, -1)
	for a in crews:
		var fire: Vector2i = a.held_fire()
		if fire.x >= 0:
			return fire
	return Vector2i(-1, -1)


## Every sim tick: take the wrong-agent message back once it is over, and give it for the hand lines, which
## reach fires that the deck gun does not (or the engine has none).
func _check_agent() -> void:
	if _hold_agent >= 0 and _agent_fits(_hold_agent):
		_hold_agent = -1
	var fire := _crew_held_fire()
	_held_for = _held_for + game.SIM_TICK if fire.x >= 0 else 0.0
	if _held_for >= CREW_HOLD_TIME:
		_say_holding(fire)


## The agent does not help on tile `fire`: say so once, until that is over (its chip stays as long).
func _say_holding(fire: Vector2i) -> void:
	if _hold_agent == agent or game.mission_time - _hold_said <= HOLD_AGAIN:
		return
	_hold_said = game.mission_time
	_hold_agent = agent
	var was := agent
	var ft: int = game.grid.ftype[game.grid.idx(fire)] if game.grid.is_burning(fire) else D.Fire.OIL  # spilt fuel
	var text := tr("radio.engine.holding") % [tr(D.AGENT_NAMES[agent]), tr(D.FIRE_NAMES[ft]), tr(D.AGENT_NAMES[ft])]
	game.callout(text, Icons.agent(ft), self, null, false, func() -> bool: return _hold_agent != was)


## Player: next agent (Water -> Foam -> CO2).
func cycle_agent() -> void:
	set_agent(game.next_agent(agent))
	game.callout(tr("radio.engine.switched_agent") % tr(D.AGENT_NAMES[agent]), Icons.agent(agent), self)


func is_packing() -> bool:
	return run == Run.PACKING


func _attack_ok() -> bool:
	return _crew_ok(attack)


func _crew_ok(a: Node3D) -> bool:
	return a != null and is_instance_valid(a) and not a.is_queued_for_deletion() and a.alive


## One crew for both lines (the horse carriage): the nozzle is manned only after the supply line is laid,
## and the line is rolled up only once the nozzle crew is back.
func one_team() -> bool:
	return false


## The parked engine's crew lays the supply line on foot (else it drives to the source and lays it back).
func lays_on_foot() -> bool:
	return tank > 0.0


## Kit model of the crew laying the supply line.
func layer_model() -> String:
	return "hose_crew"


## Parked on scene: the attack crews may get out now.
func crews_ready() -> bool:
	return run == Run.NONE or run == Run.CREW_LAYING


## The flood the player sent it to still needs pumps set up: from tile `at` its hand-line crews do that before
## they fight any fire, unless flames have come close to a pump's place.
func pumps_first(at: Vector2i) -> bool:
	if attack_held or not is_instance_valid(flood_job) or not flood_job.open() or not flood_job.near(at):
		return false
	var left: Array = flood_job.tasks.tasks.filter(func(tk): return tk.engine_only and tk.open())
	return not left.is_empty() and not left.any(func(tk): return game.fire_close(tk.cell))


## Parked on tile `at` its only work is a flood, which takes no water: no supply line, no trip to refill.
func flood_only(at: Vector2i) -> bool:
	if game.floods.is_empty() or (feeding != null and is_instance_valid(feeding)):
		return false
	if pumps_first(at):
		return true
	return fire_first.x < 0 and game.floods.any(func(f): return is_instance_valid(f) and f.open() and f.near(at)) \
		and not game.incident_near(at, true)


## The hand line: its length in tiles, its flow as a share of D.HANDLINE_FLOW, extra reach in tiles.
func hand_reach() -> int:
	return D.ATTACK_HOSE_REACH


func hand_flow() -> float:
	return 1.0


func hand_range() -> float:
	return 0.0


## The text id to use for `id` with this vehicle: its own wording where it is not called an engine.
func own_text(id: String) -> String:
	return id


## Where its crews get off and on (world): beside the cab, on the kerb side; off the road, on the
## side without a building.
func crew_door() -> Vector3:
	var side := _kerb_sign(true)
	if side == 0.0:
		var c: Vector2i = game.world_to_cell(global_position + global_transform.basis.x * game.tile_size)
		side = -1.0 if game.grid.in_bounds(c) and game.grid.mat[game.grid.idx(c)] == D.Mat.BUILDING else 1.0
	return _on_ground(Vector3(walk_box().end.x * side, 0.0, 0.0))


func say_laying(tiles: int) -> void:
	game.callout(tr("radio.engine.spraying_from_tank") % [tiles, _supply_name()], "t_hose", self)


## The attack crews still with this engine (one, or two on the Oldtimer).
func attack_crews() -> Array:
	return [attack, attack2].filter(_crew_ok)


func _any_attack_out() -> bool:
	return attack_crews().any(func(a): return a.is_out())


## A crew is off the engine, or a supply line is down that has to be rolled up.
func crews_out() -> bool:
	if _any_attack_out():
		return true
	if run == Run.CREW_LAYING or run == Run.PACKING:
		return true
	return run == Run.NONE and supply != null and not hose_path.is_empty() and path.is_empty()


## Leaving: with crews out, pack up first and do `then` once everyone is aboard.
## True if it has to wait.
func _wait_for_crews(then: Callable) -> bool:
	if not crews_out():
		return false
	pending = then
	if run != Run.PACKING:
		_start_packing()
		game.callout(tr("radio.engine.packing_before_move"), "hourglass", self)
	return true


## Attack crew back to the engine; hose crew walks out along the line rolling it up and back.
func _start_packing() -> void:
	for a in attack_crews():
		a.recall()
	wet = false
	line_done = false
	target = Vector2i(-1, -1)
	rolling = false
	if run == Run.CREW_LAYING:
		rolling = true
		# Still laying out from the engine: roll the part that is down back up. Walking back
		# from the coupled source: out to it again to uncouple, then roll up towards the engine.
		lay_phase = Lay.ROLL_BACK if lay_phase == Lay.OUT else Lay.ROLL_OUT
	elif supply != null and hose_path.size() > 1 and layer_ready():
		rolling = true
		lay_phase = Lay.ROLL_OUT
		lay_pos = 0.0
		lay_end = hose_path.size() - 1
		layer.global_position = _lay_point(0.0)
		layer.visible = not (one_team() and _any_attack_out())
	run = Run.PACKING
	_update_label()


func layer_ready() -> bool:
	if layer == null:
		layer = UnitKit.make_rigged(layer_model(), game.make_mat(D.GEAR_COLOR))
		layer.top_level = true
		add_child(layer)
		# What the hose crew is doing, above it like every crew's status (mobile_unit.refresh_status).
		layer_icon = Sprite3D.new()
		layer_icon.layers = D.LABEL_LAYER
		layer_icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		layer_icon.no_depth_test = true
		layer_icon.render_priority = 10
		layer_icon.pixel_size = 0.009
		layer_icon.position.y = 2.8
		layer.add_child(layer_icon)
		layer_label = Label3D.new()
		layer_label.layers = D.LABEL_LAYER
		layer_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		layer_label.no_depth_test = true
		layer_label.pixel_size = 0.008
		layer_label.font_size = 40
		layer_label.outline_size = 12
		layer_label.position.y = 2.0
		layer.add_child(layer_label)
		_layer_status()
	return true


## The supply-line crew's picture and text: walking out to the source, laying the line back, rolling it up.
func _layer_status() -> void:
	if layer_icon == null:
		return
	var icon := "t_hose"
	var txt := tr("status.laying_hose")
	if run == Run.PACKING:
		txt = tr("status.rolling_up")
	elif run == Run.CREW_LAYING and lay_phase == Lay.BACK:
		icon = "do_walk"
		txt = tr("status.walking")
	layer_icon.texture = Icons.badge(icon, Icons.agent(agent), 64)
	layer_label.text = txt


## Packing: roll the line up; once both crews are aboard, carry on.
func _pack_step(delta: float) -> void:
	if rolling and one_team():
		if _any_attack_out():
			_draw_line()
			return
		layer.visible = true
	if rolling:
		var prev := layer.global_position
		if lay_phase == Lay.ROLL_OUT:
			lay_pos = _lay_move(lay_pos, float(lay_end), game.walk_speed() * delta)
			if lay_pos >= float(lay_end):
				lay_phase = Lay.ROLL_BACK  # uncoupled: roll the line up on the way back to the engine
		else:
			lay_pos = _lay_move(lay_pos, 0.0, game.walk_speed() * delta)
			if lay_pos <= 0.0:
				rolling = false
				layer.visible = false
		if rolling:
			_walk_layer(prev, _lay_point(lay_pos), delta)
	_draw_line()
	if rolling or _any_attack_out():
		return
	_unhook()
	run = Run.NONE
	var then := pending
	pending = Callable()
	_update_label()
	if then.is_valid():
		then.call()


func _update_label() -> void:
	set_world_icon(Icons.agent(agent))
	_layer_status()
	var txt: String = tr(D.AGENT_NAMES[agent])
	if at_home:
		txt += tr("label.engine.in_bay")
	elif run == Run.PACKING:
		txt += tr("label.engine.packing")
	elif returning or backing > 0:
		txt += tr("label.engine.returning")
	elif run == Run.TO_SOURCE:
		txt += tr("label.engine.fetching_water")
	elif run == Run.LAYING:
		txt += tr("label.engine.laying_hose")
	elif run == Run.TO_REFILL:
		txt += tr("label.engine.refill_run")
	elif run == Run.FILLING:
		txt += tr("label.engine.refilling")
	elif run == Run.CREW_LAYING and not line_coupled():
		txt += tr("label.engine.crew_laying")
		txt += _tank_text()
	elif path.is_empty() and not wet:
		if supply != null:
			txt += tr("label.engine.charging")
		txt += _tank_text()
	elif wet and tank < tank_max():
		txt += tr("label.engine.filling_tank") % roundi(tank_frac() * 100.0)  # hooked up: the tank climbs back up
	label.text = txt
	label.visible = not at_home  # parked in its bay: the bay card says it all
	if nickname_tag:
		nickname_tag.visible = not at_home
	label.modulate = Color(1, 1, 1) if (wet or tank > 0.0 or not path.is_empty() or flood_only(cell)) else Color(1, 0.4, 0.3)


func _tank_text() -> String:
	if tank_max() <= 0.0:
		return "" if flood_only(cell) else tr("label.engine.no_tank")
	return (tr("label.engine.tank") % roundi(tank_frac() * 100.0)) if tank > 0.0 else tr("label.engine.tank_empty")


## The supply line lies between the parked engine and its source, coupled at both ends. The crew
## member who laid it may still be walking back: the water does not wait for them.
func line_coupled() -> bool:
	return supply != null and (run == Run.NONE or (run == Run.CREW_LAYING and lay_phase == Lay.BACK))


## Hooked up and parked: crews may connect to this engine.
func is_supply_ready() -> bool:
	return alive and line_coupled() and path.is_empty() and line_done


func hose_anchor() -> Vector3:
	return global_position


func passable(c: Vector2i) -> bool:
	var i: int = game.grid.idx(c)
	return game.grid.mat[i] != D.Mat.BUILDING and game.grid.intensity[i] < D.ENGINE_MAX_HEAT


func can_stand(c: Vector2i) -> bool:
	if not game.grid.in_bounds(c) or game.grid.mat[game.grid.idx(c)] == D.Mat.BUILDING:
		return false
	return game.grid.heat(c) < D.ENGINE_MAX_HEAT


## Drive to tile c and park there. On a burning tile it parks in reach of that fire, which its gun and hand
## lines then take first. `fire`: that fire, when c is already the parking spot picked for it. `flood`: the
## flood it is sent to, c being the parking spot there.
func order_move(c: Vector2i, fire := Vector2i(-1, -1), flood = null) -> bool:
	if game.grid.station_set.has(c):
		return order_return()  # back into its bay
	flood_job = flood
	if is_instance_valid(flood) and _can_stay() and flood.dist_to_water(cell) <= D.FLOOD_PARK_MAX \
			and flood.task_at(cell) == null:
		attack_held = false
		_fight_first(Vector2i(-1, -1))  # parked beside the water already: only the crews move
		return true
	var first := fire if fire.x >= 0 else c
	if not game.grid.is_burning(first):
		first = Vector2i(-1, -1)
	if first.x >= 0 and _can_stay() and _reaches_from(cell, first):
		attack_held = false
		_fight_first(first)  # set up in reach of it already: only the streams move
		return true
	var b: int = game.grid.bld[game.grid.idx(c)]
	if b >= 0:
		# A tap on a building: park where the hose reaches it (the autopilot's pick).
		var tiles: Array = game.grid.building_tiles[b]
		var spot: Vector2i = _fire_park(first, tiles) if first.x >= 0 else game.Autopilot._engine_spot(game, tiles)
		if spot.x < 0:
			game.callout(tr("radio.engine.no_room"), "let_go", self)
			return false
		c = spot
	if game.grid.blocked_set.has(c) and not game.ladder_closed(c):  # beside a set-up ladder truck: parks next to it
		# A tap on a crashed car: park beside it, in deck-gun reach of the wreck and its fuel.
		var w: Node3D = game.wreck_at(c)
		var beside: Vector2i = game.Autopilot._engine_spot(game, w.tiles + w.spills) if w != null else Vector2i(-1, -1)
		if beside.x < 0:
			game.callout(tr("radio.engine.not_on_wreck"), "let_go", self)
			return false
		c = beside
	if not game.lot_ok(c, self):
		# A tap in a parking lot: the nearest free spot (keeps the aisle and the road free).
		var sp: Vector2i = game.free_spot_near(c, self)
		if sp.x < 0:
			game.callout(tr("radio.engine.lot_full"), "let_go", self)
			return false
		c = sp
	c = _free_spot(c)
	if c == cell and supply != null and path.is_empty() and not returning and crews_ready():
		attack_held = false
		_fight_first(first)
		return true  # parked there already: the supply line stays coupled
	if game.grid.bfs_path(cell, {c: true}, passable, Callable(), false).is_empty():
		game.callout(tr("radio.no_safe_route") % display_name(), "let_go", self)
		return false
	if _wait_for_crews(order_move.bind(c, first, flood)):
		return true
	returning = false
	attack_held = false
	_fight_first(first)
	_unhook()
	_leave_home()
	light_bar.active = game.incident_near(c)  # beacons only on the way to an incident
	park = c
	_plan_run()
	return true


## The fire the player picked ((-1, -1): none), for the deck gun and the hand lines.
func _fight_first(fire: Vector2i) -> void:
	fire_first = fire
	if fire.x >= 0:
		target = Vector2i(-1, -1)
		retarget = 0.0
	for a in attack_crews():
		a.fight_first(fire)


## Parked for work where it may stay: not next to flames.
func _can_stay() -> bool:
	return not at_home and not returning and backing == 0 and path.is_empty() and crews_ready() \
		and not game.fire_close(cell)


## Parked on tile `at`, its deck gun (without one, a hand line) reaches the fire on tile `fire`.
func _reaches_from(at: Vector2i, fire: Vector2i) -> bool:
	if has_deck_gun():
		return Vector2(fire - at).length() <= gun_range()
	return absi(fire.x - at.x) + absi(fire.y - at.y) <= hand_reach() + 1


## Its last order takes it to one of the tiles `fires`: it is there or parked in reach of one, on its way, or
## packing up to go there.
func sent_to(fires: Array) -> bool:
	if at_home or returning or backing > 0 or pending == order_return:
		return false
	var at := park
	var first := fire_first
	if pending.is_valid() and pending.get_method() == &"order_move":
		var order: Array = pending.get_bound_arguments()
		at = order[0]
		first = order[1]
	return fires.any(func(f: Vector2i) -> bool: return f == first or _reaches_from(at, f))


## Where to park for the burning tile `fire` of a building (`tiles`): the usual spot for the building if
## the fire is in reach from there, else one picked for that tile alone (large buildings, taken spots).
func _fire_park(fire: Vector2i, tiles: Array) -> Vector2i:
	var usual: Vector2i = game.Autopilot._engine_spot(game, tiles)
	var spot := usual
	var avoid: Array = []
	for k in FIRE_PARK_TRIES:
		if spot.x >= 0:
			var at: Vector2i = game.park_spot(spot, _park_ok, self)
			if _reaches_from(at, fire):
				return at
			avoid.append(spot)
		spot = game.Autopilot._engine_spot(game, [fire], avoid)
		if spot.x < 0:
			break
	return usual


func _park_ok(n: Vector2i) -> bool:
	return game.grid.mat[game.grid.idx(n)] != D.Mat.BUILDING and not game.grid.lot_set.has(n) \
		and not game.grid.lake_set.has(n) and game.lot_ok(n, self)


## Tile c to park on, or the nearest free one if it is taken (main.park_spot).
func _free_spot(c: Vector2i) -> Vector2i:
	return game.park_spot(c, _park_ok, self)


## The parking spot turned out taken (another vehicle stands there): drive to the
## nearest free one instead. Only on a plain drive; a hose run keeps its spot and waits.
func repick_stop() -> void:
	if returning or run != Run.NONE or path.size() != 1 or path[0] != park:
		return
	var c := _free_spot(park)
	if c == park:
		return
	park = c
	_plan_run()


func on_sim_tick() -> void:
	super()
	_check_agent()
	if not alive or is_queued_for_deletion() or at_home or backing > 0 or run == Run.PACKING:
		return
	if path.is_empty() and not returning and run == Run.NONE and supply == null \
			and tank < tank_max() and _source_here() and not game.incident_near(cell):
		park = cell  # driven right onto a hydrant or pond: fill up on the spot
		run = Run.FILLING  # (at a fire it hooks up instead, which tops up the tank too)
		game.callout(tr("radio.engine.filling_here"), "hydrant", self)
		_update_label()
		return
	if path.is_empty() and not returning and not game.incident_near(cell, false, true):
		_stand_down()
		_check_route_ahead()
		return
	_clear_for = 0.0
	if fire_first.x >= 0 and not game.grid.is_burning(fire_first):
		fire_first = Vector2i(-1, -1)  # it is out: on with the hottest fire in reach
	if path.is_empty() and not returning and not light_bar.active:
		light_bar.active = true  # it flared up again right here: back to work
	if path.is_empty() and not returning and crews_ready() and not attack_held:
		for a in attack_crews():
			if not a.is_out():
				a.deploy()  # parked on scene: attack crews out onto the fire
	if path.is_empty():
		if not hose_path.is_empty() and not game.supply_alive(supply):
			_unhook()
		if supply == null and run == Run.NONE and not returning and not flood_only(cell):
			if not game.find_supply(cell, self, true).is_empty():
				park = cell
				_plan_run()
			elif tank <= 0.0 and tank_max() > 0.0:
				_plan_refill()
		_update_label()
	_check_route_ahead()


## Parked with nothing burning nearby: after a short while the crews pack up, and once
## everyone is aboard the beacons go off. The engine waits there for orders.
func _stand_down() -> void:
	if run != Run.NONE and run != Run.CREW_LAYING:
		return  # filling up or on a run: not standing on scene
	_clear_for += game.SIM_TICK
	if _clear_for < D.INCIDENT_CLEAR_TIME:
		return
	if crews_out():
		if run != Run.PACKING:
			pending = _beacons_off
			_start_packing()
			game.callout(tr("radio.engine.fire_out_packing"), "fires_out", self)
	elif light_bar.active:
		_beacons_off()


func _beacons_off() -> void:
	if light_bar.active:
		light_bar.active = false
		game.callout(tr("radio.engine.standing_by"), "st_ready", self)


func _move_speed() -> float:
	if run == Run.LAYING:
		return speed * D.HOSE_LAY_SPEED * game.hose_speed_mult() / D.CREW_WALK_SPEED
	return speed * float(stat("speed")) * game.career.mult("driving")


## A full tank in seconds of spray (its type's tank, times Bigger tank). 0: no tank.
func tank_max() -> float:
	return float(stat("tank")) * (game.career.mult("tank") if game else 1.0)


func _entered_cell() -> void:
	if run == Run.LAYING:
		laid.append(cell)


func _after_step() -> void:
	_draw_line()


## Parked: charge the line once it is coupled, then spray. Unhooked, spray from the tank.
func _idle(delta: float) -> void:
	if at_home:
		tank = minf(tank + D.ENGINE_REFILL_RATE * delta, tank_max())  # topped up in the bay
		return
	if run == Run.PACKING:
		_pack_step(delta)
		return
	if run == Run.FILLING:
		_refill(delta)
		return
	if run == Run.CREW_LAYING:
		_crew_step(delta)
	if not hose_path.is_empty() and not game.supply_alive(supply):
		_unhook()
	if line_coupled() and not line_done:
		hook_timer -= delta
		if hook_timer <= 0.0:
			line_done = true
			wet = game.supply_alive(supply) and supply.wet
			_update_label()
	_draw_line()
	if wet:
		_refill(delta)
		_fire(delta)
	elif (run == Run.NONE or run == Run.CREW_LAYING) and tank > 0.0:
		if _fire(delta):
			tank = maxf(tank - delta, 0.0)
			if tank <= 0.0 and run == Run.CREW_LAYING:
				_update_label()  # the line is on its way: wait for it
			elif tank <= 0.0:
				game.callout(tr("radio.engine.tank_empty"), "pipe_dry", self, null, false,
					func() -> bool: return tank > 0.0 or wet or at_home)
				_plan_refill()
			elif int(tank + delta) != int(tank):
				_update_label()


## Standing on a working hydrant or pond (its own tile).
func _source_here() -> bool:
	for wp in game.water_points:
		if wp.cell == cell and wp.wet and not wp.broken:
			return true
	return false


## Top up the tank at the source. A refill stop ends when the tank is full: back to the parking spot.
func _refill(delta: float) -> void:
	var before := tank
	tank = minf(tank + D.ENGINE_REFILL_RATE * delta, tank_max())
	if run == Run.FILLING and tank >= tank_max():
		run = Run.NONE
		if park != cell:
			_path_to({park: true}, true)
	if int(before) != int(tank) or run == Run.NONE:
		_update_label()


## Tank empty, no hookup: drive to the nearest hydrant or pond (any distance), fill up, come back.
func _plan_refill() -> void:
	if tank_max() <= 0.0:
		_update_label()  # no tank to fill: it waits for a supply line
		return
	if flood_only(cell):
		_update_label()  # the pumps run without its tank
		return
	if _wait_for_crews(_plan_refill):
		return
	var goals := {}
	for wp in game.water_points:
		if not wp.broken:
			goals[wp.cell] = true
	if goals.is_empty():
		_update_label()
		return
	if park.x < 0:
		park = cell
	if goals.has(cell):
		run = Run.FILLING
	elif _path_to(_nearest_source(goals), true) or _path_to(goals, true):
		run = Run.TO_REFILL
	_update_label()


## The one of `goals` with the shortest drive. The side of the street it is on doesn't count
## (the route there still keeps to the lanes).
func _nearest_source(goals: Dictionary) -> Dictionary:
	var g = game.grid
	var way: Array[Vector2i] = g.cheap_path(cell, goals, passable, func(c: Vector2i) -> int:
		return 1 if g.mat[g.idx(c)] == D.Mat.ROAD else D.YARD_DRIVE_COST)
	return goals if way.is_empty() else {way.back(): true}


## Fetch water for parking spot `park`: drive to the nearest hydrant, pond or hooked-up engine in
## hose reach, then back laying the line. No source in reach, or only a flood there: just drive there.
func _plan_run() -> void:
	var r: Dictionary = {} if flood_only(park) else game.find_supply(park, self, true)
	if one_team() and not r.is_empty() and _any_attack_out():
		pending = _plan_run  # the crew that lays the line is out at a flood: back to the vehicle first
		_start_packing()
		return
	var stays: bool = cell == park and (lays_on_foot() or r.is_empty())
	if not stays and _wait_for_crews(_plan_run):
		return
	if not r.is_empty() and lays_on_foot():
		# Straight to the spot (an engine with water aboard sprays at once); a crew member lays the line.
		if cell == park:
			_crew_lay(r)
			return
		_path_to({park: true})
		_update_label()
		return
	if not r.is_empty():
		r = game.drive_supply(r)
		var src_tile: Vector2i = game.couple_tile(r)
		if _path_to({src_tile: true}, true):
			supply = r.src
			hose_path.assign(r.path)
			line_done = false
			wet = false
			run = Run.TO_SOURCE
			game.callout(tr("radio.engine.to_source") % [_supply_name(), hose_path.size() - 1], "hydrant", self)
			if path.is_empty():
				_arrived()
			_update_label()
			return
	_path_to({park: true})
	_update_label()


## Send a crew member from the parked engine to the source along r.path; they lay the line back.
func _crew_lay(r: Dictionary) -> void:
	supply = r.src
	hose_path.assign(r.path)
	line_done = false
	wet = false
	run = Run.CREW_LAYING
	lay_phase = Lay.OUT
	lay_pos = 0.0
	lay_end = maxi(hose_path.find(game.couple_tile(r)), 0)
	layer_ready()
	layer.global_position = _lay_point(0.0)
	layer.visible = true
	say_laying(hose_path.size() - 1)
	_update_label()


## World point at position t (tiles) along hose_path.
func _lay_point(t: float) -> Vector3:
	var i := clampi(int(floor(t)), 0, hose_path.size() - 1)
	if i == hose_path.size() - 1:
		return _lay_spot(i)
	var leg := _lay_leg(i)
	var left := (t - float(i)) * _length_of(leg)
	for k in range(1, leg.size()):
		var d := leg[k - 1].distance_to(leg[k])
		if left <= d and d > 0.0:
			return leg[k - 1].lerp(leg[k], left / d)
		left -= d
	return leg[leg.size() - 1]


## The way the crew walks from spot i of the line to the next one.
func _lay_leg(i: int) -> PackedVector3Array:
	var a := _lay_spot(i)
	var b := _lay_spot(i + 1)
	var leg := PackedVector3Array([a])
	leg.append_array(way_round(a, b))
	leg.append(b)
	return leg


static func _length_of(pts: PackedVector3Array) -> float:
	var sum := 0.0
	for k in range(1, pts.size()):
		sum += pts[k - 1].distance_to(pts[k])
	return sum


## Position t moved `tiles` tile lengths of real ground towards `end` (both along hose_path).
## The spots along the line lie unevenly apart (sidewalk, corners, junction centres, the engine),
## so each segment is walked by its true length: the crew keeps one steady pace.
func _lay_move(t: float, end: float, tiles: float) -> float:
	var last := hose_path.size() - 1
	if last < 1:
		return end
	var left: float = tiles * game.tile_size
	while left > 0.0 and not is_equal_approx(t, end):
		var fwd := end > t
		var i := clampi(int(floor(t)) if fwd else int(ceil(t)) - 1, 0, last - 1)
		var bound := minf(float(i + 1), end) if fwd else maxf(float(i), end)
		var seg := _length_of(_lay_leg(i))
		var need := absf(bound - t) * seg
		if need <= left:
			t = bound
			left -= need
		else:
			t += (left / seg) * (1.0 if fwd else -1.0)
			left = 0.0
	return end if is_equal_approx(t, end) else t  # exactly there: callers compare with >= and <=


## Where the crew laying the line walks: from the engine's door (crew_door) along the sidewalk
## (game.hose_spot) to the source, never under the engine.
func _lay_spot(k: int) -> Vector3:
	if k == 0:
		return crew_door()
	if k == hose_path.size() - 1:
		return keep_out(game.cell_to_world(hose_path[k]))
	return keep_out(game.hose_spot(hose_path[k]))


## Walk out to the source paying out the line from the engine, couple, walk back, climb aboard.
func _crew_step(delta: float) -> void:
	if layer == null or hose_path.is_empty():
		_unhook()
		return
	var prev := layer.global_position
	if lay_phase == Lay.OUT:
		lay_pos = _lay_move(lay_pos, float(lay_end), D.HOSE_LAY_SPEED * game.hose_speed_mult() * delta)
		if lay_pos >= float(lay_end):
			# Coupled at the source: the line is charged (see _idle) while they walk back to the engine.
			lay_phase = Lay.BACK
			hook_timer = game.charge_time()
			_update_label()
	else:
		lay_pos = _lay_move(lay_pos, 0.0, game.walk_speed() * delta)
	var at := _lay_point(lay_pos)
	if lay_phase == Lay.BACK and lay_pos <= 0.0:
		# Back at the engine: the crew climbs aboard.
		layer.visible = false
		run = Run.NONE
		_update_label()
		return
	_walk_layer(prev, at, delta)


func _walk_layer(prev: Vector3, at: Vector3, delta: float) -> void:
	layer.global_position = at
	var dir := at - prev
	dir.y = 0.0
	if dir.length() > 0.001:
		layer.look_at(at + dir, Vector3.UP)
		UnitKit.play(layer, "walk", dir.length() / maxf(delta, 0.001) / UnitKit.WALK_CYCLE_M)
	else:
		UnitKit.play(layer, "idle")


func _unhook() -> void:
	if layer and not rolling:
		layer.visible = false
	supply = null
	run = Run.NONE
	laid.clear()
	hose_path.clear()
	line_done = false
	wet = false
	target = Vector2i(-1, -1)
	if supply_line:
		supply_line.clear_line()
	_update_label()


## The part of the supply line the crew member has laid from the engine so far: from the
## engine along hose_path up to where they stand (while laying out, or rolling it back up).
func _laid_from_engine() -> PackedVector3Array:
	var head: Array = hose_path.slice(0, int(floor(lay_pos)) + 1)
	head.reverse()
	var pts: PackedVector3Array = game.hose_points(layer.global_position, head, null, 0.3)
	pts[0] = global_position  # hose_points ends at the tile centre; the line starts at the engine
	return pts


func _draw_line() -> void:
	if run == Run.PACKING:
		if rolling and lay_phase == Lay.ROLL_OUT and not hose_path.is_empty():
			supply_line.set_line(game.hose_points(global_position, hose_path, supply, 0.3), 1.0, false)
		elif rolling and lay_phase == Lay.ROLL_BACK and not hose_path.is_empty():
			supply_line.set_line(_laid_from_engine(), 1.0, false)
		else:
			supply_line.clear_line()
		return
	if supply == null or hose_path.is_empty() or run == Run.TO_SOURCE:
		supply_line.clear_line()
		return
	if run == Run.CREW_LAYING and lay_phase == Lay.OUT:
		supply_line.set_line(_laid_from_engine(), 1.0, false)
		return
	if run == Run.LAYING:
		var pts: Array = [cell]
		for k in range(laid.size() - 1, -1, -1):
			pts.append(laid[k])
		supply_line.set_line(game.hose_points(global_position, pts, supply, 0.3), 1.0, false)
		return
	supply_line.set_line(game.hose_points(global_position, hose_path, supply, 0.3), 1.0, wet)


## Continuous stream from the deck gun with the agent the player picked. Fire it would
## make worse is left alone (and the player told so). True if it sprayed this frame.
func _fire(delta: float) -> bool:
	if not has_deck_gun():
		return false  # only its hand lines spray
	if feeding != null and is_instance_valid(feeding) and feeding.job.target.x >= 0:
		return false  # its tank feeds a ladder truck's gun, which has a fire to spray (shared tank)
	retarget -= delta
	var locked: bool = target.x >= 0 and game.grid.is_target(target) \
		and Vector2(target - cell).length() <= gun_range() and game.grid.agent_helps(target, agent)
	if not locked:
		target = Vector2i(-1, -1)
		if retarget > 0.0:
			return false
		retarget = D.RETARGET_TIME
		target = game.grid.find_target(cell, gun_range(), agent, fire_first)
		if target.x < 0:
			var any: Vector2i = game.grid.find_target(cell, gun_range())
			if any.x < 0:
				any = game.grid.find_target(cell, gun_range(), D.Agent.FOAM)  # spilt fuel: only foam covers it
			if any.x >= 0:
				_say_holding(any)
			return false
	var impact: Vector3 = game.impact_point(target, cell)
	if not _aim_gun(game.cell_to_world(target), delta):
		return false  # still swivelling toward it
	var nozzle := gun.to_global(_gun_tip)
	if spray_fx:
		spray_fx.aim(nozzle, impact)
	game.spray(nozzle, target, agent, D.ENGINE_FLOW * float(stat("gun_flow")) * game.career.mult("pump") * delta)
	return true


## Swivel and tilt the deck gun toward world point `at`; the engine itself turns only when
## `at` lies outside the gun's arc (gun_arc). True once the gun points at it.
func _aim_gun(at: Vector3, delta: float) -> bool:
	var local := model.to_local(at) - gun.position
	var yaw := atan2(-local.x, -local.z)
	var half := deg_to_rad(float(stat("gun_arc"))) * 0.5
	if absf(yaw) > half + 0.001:
		var dir := at - position
		dir.y = 0.0
		if dir.length() > 0.05:
			look_at(position + dir, Vector3.UP)  # outside the arc: the vehicle turns instead
		yaw = clampf(yaw, -half, half)
	var reach: float = gun_range() * game.tile_size
	var t := clampf(Vector2(local.x, local.z).length() / maxf(reach, 0.001), 0.0, 1.0)
	var pitch := deg_to_rad(lerpf(D.DECK_GUN_TILT.x, D.DECK_GUN_TILT.y, t))
	_turn_gun(yaw, pitch, delta)
	return absf(angle_difference(gun_yaw, yaw)) <= deg_to_rad(D.DECK_GUN_AIMED)


## Move the turret toward yaw / pitch at no more than D.DECK_GUN_TURN_RATE.
func _turn_gun(yaw: float, pitch: float, delta: float) -> void:
	var step := deg_to_rad(D.DECK_GUN_TURN_RATE) * delta
	gun_yaw = rotate_toward(gun_yaw, yaw, step)
	gun_pitch = move_toward(gun_pitch, pitch, step)
	gun.rotation = Vector3(gun_pitch, gun_yaw, 0.0)


## How far the deck gun reaches, in tiles.
func gun_range() -> float:
	return D.ENGINE_RANGE + float(stat("gun_range"))


## R: unhook and drive back to its bay (backs in, ready to roll out again).
func order_return() -> bool:
	if at_home or backing > 0:
		return false
	if _wait_for_crews(order_return):
		game.callout(tr("radio.engine.packing_home"), "st_back", self)
		return true
	_unhook()
	if not _go_to_station():
		return false
	flood_job = null
	game.callout(tr("radio.engine.heading_home"), "st_back", self)
	light_bar.active = false
	_update_label()
	return true


func _arrived() -> void:
	if _check_home():
		return
	if run == Run.TO_REFILL:
		run = Run.FILLING
		_update_label()
		return
	if run == Run.TO_SOURCE:
		# Coupled up (the tank fills up gradually once the line is charged, see _refill): drive back to the parking spot paying out the line.
		run = Run.LAYING
		laid = [cell]
		path.clear()
		for k in range(hose_path.size() - 2, -1, -1):
			path.append(hose_path[k])
		goal = park
		if path.is_empty():
			_arrived()
	elif run == Run.LAYING:
		hose_path.clear()
		for k in range(laid.size() - 1, -1, -1):
			hose_path.append(laid[k])
		game.close_line(hose_path, supply)
		run = Run.NONE
		hook_timer = game.charge_time()
	_update_label()


func die() -> void:
	for a in attack_crews():
		if not a.is_out():
			game.units.erase(a)
			a.die()  # aboard: lost with the engine
	super()
