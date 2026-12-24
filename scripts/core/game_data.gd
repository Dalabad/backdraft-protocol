extends RefCounted
## Shared enums and balance tables. Everything tunable lives here.

enum Mat { ROAD, YARD, BUILDING }
enum Fire { NORMAL, OIL, ELECTRIC }
enum Agent { WATER, FOAM, CO2 }

## Names below are translation keys (locale/*.po): display code passes them through tr().
const FIRE_NAMES := ["common.normal", "fire.type.oil", "fire.type.electrical"]
const FIRE_TAGS := ["", "OIL", "ELEC"]
const AGENT_NAMES := ["agent.water", "agent.foam", "agent.co2"]
const AGENT_COLORS := [Color(0.25, 0.55, 1.0), Color(0.95, 0.95, 0.85), Color(0.6, 0.65, 0.7)]
## Fixed colour of the fire gear's accent part: an engine's side stripe and centre lamp,
## and every hose (reel, hose cart, hand line). It does not follow the agent: the icon
## over the vehicle or crew shows that.
const GEAR_COLOR := Color(1.0, 0.8, 0.12)
const FIRE_COLORS := [Color(1.0, 0.5, 0.1), Color(0.95, 0.85, 0.15), Color(0.35, 0.75, 1.0)]
const UNKNOWN_FIRE_COLOR := Color(0.9, 0.25, 0.2)

## EFFECT[agent][fire] multiplies agent strength.
## Negative = knocks the fire down. Positive = makes it worse.
const EFFECT := [
	[-1.0, 0.6, 0.6],     # Water: good on normal, worse on oil and electrical
	[-0.7, -1.0, 0.35],   # Foam: best on oil, ok on normal, bad on electrical
	[-0.45, -0.35, -1.0], # CO2: best on electrical, weak elsewhere
]
## Chance of burning oil splashing per unit of water power applied
## (amount-based, so continuous streams splash at the same rate at any framerate).
const WATER_OIL_SPLASH_PER_POWER := 1.6

## Indexed by Mat.
const FLAMMABILITY := [0.0, 0.3, 1.0]
const START_FUEL := [0.3, 0.35, 1.0]
const OIL_ROAD_SPREAD := 0.25
## Indexed by Fire.
const TYPE_SPREAD := [1.0, 1.35, 0.7]
const TYPE_GROWTH := [1.0, 1.3, 0.8]

const SPREAD_BASE := 0.03  # a burning tile sets its neighbour alight after ~25s (Normal)
const GROWTH := 0.02
const BURN_RATE := 0.003
## Knock-down pace on buildings and yards (fire_grid.apply_agent; not car, bin or grass fires):
## one engine at work (deck gun plus hand line, ENGINE_FLOW + HANDLINE_FLOW) puts out a fully
## burning tile in KNOCKDOWN_TILE_TIME seconds, and the last burning tile of a fire (none other
## within LAST_TILE_RADIUS tiles) in LAST_TILE_TIME, as its hidden embers take longer. A tile
## under a stream that helps, and the tiles next to it, do not grow while it is hit (the water
## cools them).
const KNOCKDOWN_TILE_TIME := 5.0
const LAST_TILE_TIME := 10.0
const LAST_TILE_RADIUS := 2
## Per tick, unburnt tiles cool down a little (so brief exposure fades).
const EXPOSURE_DECAY := 0.999
const EMBER_CHANCE := 0.0015
## Hay (grid.hay_set: the barn, and the bales outside; farm_props.gd): the barn's tiles flare up HAY_GROWTH
## times as fast, light HAY_SPREAD times as fast and throw HAY_EMBER times the embers, so the fire soon
## reaches the stable. A bale lights at HAY_BALE_SPREAD (plain grass: 0.3); a burning bale gives off
## only HAY_BALE_HEAT of the usual heat, which leaves time to save the barn beside a burning stack.
const HAY_GROWTH := 2.0
const HAY_SPREAD := 1.6
const HAY_EMBER := 4.0
const HAY_EMBER_TRIES := 6
const HAY_BALE_SPREAD := 0.8
const HAY_BALE_HEAT := 0.4
## From a shift's second alarm on, this share of building fires is the barn's, until it has burnt once; and
## this share of barn fires starts in the stack of hay beside it.
const BARN_SHARE := 0.2
const HAY_FIRST := 0.5

## Passability thresholds (fire intensity a walker will enter).
const VICTIM_MAX_HEAT := 0.25
const ENGINE_MAX_HEAT := 0.3
const CREW_MAX_HEAT := 0.5
const CREW_DEATH_HEAT := 0.85
## Vehicles route by cost: a yard (grass) tile costs this many road tiles,
## so they only cut across grass when the road detour is much longer.
const YARD_DRIVE_COST := 8
## Extra cost per tile driven against the lane (keep right; oncoming lane only to get round).
const WRONG_LANE_COST := 4
## Ambient cars (fire_grid.road_path with keep_lanes): extra cost of turning back at a
## junction (two turns the same way across it, back the way it came). A car drives round
## the block instead unless that is this many tiles longer, so traffic coming in over the
## map edge does not turn round at the first junction and leave the same way.
const U_TURN_COST := 80
## Extra cost per tile driven the wrong way down a one-way street (beacons on only; the
## whole street is clear of oncoming traffic, so it is the way in when it saves a detour).
const ONE_WAY_RUSH_COST := 1
## A route of the fire service gives up keeping to the lanes where that saves this many tiles.
const LANE_DETOUR := 4
## Planning a way past a vehicle that stands in the road (fire_grid.road_path with `passing`): a tile
## costs this much against 1 more for one in the oncoming lane, so a short stretch in that lane beats
## any way round the block.
const PASS_TILE_COST := 3
## Hitboxes: a unit waiting on another unit in its way re-routes around it after
## BLOCK_REPLAN_TIME seconds; after BLOCK_SQUEEZE_TIME it squeezes past (no gridlock).
const BLOCK_REPLAN_TIME := 0.5
## Going round one that is only held up for a moment is worth BLOCK_DETOUR_MAX more tiles; if it has not
## moved for BLOCK_DETOUR_TIME seconds, ROUND_DETOUR_MAX.
const BLOCK_DETOUR_MAX := 4
const BLOCK_DETOUR_TIME := 4.0
const BLOCK_SQUEEZE_TIME := 3.0
## A vehicle behind a fire service vehicle that is itself driving on waits longer than that, or a
## queue at a stop sign would drive into itself; still not for ever (see main._patience).
const BLOCK_QUEUE_TIME := 25.0
const LIT_QUEUE_TIME := 8.0  # the same with beacons on
## A vehicle with beacons on waits only this long for one without that cannot clear the way because it
## waits for it in turn, and no vehicle without beacons enters a tile one with beacons drives onto
## within LIT_CLAIM_STEPS steps.
const LIT_PASS_TIME := 0.8
const LIT_CLAIM_STEPS := 3
## A vehicle without beacons pulls out into the oncoming lane (past one that stands there, or up to its
## bay) only once nobody comes towards it within ONCOMING_LOOK steps of that stretch. After
## ONCOMING_WAIT seconds it takes another way if there is one, else it goes.
const ONCOMING_LOOK := 4
const ONCOMING_WAIT := 8.0
## An ambulance takes the engines' careful way home (near lane, back in) only if it costs at most this many extra tiles.
const HOME_DETOUR_MAX := 6
const VICTIM_HARM_HEAT := 0.5
const VICTIM_DEATH_TIME := 3.0
## Alarm size (incident_director.dispatch): a house fire brings OCCUPANT_EXTRA_MAX more people
## at most, one per OCCUPANT_AREA_STEP storey-tiles of floor (non-garage tiles times storeys)
## above OCCUPANT_AREA_BASE; half of them (rounded down) trapped when the call has trapped people.
## A crash has at least one person trapped in each car, and each car has a passenger with
## CRASH_PASSENGER_CHANCE, at most CRASH_MAX_PER_CAR people per car.
const OCCUPANT_AREA_BASE := 4
const OCCUPANT_AREA_STEP := 8
const OCCUPANT_EXTRA_MAX := 3
const CRASH_PASSENGER_CHANCE := 0.35
const CRASH_MAX_PER_CAR := 2

## Rescue: crews carry victims out to a safe kerbside road tile (no fire within
## DROP_CLEAR_RADIUS tiles, no tile of a burning building within DROP_BUILDING_RADIUS
## tiles); the fire station then sends an ambulance to pick them up.
const DROP_CLEAR_RADIUS := 1
const DROP_BUILDING_RADIUS := 2
const AMBULANCE_SPEED := 3.0      # tiles per second
const AMBULANCE_REACH := 3  # tiles from the patient it still loads from when vehicles stand closer by
const AMBULANCE_LOAD_TIME := 2.0  # seconds to load the patient
## Crew transport: hose and rescue crews ride out of the station in a van, which
## drops them at the kerb nearest their job and parks there.
const TRANSPORT_SPEED := 3.0        # tiles per second
const ENGINE_SPEED := 3.0           # tiles per second, times the engine type's speed
const TRANSPORT_UNLOAD_TIME := 0.8  # seconds for the crew to get out
const CREW_RIDE_MIN_TILES := 12    # crews walk shorter moves; longer ones they ride their van

## Fire station: the player's base and progression. It starts with STATION_START_BAYS
## bays and grows to MAX_BAYS. Bays and vehicles are bought with the money earned
## on missions (the bank carries over between missions, in the save slot: saves.gd).
## Every vehicle lives in its own bay and backs in when it comes home.
const MAX_BAYS := 5
const BAY_KEYS := 10  # bays with a key: 1-9 and 0 (a normal station has MAX_BAYS, the test map up to ten)
const STATION_START_BAYS := 2
const START_BANK := 300
## Cost of building bay k (index into the list, 0-based); the first two come with the station.
const BAY_COSTS := [0, 0, 500, 750, 1000]
## A bay built during a mission takes this long (game seconds); between missions it is instant.
const BAY_BUILD_TIME := 45.0
## Vehicles a bay can hold (vehicle type ids, in shop order). Selling one back pays
## VEHICLE_RESALE of its price. kind: "engine" or "carrier" (how it works); model: its
## kit model; lock: the big bar mark that puts it in the shop (none: always there).
## Engines (PLAN.md P11): tank = seconds of spray (0: none, it sprays only once hooked
## up); deck_gun; gun_flow / gun_range: deck gun strength and extra reach in tiles; gun_arc:
## how far the deck gun swivels, in degrees round its pedestal (360: all the way round; a
## target outside it turns the engine);
## speed: driving speed multiplier; crews: attack crews aboard (hand lines); hose:
## extra supply-line tiles. card: what the shop card shows (name, type tag, special icon).
## Carriers: speed multiplies TRANSPORT_SPEED; the crew is the same aboard every one (no
## special: the other carriers differ in price, speed and looks only).
const VEHICLE_INFO := {
	"engine": {"name": "vehicle.engine.name", "short": "common.todays", "tag": "HLF 20", "kind": "engine", "model": "engine", "cost": 400,
		"tank": 20.0, "deck_gun": true, "gun_flow": 1.0, "gun_range": 0.0, "gun_arc": 360.0, "speed": 1.0, "crews": 1, "hose": 0, "special": ""},
	"engine_gtlf": {"name": "vehicle.engine_gtlf.name", "short": "vehicle.short.big_city", "tag": "GTLF", "kind": "engine", "model": "engine_gtlf", "cost": 650,
		"lock": "engine_models", "tank": 40.0, "deck_gun": true, "gun_flow": 1.4, "gun_range": 1.5, "gun_arc": 360.0, "speed": 0.85, "crews": 1, "hose": 0,
		"special": "big_tank"},
	"engine_lf8": {"name": "vehicle.engine_lf8.name", "short": "vehicle.short.1990s", "tag": "LF 8/6", "kind": "engine", "model": "engine_lf8", "cost": 250,
		"lock": "engine_models", "tank": 12.0, "deck_gun": false, "gun_flow": 1.0, "gun_range": 0.0, "speed": 1.15, "crews": 2, "hose": 0,
		"special": "two_crews"},
	"engine_lf16": {"name": "vehicle.engine_lf16.name", "short": "vehicle.short.oldtimer", "tag": "LF 16-TS", "kind": "engine", "model": "engine_lf16", "cost": 200,
		"lock": "engine_models", "tank": 0.0, "deck_gun": false, "gun_flow": 1.0, "gun_range": 0.0, "speed": 0.85, "crews": 2, "hose": 2,
		"special": "two_crews"},
	# Horse carriage (scripts/units/horse_carriage.gd): no tank, drives off the road; hand_hose: tiles of
	# hand line; its two men lay the hose, hold the nozzle and pump by hand (no second crew).
	"engine_horse": {"name": "vehicle.engine_horse.name", "short": "vehicle.short.horse", "tag": "1898", "kind": "engine", "model": "engine_horse", "cost": 150,
		"lock": "horse", "tank": 0.0, "deck_gun": false, "gun_flow": 1.0, "gun_range": 0.0, "speed": 0.84, "crews": 1, "hose": 0, "hand_hose": 8,
		"special": "hand_pump"},
	"carrier": {"name": "vehicle.carrier.name", "short": "common.todays", "tag": "MTW", "kind": "carrier", "model": "crew_van", "cost": 250,
		"speed": 1.0},
	"carrier_4x4": {"name": "vehicle.carrier_4x4.name", "short": "vehicle.short.off_road", "tag": "MTW 4x4", "kind": "carrier", "model": "carrier_4x4", "cost": 350,
		"lock": "carrier_models", "speed": 1.0},
	"carrier_mzf": {"name": "vehicle.carrier_mzf.name", "short": "vehicle.short.pickup", "tag": "MZF", "kind": "carrier", "model": "carrier_mzf", "cost": 200,
		"lock": "carrier_models", "speed": 1.15},
	"carrier_mtf": {"name": "vehicle.carrier_mtf.name", "short": "vehicle.short.oldtimer", "tag": "MTF", "kind": "carrier", "model": "carrier_mtf", "cost": 150,
		"lock": "carrier_models", "speed": 0.85},
	# Ladder truck (PLAN.md P12): no deck gun, no tank; its crew is the vehicle's own (handled like a
	# carrier's). reach: storeys its basket gets to (the five rising bars on its card).
	"ladder": {"name": "vehicle.ladder.name", "short": "vehicle.short.ladder", "tag": "DLK", "kind": "ladder", "model": "ladder", "cost": 900,
		"lock": "ladder", "speed": 0.85, "tank": 0.0, "deck_gun": false, "reach": 5},
}

## What the vehicles of each kind can do at an incident, for the shop card.
## attack: fights fire with any agent; pump: its crew pumps floods away;
## rescue: gets people out of buildings; cat: fetches cats from trees; cut: frees people from crashed
## cars; saw: clears fallen trees; high_rescue / high_attack: from the ladder's basket.
const KIND_JOBS := {
	"engine": ["attack", "pump"],
	"carrier": ["rescue", "attack", "cat", "cut", "saw"],
	"ladder": ["high_rescue", "high_attack", "cat"],
}

## Lights and sirens by vehicle age: today's vehicles carry the LED light bar (red/blue double flash)
## and an electronic two-tone siren; the 1990s engine two turning blue domes and deeper air horns; the
## oldtimers one slower turning blue dome and a brass bell (scripts/fx/beacons.gd,
## scripts/audio/sounds.gd); the horse carriage has no lights and a hand bell. Vehicle types not listed here are "modern".
const VEHICLE_ERA := {"engine_lf8": "1990s", "engine_lf16": "oldtimer", "carrier_mtf": "oldtimer", "engine_horse": "horse"}
## The siren loop (sounds.gd LOOPS) of each era.
const ERA_SIREN := {"modern": "siren", "1990s": "siren_horn", "oldtimer": "siren_bell", "horse": "hand_bell"}

## Tall buildings (real scale, 3 m storeys): from LADDER_STOREYS up, people on the upper
## floors can only be reached with the ladder truck. Only a few apartment blocks are that
## tall (town_builder._tall_buildings): at most TALL_SHARE of them, each at least
## TALL_MIN_TILES big, TALL_MIN_GAP tiles apart, so they stand alone and the streets stay
## in view (user, 2026-12-10). Their storeys: TALL_STOREYS[0]..[1].
const LADDER_STOREYS := 4
const TALL_STOREYS := [4, 5]
const TALL_SHARE := 0.08
const TALL_MIN_TILES := 6
const TALL_MIN_GAP := 12.0
## Ladder truck at a job (scripts/units/ladder_truck.gd has the full geometry): its four outrigger
## pads reach this far across, centred on the truck (5.0 m between the outer pad edges), so a
## parking place needs this much free width; the legs stand 5.2 m apart along the truck.
const LADDER_OUTRIGGER_WIDTH := 3.0
const LADDER_OUTRIGGER_LENGTH := 3.5
## Speed of the ladder truck's setup, one multiplier for all of it: the legs going out and in, the crew
## walking between cab and basket, and every ladder and basket move (turn, lift, extend, rails, flap).
## 1.0 = normal, 2.0 = twice as fast, 0.5 = half as fast; must be above 0. Hose, deck gun, driving and
## carrying a rescued person to the kerb keep their own pace.
const LADDER_SETUP_SPEED := 2.0
## Real-scale size of every vehicle, [length, width, height] in game units
## (1 u = 1.67 real m; people and lanes already match this scale). Keyed by the player's
## vehicle type (VEHICLE_INFO id) or, for the others, by their model name.
const VEHICLE_SIZE := {
	"engine": [5.1, 1.5, 1.9],       # HLF 20: 8.5 x 2.5 x 3.2 m
	"engine_gtlf": [6.3, 1.5, 2.0],  # GTLF: 10.5 x 2.55 x 3.4 m
	"engine_lf8": [4.5, 1.5, 1.88],  # LF 8/6: 7.5 x 2.5 x 3.0 m, 3.12 m to the top of its beacons
	"engine_lf16": [4.2, 1.45, 1.83], # LF 16-TS: 7.0 x 2.4 x 2.8 m, 3.04 m to the top of its beacon
	"engine_horse": [4.15, 1.1, 1.47], # horses, carriage and rear steps: 6.9 x 1.8 x 2.5 m to the crew's helmets
	"carrier": [3.3, 1.2, 1.6],      # MTW: 5.5 x 2.0 x 2.6 m
	"carrier_4x4": [3.3, 1.26, 1.68],  # MTW 4x4: 5.5 x 2.1 x 2.8 m
	"carrier_mzf": [3.12, 1.2, 1.38],  # MZF: 5.2 x 2.0 x 2.3 m
	"carrier_mtf": [3.48, 1.26, 1.63], # MTF: 5.8 x 2.1 x 2.6 m, 2.71 m to the top of its beacon
	"ladder": [6.3, 1.5, 2.04],      # DLK: 10.5 x 2.5 x 3.4 m, ladder folded
	"ambulance": [4.0, 1.4, 1.7],
	"tow_truck": [4.0, 1.4, 1.7],
	"car_sedan": [2.8, 1.1, 0.9],
	"car_hatch": [2.4, 1.05, 0.9],
}
## How each vehicle model was stretched from its base drawing to VEHICLE_SIZE
## [sx, sy, sz, dz]: a base-size point p sits at (p.x * sx, p.y * sy, p.z * sz + dz).
## Printed by tools/blender/make_units_kit.py (VEHICLE_STRETCH lines) when it builds the kit;
## kept here so code can place things on a vehicle (beacons, deck gun, doors) in base
## coordinates. The city tests check the kit meshes against VEHICLE_SIZE.
const VEHICLE_STRETCH := {
	"engine": [1.2931, 1.5702, 2.3025, 1.4446],
	"engine_gtlf": [1.5000, 1.8040, 3.0611, 1.8193],  # a fit, not a stretch: see GT_FIT in the script
	"engine_lf8": [1.3200, 1.6750, 1.8282, 1.5805],  # a fit, not a stretch: see LF8_FIT in the script
	"engine_lf16": [0.2500, 1.5850, 1.5899, 1.4799],  # a fit, not a stretch: see LF16_FIT in the script
	"engine_horse": [1.0, 1.0, 1.0, 0.0],  # drawn in place
	"carrier": [1.0345, 1.2719, 1.5493, 0.6768],
	# The other carriers are drawn at real size: fits onto their own light bar and rear axle
	# (carrier_fit in the script), like engine_gtlf.
	"carrier_4x4": [0.9706, 1.2724, 1.8661, 0.5930],
	"carrier_mzf": [0.7941, 1.1328, 1.1575, 0.8524],
	"carrier_mtf": [0.3529, 1.2414, 1.9606, 0.6544],
	"ladder": [1.5000, 1.5564, 3.0400, 1.8316],  # fit onto its blue light bar (engine lamp boxes) and the middle of its tandem axle
	"ambulance": [1.2500, 1.3281, 1.8779, 1.0218],
	"tow_truck": [1.3208, 1.4407, 1.8605, 1.0035],
	"car_sedan": [1.2222, 1.2676, 1.5054, 0.4500],
	"car_hatch": [1.1667, 1.2676, 1.5385, 0.2500],
}
## A name that floats over a vehicle while it is out on the map (never in a menu, tree or picker text:
## the 1990s engine's name is a find, not a feature).
const VEHICLE_NICKNAME := {
	"engine_lf8": "Wilhelm",
}
## Where the deck gun's stream leaves the nozzle of a model that is drawn at real size
## (its own point in model space, not a base-drawing point; GT_DECK_GUN_TIP in the script).
const VEHICLE_DECK_GUN_TIP := {
	"engine_gtlf": Vector3(0.0, 1.942, 2.74),
}
## A vehicle's reference point (its node) sits on the centre of the tile it holds; its
## nose is VEHICLE_NOSE ahead of that and the body runs back from there. The tail may
## hang TAIL_SLACK into a tile without holding it.
const VEHICLE_NOSE := 0.95
const TAIL_SLACK := 0.25
## Rear axle of each vehicle model in its base drawing (z, tools/blender/make_units_kit.py;
## the middle of the pair on a tandem axle). In a turn the body pivots about it: see
## rear_axle() and mobile_unit.gd _steer_model.
const VEHICLE_REAR_AXLE := {
	"engine": 0.585, "engine_gtlf": 0.585, "engine_lf8": 0.585, "engine_lf16": 0.585, "engine_horse": 2.18,
	"carrier": 0.62, "carrier_4x4": 0.62, "carrier_mzf": 0.62, "carrier_mtf": 0.62, "ladder": 0.585,
	"ambulance": 0.62, "tow_truck": 0.585,
	"car_sedan": 0.63, "car_hatch": 0.48,
}
## Station bays (rebuilt at real scale): inside depth and the clear height under the
## door. Every vehicle must fit with BAY_MARGIN to spare at each end, and a vehicle up
## to 3.5 m high (2.1 u) must pass under the door (user, 2026-12-10).
const BAY_DEPTH := 7.5
const BAY_CLEAR_HEIGHT := 2.4
const BAY_MAX_VEHICLE_HEIGHT := 2.1
const BAY_MARGIN := 0.3
## Bay building (tools/blender/make_units_kit.py builds the same numbers): the shut door
## stands BAY_DOOR_INSET inside the lot's front edge, the back wall's inner face
## BAY_BACK_INSET inside its back edge; the door opening is BAY_DOOR_TOP high and
## BAY_DOOR_WIDTH wide (a bay is one tile wide). A rolled-up door keeps BAY_CLEAR_HEIGHT
## free under it.
const BAY_DOOR_INSET := 0.25
const BAY_BACK_INSET := 0.12
const BAY_DOOR_TOP := 2.55
const BAY_DOOR_WIDTH := 1.8
## The hospital (same bay measures, two ward storeys of 1.8 u over the ground floor): roof height
## (tools/blender/make_units_kit.py builds the same number). The helipad sits on it.
const HOSPITAL_TOP := 6.7
## Centre of the helipad on that roof, x and z from the hospital's centre (the front half; the
## lift house covers the other half).
const HOSPITAL_PAD := Vector2(0.0, -2.0)


## Size [length, width, height] of vehicle `id` (VEHICLE_SIZE key); [0, 0, 0] if unknown
## (people on foot).
static func vehicle_size(id: String) -> Array:
	return VEHICLE_SIZE.get(id, [0.0, 0.0, 0.0])


## The number key that selects the vehicle in bay `k` (0-based), as it stands on the bay's card:
## "1" to "9", "0" for the tenth; "" for no bay and for bays without a key.
static func bay_key(k: int) -> String:
	return str((k + 1) % 10) if k >= 0 and k < BAY_KEYS else ""


## Age of vehicle type `id` (VEHICLE_ERA): "modern", "1990s" or "oldtimer".
static func vehicle_era(id: String) -> String:
	return VEHICLE_ERA.get(id, "modern")


## The siren loop of vehicle type `id` (by its age).
static func vehicle_siren(id: String) -> String:
	return ERA_SIREN[vehicle_era(id)]

## Base-drawing point p of vehicle `id` (VEHICLE_STRETCH key) in its real-scale model.
static func vehicle_point(id: String, p: Vector3) -> Vector3:
	var s: Array = VEHICLE_STRETCH.get(id, [1.0, 1.0, 1.0, 0.0])
	return Vector3(p.x * s[0], p.y * s[1], p.z * s[2] + s[3])


## Deck gun nozzle of vehicle `id` in its model space: its own point when the model has one,
## otherwise the base-drawing point `base_tip` stretched like the vehicle.
static func deck_gun_tip(id: String, base_tip: Vector3) -> Vector3:
	return VEHICLE_DECK_GUN_TIP.get(id, vehicle_point(id, base_tip))


## How far behind its reference point (the node) vehicle `id` has its rear axle, in game
## units (0 for anything without one).
static func rear_axle(id: String) -> float:
	if not VEHICLE_REAR_AXLE.has(id):
		return 0.0
	return maxf(0.0, vehicle_point(id, Vector3(0.0, 0.0, VEHICLE_REAR_AXLE[id])).z)


## The hook at the end of the tow truck's boom (tow_truck in tools/blender/make_units_kit.py): the
## car it tows pivots about it.
static func tow_hook() -> Vector3:
	return vehicle_point("tow_truck", Vector3(0.0, 0.53, 1.05))


## How far a wrecked car `id` is tilted on the boom (radians).
static func tow_pitch(id: String) -> float:
	return asin(TOW_LIFT / (rear_axle(id) + VEHICLE_NOSE))


## Where a wrecked car `id` hangs on the tow truck, in the frame of the truck's body: behind the tail,
## its nose up at the boom's hook, its rear wheels still on the road. Swung round the hook by `turn`
## (radians) it hangs further back, so that the corner of its nose stays clear of the tail.
static func tow_place(id: String, turn := 0.0) -> Transform3D:
	var pitch := tow_pitch(id)
	var tail: float = vehicle_size("tow_truck")[0] - VEHICLE_NOSE
	var wide: float = vehicle_size(id)[1] * 0.5
	var nose := (tail + TOW_GAP - tow_hook().z + wide * sin(absf(turn))) / cos(turn)
	var round_hook := Basis(Vector3.UP, turn)
	return Transform3D(round_hook * Basis(Vector3.RIGHT, pitch), Vector3(0.0, 0.0, tow_hook().z)
		+ round_hook * Vector3(0.0, rear_axle(id) * sin(pitch), nose + VEHICLE_NOSE * cos(pitch)))


## How far behind the hook the rear axle of a towed car `id` rolls (u).
static func tow_axle(id: String) -> float:
	return vehicle_size("tow_truck")[0] - VEHICLE_NOSE + TOW_GAP - tow_hook().z \
		+ (VEHICLE_NOSE + rear_axle(id)) * cos(tow_pitch(id))


## Tiles behind its own tile that a vehicle of length `len` (u) also holds.
static func trail_tiles(len: float) -> int:
	if len <= 0.0:
		return 0
	return maxi(0, ceili((len - VEHICLE_NOSE - TILE_M * 0.5 - TAIL_SLACK) / TILE_M - 0.001))


## Vehicle `id` fits in a station bay: long enough inside and low enough for the door.
static func fits_bay(id: String) -> bool:
	var s := vehicle_size(id)
	return s[0] + 2.0 * BAY_MARGIN <= BAY_DEPTH and s[2] <= BAY_MAX_VEHICLE_HEIGHT \
		and BAY_MAX_VEHICLE_HEIGHT < BAY_CLEAR_HEIGHT


## "engine", "carrier" or "ladder" for vehicle type t ("" for none or unknown).
static func vehicle_kind(t: String) -> String:
	return str(VEHICLE_INFO[t].kind) if VEHICLE_INFO.has(t) else ""


## What vehicle type t can do (KIND_JOBS ids).
static func vehicle_jobs(t: String) -> Array:
	return KIND_JOBS[vehicle_kind(t)] if VEHICLE_INFO.has(t) else []


## Stat `key` of vehicle type t (fallback: today's engine's, then def).
static func vstat(t: String, key: String, def: Variant = null) -> Variant:
	if VEHICLE_INFO.has(t) and VEHICLE_INFO[t].has(key):
		return VEHICLE_INFO[t][key]
	return VEHICLE_INFO.engine.get(key, def)
const VEHICLE_RESALE := 0.5
const START_VEHICLES := ["engine", "carrier"]
## Roller doors: seconds to roll fully up (or down), and how long they stay up after
## the last vehicle went through.
const DOOR_TIME := 1.2
## A parked vehicle's body stands this far forward of its parking tile's centre (the
## second tile from the door, fire_grid.bay_tiles): nose BAY_MARGIN + 0.15 behind the shut
## door, so it shows through an open one; even the longest vehicle's tail stays clear of
## the back wall (station_tests checks every vehicle).
const BAY_PULL_FORWARD := 1.35
const DOOR_HOLD := 1.5
## Seconds to swing round on the apron before backing into the bay.
const BACK_IN_TURN_TIME := 0.6

## Hose crews and engines spray a continuous stream: power is applied per second.
## Fire engine crews: the attack crew's hand line runs this many tiles from the engine.
const ATTACK_HOSE_REACH := 5
const HANDLINE_RANGE := 3.5
const HANDLINE_FLOW := 0.2   # heat knocked down per second (a fully burning tile takes ~5s)
const ENGINE_RANGE := 5.5  # deck gun: reaches further than a hand line
## Deck gun turret: how fast it swivels (degrees a second), how close to the target it must
## point before it sprays (degrees), and its barrel tilt (degrees, up from the drawn barrel)
## for the nearest and the furthest target in reach.
const DECK_GUN_TURN_RATE := 150.0
const DECK_GUN_AIMED := 8.0
const DECK_GUN_TILT := Vector2(-6.0, 10.0)
## An incident counts as "near" a tile within this many tiles (deck gun + hose reach):
## engines run with beacons on only toward one, and stand down once none is left.
const INCIDENT_RADIUS := 8
const INCIDENT_CLEAR_TIME := 4.0  # seconds with nothing burning nearby before the crews pack up
const ENGINE_FLOW := 0.25
## Onboard tank, in seconds of deck-gun spray. Refills at a source / while hooked up.
const ENGINE_TANK := 20.0
const ENGINE_REFILL_RATE := 4.0  # tank seconds gained per second at a source (empty to full in 5s)
## Seconds between target re-checks while a stream is locked on a tile.
const RETARGET_TIME := 0.25

## Water supply. Every hose crew and engine needs a supply line before it can spray.
## Sources: hydrants, ponds, lakes, a hooked-up engine, or an already charged hose line.
enum Src { HYDRANT, POND, LAKE }
const SRC_NAMES := ["water_source.hydrant", "water_source.pond", "water_source.lake"]
const HOSE_REACH := 8            # max supply-line length in tiles (walked around buildings)
const HOSE_LAY_SPEED := 0.8      # tiles per second while walking and paying out hose (below CREW_WALK_SPEED)
const HOSE_CHARGE_TIME := 1.5    # seconds to charge a freshly laid line
## Practice yard (practice_yard.gd): now and then a crew drills while its vehicle is home.
## The drill meter fills in DRILL_TIME seconds of drilling and empties in DRILL_FADE with
## all vehicles out; full, hoses are laid and charged DRILL_BONUS faster.
const DRILL_TIME := 90.0       # seconds of drilling to fill the meter
const DRILL_FADE := 240.0
const DRILL_BONUS := 0.25
const DRILL_GAP_MIN := 45.0     # a bay's team rests this long between drills (by day)
const DRILL_GAP_MAX := 150.0
const DRILL_SECS_MIN := 20.0    # one drill lasts this long
const DRILL_SECS_MAX := 40.0
## Lines a source can feed at once.
const OUTLETS_HYDRANT := 2
const OUTLETS_POND := 2
const OUTLETS_LAKE := 2           # per lake tile: a whole lake feeds many lines
const OUTLETS_ENGINE := 3
const OUTLETS_LINE := 2          # wye taps on a charged crew line

const CREW_PACK_TIME := 1.0
const CREW_DEPLOY_TIME := 1.0
## Crews on foot walk briskly, well above a pedestrian (PED_SPEED) but never running: tiles per second.
const CREW_WALK_SPEED := 1.1
## A crew looks this many tiles round for work by itself: someone to rescue or a spot to spray
## from, when its role was just switched, and a hand line whose fire is out.
const CREW_JOB_NEAR := 6
const CREW_ADJUST_TILES := 2     # the same for a hand line on a spot the player picked and has not sprayed from yet
const CREW_SEEK_TIME := 3.0      # seconds a hand line stands idle before it looks for a better spot
const STRETCHER_PACE := 0.8  # a rescue crew carrying a stretcher goes at this share of CREW_WALK_SPEED
## Rescued victims lie along the kerb at least VICTIM_KERB_SPACING metres apart (about a
## body length); a full stretch of sidewalk sends the next one up to VICTIM_KERB_REACH tiles
## along the same kerb (main.kerb_place).
const VICTIM_KERB_SPACING := 1.8
const VICTIM_KERB_REACH := 3
## Seconds a rescue crew searches a building for its victim before carrying them out.
const RESCUE_SEARCH_TIME := 3.5
## Minimum gap between alarms, so a deferred backlog doesn't land all at once.
const MIN_EVENT_GAP := 30.0
## Breathing room: once a call is over, the next alarm comes no sooner than this many
## seconds later (a random pick in the range; incident_director.run_schedule).
const CALL_PAUSE_MIN := 35.0
const CALL_PAUSE_MAX := 55.0
## The first alarm of a shift comes no sooner than this many seconds in: time to look at the town
## and the station. The practice guide, the tutorial and the menu city stage their own openings.
const FIRST_CALL_WAIT := 8.0
## A flare-up relights only a spot put out at most this long ago (s); with none, a fresh
## outbreak starts in a building that has not burned yet.
const FLAREUP_WINDOW := 90.0

const MONEY_TRICKLE := 2.0
const MONEY_EXTINGUISH := 15
const MONEY_ESCAPE := 50
const MONEY_RESCUE := 120

## Time of day, picked in the main menu. t: daylight time (see daylight.gd KEYS);
## fixed: stays there all mission, otherwise the light moves on with mission time.
const TIME_OF_DAY := [
	{"name": "time_of_day.day", "t": 0.0, "fixed": true},
	{"name": "time_of_day.sunset", "t": 205.0, "fixed": true},
	{"name": "time_of_day.night", "t": 300.0, "fixed": true},
	{"name": "time_of_day.day_to_night", "t": 0.0, "fixed": false},
]

## 24 h clock. Daylight time (daylight.gd KEYS) -> hour of day, piecewise linear:
## the "Day" light is early afternoon, sunset about 20:30, full dark from 22:00.
## Past the last key the clock runs on at CLOCK_RATE_LATE hours per second.
const CLOCK_KEYS := [[0.0, 13.0], [120.0, 17.5], [205.0, 20.5], [260.0, 22.0], [300.0, 25.5]]
const CLOCK_RATE_LATE := 1.0 / 60.0
## With a fixed light the clock still creeps on (1 game minute per 10 s).
const CLOCK_RATE_FIXED := 1.0 / 600.0
## How busy the streets are by hour (0..1): rush hours 7-9 and 16-19, empty 1-5.
const TRAFFIC_CURVE := [0.15, 0.08, 0.05, 0.04, 0.05, 0.12, 0.35, 0.8, 1.0, 0.75, 0.55, 0.55,
	0.65, 0.6, 0.55, 0.65, 0.85, 1.0, 0.9, 0.65, 0.45, 0.35, 0.28, 0.2]
const PEDESTRIAN_CURVE := [0.08, 0.04, 0.02, 0.02, 0.03, 0.08, 0.25, 0.6, 0.8, 0.6, 0.6, 0.7,
	0.9, 0.85, 0.7, 0.75, 0.85, 1.0, 0.9, 0.7, 0.5, 0.35, 0.22, 0.14]

const TILE_M := 2.0  # tile size in metres (main.TILE)
## Ambient cars (traffic.gd): at most MAX_CARS at the busiest hour (D.TRAFFIC_CURVE).
const MAX_CARS := 22
## EMS helicopter (ambient): one every HELI_GAP_MIN..MAX game seconds, waits on the
## hospital pad HELI_WAIT_MIN..MAX s; cruise height (m), speed and climb rate (m/s).
const HELI_GAP_MIN := 120.0
const HELI_GAP_MAX := 300.0
const HELI_WAIT_MIN := 20.0
const HELI_WAIT_MAX := 30.0
const HELI_ALTITUDE := 14.0
const HELI_SPEED := 9.0
const HELI_CLIMB := 2.2
## Traffic lights at this many central crossroads; one cycle (s) and the all-red gap per half.
const SIGNAL_JUNCTIONS := 6
const SIGNAL_CYCLE := 14.0
const SIGNAL_ALL_RED := 1.0
## No car drives onto a lit zebra with less green than this left (it would be stuck on the
## zebra at red, in the walkers' way).
const SIGNAL_AMBER := 1.0
## Walkers at a lit zebra start across only while its cars have red, and not in the last
## PED_CLEAR s before they get green (time to get over).
const PED_CLEAR := 3.0
## Other junctions (signals.gd): a stop sign holds every car at the line this long; a
## give-way side road waits for a gap; a quiet corner is driven through slowly. No car
## waits longer than JUNCTION_MAX_WAIT for a gap (it edges in; the tile checks still hold).
const STOP_WAIT := 0.8
const JUNCTION_MAX_WAIT := 5.0
const QUIET_SLOW := 0.65
## Every fire service vehicle and the ambulance drive clearly faster than the cars (at least
## EMERGENCY_PACE times CAR_SPEED, the slowest type included; city_tests checks it).
const CAR_SPEED := 2.0          # tiles per second
const EMERGENCY_PACE := 1.25
const CAR_SPAWN_GAP := 0.7      # seconds between new cars while below the target
const CAR_GIVE_UP := 12.0       # stuck this long: the car parks up (or tries another way)
const CAR_YIELD_DIST := 3       # pull over for beacons this many tiles away
const CAR_YIELD_HOLD := 1.2     # wait this long after they have passed
const CAR_KERB_SHIFT := 0.9     # metres onto the kerb when pulled over or parked
const CAR_PARK_SHIFT := 0.7     # metres toward the kerb when parked (two wheels on the kerb)
const VEHICLE_TURN_RATE := 5.0  # rad/s: how fast a vehicle's body swings round to its heading
const STEER_FOLLOW_RATE := 8.0  # rad/s: the most a steering body's yaw may change (a tight corner needs about 6); a jump in the rear-axle track is spread over frames
const TURN_ROUND := 1.0          # tiles: the front axle starts curving this far before a corner's tile centre and ends this far after (less between two close corners)
const TURN_ROUND_JUNCTION := 0.5  # tiles: the same where the corner's inside is road too (turning inside a junction)
const SPIN_SHIFT_SPEED := 6.0   # u/s: how fast the body slides back onto the node when a turn on the spot is cut short by driving off
const STEER_MAX_LAG := 2.0      # rad: the body further than this off the heading (a U-turn) swings round instead of steering
const PASS_CLEARANCE := 0.4     # metres kept between a fire service vehicle and a car at the kerb
const PASS_SHIFT_MAX := 1.0     # it swings out at most this far (toward the centre line; real scale: a 2.5 m engine straddles it)
const FIRE_PARK_SHIFT := 0.6    # toward the kerb when a fire service vehicle parks on a road (mobile_unit.park_shift)
const PARK_AWAY_RADIUS := 3      # tiles: incidents this near a parked fire service vehicle pick its kerb (the far one)
const CAR_PASS_SHIFT := 0.5     # toward the centre line when passing a parked car (real widths: 1.1 u cars, 0.7 u onto the kerb)
const MAX_PARKED := 16         # cars standing at the kerb at most (more go into garages)
const MIN_PARKED_SHARE := 0.4  # parked cars only pull away while more than this share of MAX_PARKED stay
## Render layer of the building names: left out by the main menu camera and with the names setting off.
const NAME_LAYER := 1 << 19
## Render layer of everything else written or pinned over the map (texts on units and people, status and task
## pictures, incident badges): only the main menu camera leaves it out.
const LABEL_LAYER := 1 << 18
const CAR_GLIDE_PACE := 0.45    # speed factor easing in / out of garages and over the map edge
const MAX_LIT_CARS := 10        # cars with headlight beams at once (2 spot lights each)
const CAR_LIGHT_MARGIN := 0.15  # beams on this far (fraction of screen width) outside the view
## Sidewalks: a 1 m paved strip along every road, on the block side.
const SIDEWALK_W := 1.0
## Double taps, in seconds: on a bottom-bar vehicle card (moves the camera to the vehicle) and on a
## skill tree node (unlocks it).
const DOUBLE_TAP_TIME := 0.4
## Pedestrians: at most this many at the busiest hour; walking speed (tiles per second).
const MAX_PEDESTRIANS := 40
const PED_SPEED := 0.65
const PED_RUN_SPEED := 1.6
## They avoid tiles this close to fire (Chebyshev tiles) and hurry away from it.
const PED_FIRE_AVOID := 1
const PED_FIRE_FLEE := 3
## Onlookers: a share of walkers whose walk passes a fire stop ONLOOK_MIN..ONLOOK_MAX
## tiles from it (outside the flee radius), face it, some filming on a phone, for up
## to ONLOOK_TIME s or until it goes out (or comes closer: then they run).
const ONLOOK_SHARE := 0.6
const ONLOOK_PHONE := 0.45
const ONLOOK_MIN := 4
const ONLOOK_MAX := 5
const ONLOOK_TIME := 45.0

## One fire light per cluster of up to FIRE_LIGHT_TILES burning tiles; its range and
## energy follow the summed heat, capped at FIRE_LIGHT_HEAT_CAP (1 = one tile ablaze).
const FIRE_LIGHT_TILES := 3
const FIRE_LIGHT_HEAT_CAP := 1.8

const DIFFICULTY := [
	# name: translation key (locale/*.po); best: fixed id in the best-score save keys.
	# max_sites: buildings allowed to burn at once (new alarms wait until one is out).
	# max_tiles: hard cap on burning tiles; spread stalls at the cap.
	# bays_per_site: every this many bays past the first two allow one more incident at once
	#   (fire sites + crashes); 0 = never (Easy stays one thing at a time, however big the station).
	# tiles_per_bay: each bay past the first two allows this many more burning tiles.
	# Optional (missing or 0 = no limit; Hard has none):
	# max_sites_cap / max_tiles_cap: ceilings on the two caps above, however big the station.
	# par_scale: times the PAR_TIMES seconds each call adds to the clock star's target (Easy takes
	#   its calls one at a time, so it gets the most).
	# extra_site_vehicles / extra_site_ready: more than one incident at once only while the
	#   station owns at least extra_site_vehicles vehicles (bays with one) AND at least
	#   extra_site_ready of them stand ready in their bay (not out at the first incident).
	{"name": "difficulty.easy", "best": "Easy", "spread": 0.6, "max_victims_lost": 5, "max_buildings_lost": 3, "max_sites": 1, "max_tiles": 10,
		"bays_per_site": 0, "tiles_per_bay": 0, "par_scale": 1.25},
	{"name": "common.normal", "best": "Normal", "spread": 0.85, "max_victims_lost": 3, "max_buildings_lost": 2, "max_sites": 2, "max_tiles": 14,
		"bays_per_site": 0, "tiles_per_bay": 4, "max_sites_cap": 2, "max_tiles_cap": 22,
		"extra_site_vehicles": 3, "extra_site_ready": 1, "par_scale": 1.0},
	{"name": "difficulty.hard", "best": "Hard", "spread": 1.0, "max_victims_lost": 2, "max_buildings_lost": 2, "max_sites": 3, "max_tiles": 18,
		"bays_per_site": 1, "tiles_per_bay": 5, "par_scale": 0.9},
]

## Mission timeline (game seconds). Finite, so "all fires out" can end the mission.
const SCHEDULE := [
	{"t": 0.0, "kind": "outbreak", "mobile": 2, "trapped": 0},
	{"t": 45.0, "kind": "outbreak", "mobile": 1, "trapped": 1},
	{"t": 75.0, "kind": "accident", "trapped": 1, "fire": false},
	{"t": 100.0, "kind": "flareup"},
	{"t": 115.0, "kind": "cat"},  # only with Incidents node 1 (main.gd drops it otherwise)
	{"t": 130.0, "kind": "outbreak", "mobile": 0, "trapped": 1},
	{"t": 142.0, "kind": "bin"},  # only with Incidents node 2 (main.gd drops it otherwise)
	{"t": 155.0, "kind": "accident", "trapped": 2, "fire": true},
	{"t": 165.0, "kind": "fallen"},  # only with Incidents node 3 (main.gd drops it otherwise)
	{"t": 175.0, "kind": "flareup"},
	{"t": 188.0, "kind": "grass"},  # only with Incidents node 4 (main.gd drops it otherwise)
	{"t": 212.0, "kind": "gas"},  # only with Incidents node 5 (main.gd drops it otherwise)
	{"t": 218.0, "kind": "flood"},  # only with Incidents node 9 (main.gd drops it otherwise)
	{"t": 200.0, "kind": "outbreak", "mobile": 1, "trapped": 1},
	{"t": 225.0, "kind": "car_fire"},
	{"t": 238.0, "kind": "storm"},  # only with Incidents node 10 (main.gd drops it otherwise)
	{"t": 250.0, "kind": "flareup"},
]

## Endless mode: after SCHEDULE, alarms keep coming. Every ENDLESS_FLAREUP_EVERY-th
## is a flare-up, the rest outbreaks; the gap between alarms shrinks by
## ENDLESS_GAP_STEP per alarm down to ENDLESS_MIN_GAP, and outbreaks bring more
## victims as the shift goes on. Only losses (or ending the shift) stop it.
const ENDLESS_START_GAP := 55.0
const ENDLESS_GAP_STEP := 1.5
const ENDLESS_MIN_GAP := 28.0
const ENDLESS_FLAREUP_EVERY := 3
const ENDLESS_ACCIDENT_EVERY := 4   # (unless it is a flare-up's turn)
const ENDLESS_CAR_FIRE_EVERY := 5   # a parked car on fire (unless a flare-up's or crash's turn)
const ENDLESS_MAX_MOBILE := 3
const ENDLESS_MAX_TRAPPED := 2
## Endless score: per minute survived and per alarm answered (no victory bonus).
const SCORE_PER_MINUTE := 60
const SCORE_PER_ALARM := 100

## Stars (career.gd). A normal shift earns one star per goal met:
## heart = nobody lost, house = no building lost, clock = won under par time, shift = the
## shift ended (a failed one too). Endless: one star per block on shift, +1 if nobody and
## no house was lost in that block, at most ENDLESS_STAR_CAP per shift.
## A whole number for the screen, thousands split by points: 26804 -> "26.804".
static func num(n: int) -> String:
	var digits := str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "." + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return ("-" if n < 0 else "") + digits + out


const STAR_GOALS := ["heart", "house", "clock", "shift"]
## Clock star: the shift is won within main.par_time, which grows while the shift runs: by the time
## that passes with nothing going on (the wait for the first call, the pauses between calls;
## main._tick_mission), and by PAR_TIMES for each call as it starts, times the difficulty's par_scale
## (incident_director.add_par). Seconds from the alarm until the call is over: about the upper
## quartile of simulated calls with two engines and a carrier that set off 6 s after the alarm. "trapped" comes on top for each
## person trapped in a house or a crashed car.
const PAR_TIMES := {
	"outbreak": 45.0, "flareup": 40.0, "roof": 40.0, "car_fire": 70.0, "bin": 40.0, "grass": 45.0,
	"barn": 65.0, "field": 65.0,
	"accident": 85.0, "trapped": 10.0, "cat": 40.0, "fallen": 85.0, "gas": 45.0, "flood": 65.0,
}
## A storm adds the time it lasts, unscaled. Its calls run while it lasts, so they add only this share
## of their own time (storm.gd).
const PAR_STORM_SHARE := 0.25
## A call further than PAR_DRIVE tiles from the station adds the time an engine drives the rest.
const PAR_DRIVE := 40
const ENDLESS_STAR_BLOCK := 300.0
const ENDLESS_STAR_CAP := 8
## The big bar: lifetime stars unlock these. Bays and districts stay locked until their
## mark is reached (station_manager.gd).
## Unlock card (shift_done.gd / unlock_card.gd): "for" says what it is for (with the
## picture `use`), "where" where to get it (shop: a price in D.BAY_COSTS / on the New card),
## "soon": not in the game yet, the card says so.
const BAR_MARKS := [
	{"stars": 5, "id": "bay_3", "icon": "bay", "name": "unlock.bay_3.name", "use": "engine",
		"for": "unlock.bay.desc", "where": "bay", "bay": 2},
	{"stars": 10, "id": "engine_models", "icon": "engine", "name": "unlock.engine_models.name", "use": "engine_gtlf",
		"for": "unlock.engine_models.desc", "where": "vehicles"},
	{"stars": 16, "id": "ladder", "icon": "ladder", "name": "unlock.ladder.name", "use": "reach",
		"for": "unlock.ladder.desc", "where": "vehicles"},
	{"stars": 22, "id": "bay_4", "icon": "bay", "name": "unlock.bay_4.name", "use": "engine",
		"for": "unlock.bay.desc", "where": "bay", "bay": 3},
	{"stars": 28, "id": "maple", "icon": "map", "name": "district.maple", "use": "new",
		"for": "unlock.maple.desc", "where": "district"},
	{"stars": 35, "id": "carrier_models", "icon": "carrier", "name": "unlock.carrier_models.name", "use": "carrier_4x4",
		"for": "unlock.carrier_models.desc", "where": "vehicles"},
	{"stars": 42, "id": "bay_5", "icon": "bay", "name": "unlock.bay_5.name", "use": "engine",
		"for": "unlock.bay.desc", "where": "bay", "bay": 4},
	{"stars": 55, "id": "random", "icon": "dice", "name": "district.random", "use": "new",
		"for": "unlock.random.desc", "where": "district"},
	{"stars": 70, "id": "horse", "icon": "engine_horse", "name": "unlock.horse.name", "use": "hand_pump",
		"for": "unlock.horse.desc", "where": "vehicles"},
]
## Skill trees: spend stars, left to right, each node needs the one
## before it. "ready": false = not in the game yet (its step is still to come): shown with
## "Soon!" and can't be bought.
const TREE_COSTS := [1, 1, 2, 2, 2, 3, 3, 3, 4, 4]
## Station styles (Decoration node 2 "paint"): the models each style builds
## the station from. door: "roller" (slides up) or "barn" (two wings on hinges). alarm: the sound of a new call.
const STATION_STYLES := {
	"today": {"name": "common.todays", "alarm": "alarm_gong", "bay": "station_bay", "office": "station_office", "tower": "station_tower", "door": "roller",
		"wall": "bay_wall", "column": "bay_column"},
	"old_brick": {"name": "station_style.old_brick", "alarm": "alarm_bell", "bay": "station_bay_old", "office": "station_office_old", "tower": "station_tower_old", "door": "barn", "wing": "barn_wing",
		"wall": "bay_wall_old", "column": "bay_column_old"},
	# No hose tower: the bell sits in a roof house; the flag has its own pole in the yard
	# (flag_at: from the middle of the first two bays, z towards the later bays).
	"village": {"name": "station_style.village", "alarm": "alarm_bell", "bay": "station_bay_village", "office": "station_office_village", "tower": "", "door": "barn", "wing": "barn_wing_red",
		"wall": "bay_wall_village", "column": "bay_column_village",
		"flag_at": Vector3(4.85, 0, 0.0)},
	# Glass doors roll up like today's (door_model); the flag on a tall pole by the doors;
	# sign: letters on the office's red roof edge.
	"modern": {"name": "station_style.modern", "alarm": "alarm_gong", "bay": "station_bay_modern", "office": "station_office_modern", "tower": "station_tower_modern",
		"door": "roller", "door_model": "glass_door", "wall": "bay_wall_modern", "column": "bay_column_modern",
		"flag_at": Vector3(5.3, 0, 0.0), "sign": "world.sign.fire_station"},
}

## Uniforms (Decoration node "uniforms"): every crew's jacket and
## trousers (suit), reflective bands (stripe) and helmet, rescuers too (the icon over a
## crew shows its agent). Black + yellow until the node is bought. In picker order.
const UNIFORMS := {
	"black": {"name": "uniform.black", "suit": Color(0.16, 0.16, 0.19), "stripe": Color(1.0, 0.82, 0.2), "helmet": Color(1.0, 0.82, 0.23)},
	"beige": {"name": "uniform.beige", "suit": Color(0.72, 0.58, 0.3), "stripe": Color(0.85, 0.9, 0.55), "helmet": Color(0.88, 0.15, 0.11)},
	"red": {"name": "uniform.red", "suit": Color(0.72, 0.1, 0.07), "stripe": Color(0.95, 0.95, 0.9), "helmet": Color(0.97, 0.96, 0.93)},
	"navy": {"name": "uniform.navy", "suit": Color(0.13, 0.19, 0.38), "stripe": Color(0.82, 0.85, 0.9), "helmet": Color(0.88, 0.15, 0.11)},
}

## Crew training (Crew tree): node id -> how much better that stat gets
## (career.mult: speeds and amounts are multiplied by it, times divided by it).
const TRAINING := {"walk": 1.15, "hookup": 1.0 / 0.7, "tank": 1.3, "cutting": 1.0 / 0.75,
	"stretcher": 1.2, "pump": 1.2, "turnout": 1.0 / 0.6, "driving": 1.1}
const TRAINING_HOSE_TILES := 2  # Longer hose: supply lines reach this much further
const VETERAN_MULT := 1.05      # Veteran crews: every trained stat a bit better again
const TREES := [
	{"id": "incidents", "name": "tree.incidents.name", "color": Color(0.77, 0.12, 0.09), "icon": "tree_incidents", "nodes": [
		{"id": "cat", "icon": "t_cat", "name": "tree.cat.name", "desc": "tree.cat.desc", "ready": true},
		{"id": "bin", "icon": "t_bin", "name": "tree.bin.name", "desc": "tree.bin.desc", "ready": true},
		{"id": "fallen", "icon": "t_fallen", "name": "tree.fallen.name", "desc": "tree.fallen.desc", "ready": true},
		{"id": "grass", "icon": "t_grass", "name": "tree.grass.name", "desc": "tree.grass.desc", "ready": true},
		{"id": "gas", "icon": "t_gas", "name": "tree.gas.name", "desc": "tree.gas.desc", "ready": true},
		{"id": "electric", "icon": "fire_electric", "name": "tree.electric.name", "desc": "tree.electric.desc", "ready": true},
		{"id": "car_fire", "icon": "car_fire", "name": "tree.car_fire.name", "desc": "tree.car_fire.desc", "ready": true},
		{"id": "fuel_leak", "icon": "crash", "name": "tree.fuel_leak.name", "desc": "tree.fuel_leak.desc", "ready": true},
		{"id": "flood", "icon": "t_flood", "name": "tree.flood.name", "desc": "tree.flood.desc", "ready": true},
		{"id": "storm", "icon": "t_storm", "name": "tree.storm.name", "desc": "tree.storm.desc", "ready": true},
	]},
	{"id": "crew", "name": "tree.crew.name", "color": Color(0.12, 0.44, 0.82), "icon": "tree_crew", "nodes": [
		{"id": "walk", "icon": "person", "name": "tree.walk.name", "desc": "tree.walk.desc", "ready": true},
		{"id": "hookup", "icon": "hydrant", "name": "tree.hookup.name", "desc": "tree.hookup.desc", "ready": true},
		{"id": "hose", "icon": "t_hose", "name": "tree.hose.name", "desc": "tree.hose.desc", "ready": true},
		{"id": "tank", "icon": "water", "name": "tree.tank.name", "desc": "tree.tank.desc", "ready": true},
		{"id": "cutting", "icon": "wrench", "name": "tree.cutting.name", "desc": "tree.cutting.desc", "ready": true},
		{"id": "stretcher", "icon": "rescue", "name": "tree.stretcher.name", "desc": "tree.stretcher.desc", "ready": true},
		{"id": "pump", "icon": "t_pump", "name": "tree.pump.name", "desc": "tree.pump.desc", "ready": true},
		{"id": "turnout", "icon": "bay", "name": "tree.turnout.name", "desc": "tree.turnout.desc", "ready": true},
		{"id": "driving", "icon": "fast", "name": "tree.driving.name", "desc": "tree.driving.desc", "ready": true},
		{"id": "veteran", "icon": "badge", "name": "tree.veteran.name", "desc": "tree.veteran.desc", "ready": true},
	]},
	{"id": "decoration", "name": "tree.decoration.name", "color": Color(0.49, 0.25, 0.77), "icon": "tree_decoration", "nodes": [
		{"id": "flag", "icon": "t_flag", "name": "tree.flag.name", "desc": "tree.flag.desc", "ready": true},
		{"id": "paint", "icon": "station", "name": "tree.paint.name", "desc": "tree.paint.desc", "ready": true},
		{"id": "flowers", "icon": "t_flower", "name": "tree.flowers.name", "desc": "tree.flowers.desc", "ready": true},
		{"id": "dog", "icon": "t_dog", "name": "tree.dog.name", "desc": "tree.dog.desc", "ready": true},
		{"id": "uniforms", "icon": "t_uniform", "name": "tree.uniforms.name", "desc": "tree.uniforms.desc", "ready": true},
		{"id": "bbq", "icon": "t_bbq", "name": "tree.bbq.name", "desc": "tree.bbq.desc", "ready": true},
		{"id": "hydrant", "icon": "t_hydrant", "name": "tree.hydrant.name", "desc": "tree.hydrant.desc", "ready": true},
		{"id": "statue", "icon": "t_statue", "name": "tree.statue.name", "desc": "tree.statue.desc", "ready": true},
		{"id": "lights", "icon": "t_lights", "name": "tree.lights.name", "desc": "tree.lights.desc", "ready": true},
		{"id": "fireworks", "icon": "t_fireworks", "name": "tree.fireworks.name", "desc": "tree.fireworks.desc", "ready": true},
	]},
]


static func tree_node(id: String) -> Dictionary:
	for t in TREES:
		for k in t.nodes.size():
			if t.nodes[k].id == id:
				return {"tree": t, "k": k, "node": t.nodes[k], "cost": TREE_COSTS[k]}
	return {}


## Bays from the third on need their bar mark (index = bay number - 1).
const BAY_MARKS := {2: "bay_3", 3: "bay_4", 4: "bay_5"}
## Districts that need a bar mark (Elm Park is always open).
const DISTRICT_MARKS := {"maple": "maple", "random": "random"}


static func bar_mark(id: String) -> Dictionary:
	for m in BAR_MARKS:
		if m.id == id:
			return m
	return {}

## Car accidents (wreck.gd): one or two cars smashed on the road near a junction. The
## wreck blocks the road; trapped occupants have to be cut free by a rescue crew
## (EXTRICATE_TIME each) and carried out to the ambulance. Fuel leaks onto the road
## around the wreck: a spill lights from fire next to it (SPILL_SPREAD) or from the
## spark of a vehicle driving through it (SPILL_SPARK_CHANCE per sim tick), and burns
## as oil. Foam covers it (SPILL_FOAM of foam per tile). A leaking wreck ("fire" in the
## schedule) catches fire itself after WRECK_FIRE_DELAY unless its tiles are foamed.
## Once nobody is trapped, nothing burns and the spills are covered, a tow truck
## comes for each car and the road opens again: MONEY_ACCIDENT_CLEARED.
const EXTRICATE_TIME := 8.0
## Fire vehicles park at least this many tiles (Chebyshev) from a victim or a wreck.
const PARK_CLEARANCE := 2
const PARK_SEARCH := 6   # a taken parking spot: look for a free one this many tiles around
const PARK_JUNCTION_SEARCH := 3  # a spot with the body over a junction: one clear of it at most this many tiles away is better
const ROUND_LOOK := 5         # a vehicle sees one standing on its route this many tiles ahead and goes round it
const ROUND_DETOUR_MAX := 30  # ... unless the way round is this many tiles longer
const ROUND_SPARE_MAX := 2    # extra tiles for a way round it that leaves a tile to spare at both ends
const STOP_REPICKS := 3  # an arriving vehicle whose spot got taken looks for another this often
## Vehicles park, and hose and attack crews set up, at least this many tiles (also
## diagonally) from any burning tile, a burning car included (user, 2026-12-09).
const FIRE_KEEP_OFF := 2
const SPILL_FOAM := 0.5
const SPILL_SPREAD := 1.2
const SPILL_SPARK_CHANCE := 0.04
const SPILL_FUEL := 0.7
const WRECK_FUEL := 1.4
const WRECK_FIRE_DELAY := 50.0
const TOW_HOOK_TIME := 3.0
const TOW_GIVE_UP := 60.0
const TOW_RETRY := 5.0  # seconds between two calls for a tow truck while none could set off
const TOW_ROOM := 2  # tiles round a crash ready for towing: crews on foot leave the road there
## The car on the boom (tow_place): its nose hangs this high (u), at least this far behind the truck's
## tail, and in a turn it swings round the boom's hook by at most this angle (radians).
const TOW_LIFT := 0.38
const TOW_GAP := 0.05
const TOW_MAX_TURN := 0.7
const MONEY_ACCIDENT_CLEARED := 150
const ACCIDENT_COLOR := Color(1.0, 0.62, 0.1)

## Parking lots at the shops (fire_grid '%', traffic.gd): this share of the spots is taken
## when the shift starts; a car parks LOT_STAY_MIN..MAX seconds, then backs out and
## leaves. LOT_TRIP_SHARE of the trips that could end at the kerb end in a lot instead.
const LOT_START_SHARE := 0.5
const LOT_STAY_MIN := 25.0
const LOT_STAY_MAX := 80.0
const LOT_TRIP_SHARE := 0.4
const LOT_PARK_BACK := 0.2  # metres a car in a spot stops short of its end (shop awnings)
## Car fire (car_fire.gd, a "car_fire" alarm): a car parked in a lot catches fire. It
## burns as a normal fire (water puts it out) with CAR_FIRE_FUEL; put out in time it pays
## MONEY_CAR_FIRE. CAR_FIRE_TOW_DELAY seconds after it is out a tow truck takes it away.
const CAR_FIRE_FUEL := 0.6
const MONEY_CAR_FIRE := 60
const CAR_FIRE_TOW_DELAY := 4.0

## Cat in a tree (cat_call.gd, a "cat" alarm; Incidents node 1): a cat sits high in a tree near a road
## and a child waits under it. A troop carrier's rescue crew (sent to the tree) puts up a ladder and
## fetches it, or the ladder truck's basket does (rescue mode). Got down it pays MONEY_CAT. Nobody
## is punished for leaving it: after CAT_GIVE_UP seconds the cat climbs down by itself, unpaid.
## CAT_SCALE: the kit's real-scale cat drawn larger, so it reads at the game camera's distance.
## Endless mode: every ENDLESS_CAT_EVERY-th alarm is a cat (unless an earlier rule takes the turn).
const CAT_GIVE_UP := 120.0
const MONEY_CAT := 80
const CAT_SCALE := 1.6
const CAT_COLOR := Color(1.0, 0.6, 0.2)
const ENDLESS_CAT_EVERY := 7

## Bin fire (bin_fire.gd, a "bin" alarm; Incidents node 2): a wheelie bin burns at the kerb in front of
## a house. It burns as a normal fire with BIN_FIRE_FUEL and never spreads on its own, but left burning
## for BIN_SPREAD_TIME seconds it lights the house behind it. An engine's water puts it out, and so
## does a rescue crew's fire extinguisher (EXTINGUISHER_FLOW, within EXTINGUISHER_RANGE tiles; only on
## bins). Put out in time it pays MONEY_BIN; BIN_CLEAR_DELAY seconds after it is out the burnt bin is
## gone. BIN_SCALE: the kit's real-scale bin drawn larger, so it reads at the game camera's distance.
## Endless mode: every ENDLESS_BIN_EVERY-th alarm is a bin fire (unless an earlier rule takes the turn).
const BIN_FIRE_FUEL := 0.45
const BIN_SPREAD_TIME := 45.0
const BIN_CLEAR_DELAY := 8.0
const MONEY_BIN := 50
const BIN_SCALE := 1.3
const EXTINGUISHER_FLOW := 0.5
const EXTINGUISHER_RANGE := 1.5
const ENDLESS_BIN_EVERY := 11

## Fallen tree (fallen_tree.gd, a "fallen" alarm; Incidents node 3): a roadside tree snaps in the wind
## and falls across the street; the road tiles under it are closed (grid.blocked_set) and a stump stays.
## A troop carrier's rescue crew saws it into pieces (FALLEN_SAW_TIME, faster with the cutting
## training; each cut frees a piece at once, from the stump end) and carries them to the sidewalk, logs
## only slowly (FALLEN_LOG_PACE of their pace); a ladder truck lifts the pieces off with a sling from its
## basket (FALLEN_LIFT_TIME a piece), and the crew leaves the logs it can reach to it. Crews within
## FALLEN_SITE_NEAR tiles put a row of cones out on each side first (FALLEN_CONE_TIME a row). Once no piece
## lies on the road it opens again, the cones are packed up and the call pays
## MONEY_FALLEN; the pieces are gone FALLEN_CLEAR_DELAY seconds later. Left for FALLEN_CRASH_TIME
## seconds with nobody at work on it and the cones not out, a car in traffic within FALLEN_CAR_REACH tiles drives
## into the tree (a crash call starts there; only once the Car crash node, "fuel_leak", is bought).
## Endless mode: every ENDLESS_FALLEN_EVERY-th alarm is a fallen tree (unless an earlier rule takes the turn).
const FALLEN_SAW_TIME := 8.0
const FALLEN_FALL_TIME := 1.6
const FALLEN_CARRY_SPEED := 0.8   # units per second, two crew carrying a piece between them
const FALLEN_LOG_PACE := 0.4      # share of that pace with a heavy log
const FALLEN_LIFT_TIME := 1.0     # seconds the sling takes to lift a piece off the ground (and to set it down)
const FALLEN_CRASH_TIME := 90.0
const FALLEN_CAR_REACH := 12
const FALLEN_CLEAR_DELAY := 6.0
const FALLEN_CONE_TIME := 3.0     # seconds a crew takes to put out a row of cones on one side of the tree
const FALLEN_CONE_GAP := 1.5      # metres the cone rows stand out past the closed tiles (clear of the crown)
const FALLEN_SITE_NEAR := 4       # tiles from the tree an idle crew takes on a cone row
const MONEY_FALLEN := 70
const FALLEN_COLOR := Color(0.55, 0.85, 0.3)
const ENDLESS_FALLEN_EVERY := 13

## Grass fire (grass_fire.gd, a "grass" alarm; Incidents node 4): an open lawn (a grass tile with grass
## all round it) catches fire. Its lawn is the grass around it, up to GRASS_LAWN_TILES tiles within
## GRASS_LAWN_RADIUS (grid.lawn_set). On the lawn fire spreads fast (GRASS_SPREAD) and burns out fast
## (GRASS_GROWTH, GRASS_BURN): a ring of flames moves outward over the grass and leaves it black behind;
## past the lawn it burns as any fire and lights the houses. A troop carrier's rescue crew beats the
## flames out with fire beaters (GRASS_BEATER_FLOW, standing next to the burning tile on grass that is not
## burning); engines, hose crews and the ladder truck fight it as any fire, aiming at the front first,
## their water GRASS_WATER_MULT times as strong on the grass and leaving it wet (GRASS_WET). Once no lawn tile burns the call
## pays MONEY_GRASS; GRASS_REGROW_TIME seconds later the burnt lawn is green again (charred trees stay).
## Endless mode: every ENDLESS_GRASS_EVERY-th alarm is a grass fire (unless an earlier rule takes the turn).
const GRASS_LAWN_TILES := 40
const GRASS_LAWN_RADIUS := 5
const GRASS_NEAR_STREET := 5  # it starts at most this many tiles from a street: vehicles get to it
const GRASS_SPREAD := 1.4         # next tile alight in about 20 s on Easy, 12 s on Hard
const GRASS_GROWTH := 3.0         # times the usual growth: a grass tile is fully alight in seconds
const GRASS_BURN := 2.0           # times the usual burn rate: burnt out after about 30 s
const GRASS_BEATER_FLOW := 1.5    # intensity each of a crew's two beaters knocks down per second
const GRASS_WATER_MULT := 1.5     # water on burning grass knocks it down this many times as fast
const GRASS_WET := 1.0            # heat put-out wet grass soaks up before it lights again
const GRASS_BEATEN := 1.0         # the same for grass a crew has beaten out
const GRASS_CREW_NEAR := 4.0      # tiles: an idle rescue crew this near a burning lawn joins in
const GRASS_REGROW_TIME := 120.0
const MONEY_GRASS := 80
## Field fire: the grass fire alarm in a town with ripe crops, FIELD_SHARE of the time (vegetation.ripe). It
## burns as a grass fire over up to FIELD_TILES tiles of one field within FIELD_RADIUS, lighting the next
## tile faster (FIELD_SPREAD). It starts on the half of the field away from the barn. The field stays black.
const FIELD_SHARE := 0.5
const FIELD_TILES := 60
const FIELD_RADIUS := 8
const FIELD_SPREAD := 1.9
const MONEY_FIELD := 120
const GRASS_COLOR := Color(0.95, 0.75, 0.2)
const ENDLESS_GRASS_EVERY := 17

## Gas leak (gas_leak.gd, a "gas" alarm; Incidents node 5): a 1-3 storey house by a straight road smells
## of gas, GAS_RESIDENTS_MIN to GAS_RESIDENTS_MAX residents wait inside. The gas level rises from 0 to 1
## in GAS_RISE_TIME seconds while the valve is open and falls to 0 in GAS_FALL_TIME once it is shut. From
## GAS_SPARK_FROM up, every station vehicle within GAS_SPARK_RANGE tiles of the house (and every car from
## traffic on the road in front until the cones stand) sets it off at GAS_SPARK_RATE per second; at 1 it
## goes off by itself: the house catches fire where the pipe comes in (GAS_BANG_HEAT), residents still
## inside are trapped in the far end. With the valve still open, house tiles that burned and were put out
## light again (GAS_RELIGHT_HEAT) after GAS_RELIGHT_TIME seconds. Crews within GAS_SITE_NEAR
## tiles share the tasks (site_tasks.gd): evacuate (GAS_EVAC_TIME, rescue crews only), shut the valve
## (GAS_VALVE_TIME, faster with Quick hook-up), cones on each side (GAS_CONE_TIME each). Engines sent to it
## park GAS_PARK_MIN tiles or more from the house. Cleared without a bang the call pays MONEY_GAS.
## Endless mode: every ENDLESS_GAS_EVERY-th alarm is a gas leak (unless an earlier rule takes the turn).
const GAS_RESIDENTS_MIN := 2
const GAS_RESIDENTS_MAX := 4
const GAS_RISE_TIME := 100.0
const GAS_FALL_TIME := 20.0
const GAS_SPARK_FROM := 0.3
const GAS_SPARK_RANGE := 2
const GAS_SPARK_RATE := 0.2
const GAS_BANG_HEAT := 0.55
const GAS_RELIGHT_TIME := 5.0
const GAS_RELIGHT_HEAT := 0.3
const GAS_SITE_NEAR := 5
const GAS_PARK_MIN := 3
const GAS_EVAC_TIME := 2.5
const GAS_VALVE_TIME := 4.0
const GAS_CONE_TIME := 3.0
const GAS_CLEAR_DELAY := 5.0
const MONEY_GAS := 90
const GAS_COLOR := Color(0.75, 0.9, 0.3)
const ENDLESS_GAS_EVERY := 19

## Flooding (flood.gd, a "flood" alarm; Incidents node 9). Water runs out of a burst pipe in a house (out of
## its door) or out of a hydrant knocked open on the street. The water spreads tile by tile from the source
## over yards and roads (nearest first, roads a little sooner than yards: the water runs off to the street).
## Its volume `vol` is counted in tiles: tile k of that order (0 = the source) holds water while vol > k,
## the depth reaching full FLOOD_EDGE tiles in from the edge. The source adds FLOOD_INFLOW tiles a second,
## from FLOOD_START_VOL up to FLOOD_MAX_TILES. Road tiles at least FLOOD_CLOSE_DEPTH deep are closed to
## traffic (grid.flood_set); station vehicles still drive through. Crews within FLOOD_SITE_NEAR tiles share
## the tasks (site_tasks.gd): "shut" the water off (FLOOD_SHUT_TIME, faster with Quick hook-up; any crew)
## and set up FLOOD_PUMPS submersible pumps (FLOOD_PUMP_SETUP each; an engine's hand-line crew only: the
## pumps are stored on the engines, not on the troop carriers). Each pump takes FLOOD_PUMP_RATE tiles a
## second (more with Stronger pump); while the source still runs the pumps only hold the water. Gone, the
## call pays MONEY_FLOOD, less FLOOD_PAY_DROP a second after the first FLOOD_PAY_GRACE seconds, never
## below MONEY_FLOOD_MIN; the pumps are packed up FLOOD_CLEAR_DELAY seconds later. Left alone it does no
## harm beyond the closed road (user, 2026-12-15).
## Storm floods (a storm call once node 9 is bought): rain floods a street dip (FLOOD_DIP_TILES at most) or a
## house's cellar (FLOOD_CELLAR_TILES at most), with nothing to shut off: the rain adds FLOOD_RAIN_INFLOW
## tiles a second at full rain; the pumps beat it.
## Endless mode: every ENDLESS_FLOOD_EVERY-th alarm is a flood (unless an earlier rule takes the turn).
const FLOOD_MAX_TILES := 12
const FLOOD_DIP_TILES := 9
const FLOOD_CELLAR_TILES := 7
const FLOOD_START_VOL := 2.0
const FLOOD_STORM_START_VOL := 4.0
const FLOOD_EDGE := 2.0
const FLOOD_INFLOW := 0.1
const FLOOD_RAIN_INFLOW := 0.04
const FLOOD_PUMP_RATE := 0.13
const FLOOD_PUMPS := 2
const FLOOD_CLOSE_DEPTH := 0.3
const FLOOD_SITE_NEAR := 5
const FLOOD_SHUT_TIME := 4.0
const FLOOD_PUMP_SETUP := 4.0
const FLOOD_CLEAR_DELAY := 4.0
const FLOOD_PARK_MAX := 4         # tiles from the water an engine sent to it parks at most
const MONEY_FLOOD := 80
const MONEY_FLOOD_MIN := 30
const FLOOD_PAY_GRACE := 60.0
const FLOOD_PAY_DROP := 0.4
const FLOOD_COLOR := Color(0.3, 0.62, 1.0)
const ENDLESS_FLOOD_EVERY := 29

## Storm (storm.gd, a "storm" alarm; Incidents node 10): a storm front rolls in. The sky turns overcast
## over STORM_RAMP seconds, rain falls and lightning flashes for STORM_TIME seconds, then it clears over
## STORM_CLEAR seconds. While it rains (grid.rain 0..1) fire everywhere spreads at RAIN_SPREAD of its pace,
## grows at RAIN_GROWTH and throws embers at RAIN_EMBER. During the storm STORM_CALLS_MIN..MAX storm calls
## come, the first STORM_FIRST_CALL seconds in, then every STORM_CALL_GAP_MIN..MAX seconds: lightning
## lights a roof (one tile at STORM_BOLT_HEAT, tall buildings first), lightning lights a lawn (a grass
## fire, Grass fire node), a car skids on the wet road (a crash with one trapped, Car crash node), the
## wind blows a tree over (Fallen tree node) or the rain floods a street or a cellar (Flooding node).
## Storm calls skip the incident cap, but at most STORM_MAX_OPEN of them are open at once (user,
## 2026-12-15). The storm counts as one incident while it lasts. Lightning without a call flashes every
## STORM_FLASH_MIN..MAX seconds.
## Endless mode: every ENDLESS_STORM_EVERY-th alarm is a storm (unless an earlier rule takes the turn).
const STORM_RAMP := 12.0
const STORM_TIME := 150.0
const STORM_CLEAR := 20.0
const STORM_CALLS_MIN := 3
const STORM_CALLS_MAX := 5
const STORM_FIRST_CALL := 6.0
const STORM_CALL_GAP_MIN := 22.0
const STORM_CALL_GAP_MAX := 34.0
const STORM_CALL_RETRY := 4.0     # seconds before another try when no call could start
const STORM_MAX_OPEN := 3
const STORM_BOLT_HEAT := 0.25
const STORM_FLASH_MIN := 5.0
const STORM_FLASH_MAX := 12.0
const RAIN_SPREAD := 0.5
const RAIN_GROWTH := 0.6
const RAIN_EMBER := 0.25
const ENDLESS_STORM_EVERY := 23

## Flames out of exterior walls of burning buildings (fire_fx.gd "side") from this heat up.
const SIDE_FIRE_MIN_HEAT := 0.4
## Electrical fires knock out the power around them: street lamps and building
## windows within this many tiles go dark until no electrical fire is left nearby.
const POWER_OUTAGE_RADIUS := 4.0
const POWER_FLICKER_TIME := 0.8  # lamps flicker this long when the power drops or returns
