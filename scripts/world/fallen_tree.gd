extends Node3D
## Fallen tree (a "fallen" alarm, Incidents node 3; see D.FALLEN_SAW_TIME and on). A roadside tree snaps
## in the wind and falls across the street; a stump stays where it grew (vegetation.fell). The road
## tiles under it are closed (grid.blocked_set: traffic and vehicles go round, as at a wreck); crews on foot
## climb over it (grid.foot_set), else houses beside the road could send them round the block.
## - A troop carrier's rescue crew sent to the tree (camera_input.send_to_fallen): once they stand still
##   on or next to the tree, they get to work. Their own model hides meanwhile; two ladder_hand figures
##   do the work: one saws the trunk through at each cut, from the stump end (the other stands by); each
##   cut frees the piece before it at once (the logs first, for a ladder truck). Then both carry the pieces on the road, one at a time, to the
##   sidewalk beside the stump; a heavy log only slowly (D.FALLEN_LOG_PACE), and not at all while a ladder
##   truck with its legs down within LADDER_NEAR tiles can reach it (that truck takes the tree on). The
##   truck leaves the brush to the crew while they are here. Sawing done so far is kept if the crew is called away.
## - A ladder truck sent to the tree (ladder_job.gd) lifts the freed pieces off with a sling from its
##   basket (take / set_down), while the crew still saws. It cannot saw: on its own it waits for a
##   carrier's crew.
## - Cones: crews put a row of cones out on each side of the tree (site_tasks.gd tasks "cone_a" / "cone_b",
##   FALLEN_CONE_TIME each, any crew, first in line): a carrier's crew does them before it saws, a second
##   crew does them while the first saws. Once both rows stand no car drives into the tree.
## Once no piece lies on the road the road opens, the cones are packed up and the call pays MONEY_FALLEN; FALLEN_CLEAR_DELAY
## seconds later the pieces are gone (the stump stays). Left FALLEN_CRASH_TIME seconds with nobody at
## work on it and the cones not yet out, a car from traffic is sent to drive into the tree
## (incident_director.send_car_into_tree, only with the Car crash node; once per call).
## advance(dt) runs it every step.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const RescueCrewScript = preload("res://scripts/units/rescue_crew.gd")
const SiteTasks = preload("res://scripts/world/site_tasks.gd")

## The badge's picture: the tree off its stump across a grey road, filling the disc (the "t_fallen" icon
## is a low strip, which leaves most of the disc empty).
const BADGE_ART := """<g stroke="#1a1020" stroke-width="3.5" stroke-linejoin="round" stroke-linecap="round">
<path d="M23 72 A42 42 0 0 0 38 97 L90 97 A42 42 0 0 0 105 72 Z" fill="#737885"/>
<path d="M44 89 L54 89 M66 89 L76 89" stroke="#ffffff" stroke-width="4"/>
<path d="M28 76 L29 60 L34 65 L38 58 L42 76 Z" fill="#a8703f"/>
<path d="M36 40 L70 56 L65 68 L32 51 L39 47 Z" fill="#a8703f"/>
<path d="M62 74 A13 13 0 0 1 60 51 A16 16 0 0 1 84 38 A15 15 0 0 1 100 62 A13 13 0 0 1 86 81 A15 15 0 0 1 62 74 Z" fill="#4cb552"/>
</g>
<path d="M72 54 A9 9 0 0 1 82 47 M84 68 A9 9 0 0 0 91 61" fill="none" stroke="#8fdc84" stroke-width="4" stroke-linecap="round"/>"""

enum St { FALLING, DOWN, CUT, OPEN, DONE }
## Where a piece is: on the ground where it was cut (or still in one with the tree), carried by the crew,
## hanging from a ladder truck's sling, or set down on the sidewalk.
enum P { LYING, CARRIED, LIFTED, ASIDE }

const FALL_ANGLE := 84.0    # degrees the trunk tips over: the crown comes to rest on the road
const LIE_LIFT := 0.12      # the trunk lies this high (its radius), units
## Where the pieces lie along the fallen tree, as shares of its length, and what they are.
const PIECES := [[0.18, "log"], [0.4, "log"], [0.62, "brush"], [0.85, "brush"]]
const KERB_IN := 0.45       # the sidewalk strip: this far in from the tile's road edge, units
const ASIDE_SPOTS := [-0.75, 0.75, -1.55, 1.55, -2.3, 2.3]  # along the kerb from the stump, units
const WALK_SPEED := 0.9     # the figures walking to their next spot, units per second
const HOLD := 0.45          # a carried piece hangs from both figures' hands this far apart (each end)
const HANDS_Y := 0.42       # the height a carried piece is held at
const T_PICK := 0.5         # lifting a piece up to the hands, and setting it down
const SAW_FROM := 0.38      # the sawyer stands this far beside the trunk
const LADDER_NEAR := 6.0    # tiles from the tree a ladder truck with its legs down takes the logs over

var game: Node
var grid
var tile := Vector2i.ZERO       # the tree's tile (yard)
var road := Vector2i.ZERO       # the road tile in front of it
var fall := Vector3.RIGHT       # flat unit vector the tree fell toward (across the road)
var along := Vector3.FORWARD    # flat unit vector along the road
var trunk := Vector3.ZERO       # the foot of the trunk (world)
var length := 3.6               # the tree's height, now lying, units
var radius := 0.8               # its crown's radius, units
var blocked: Array[Vector2i] = []  # road tiles closed by it
var tree: MeshInstance3D        # the tree itself, lying across the road until it is cut
var pieces: Array = []          # Piece, once cut
var st: int = St.FALLING
var t := 0.0                    # seconds into the current state
var sawn := 0.0                 # seconds of sawing done
var saw_need := 8.0             # seconds of sawing it takes
var waited := 0.0               # seconds with nobody at work on it (the crash clock)
var crashed := false            # a car drove into it
var crash_car: Node3D = null    # the car from traffic on its way to drive into it
var _car_retry := 0.0           # seconds until the next look for such a car
var paid := false
var badge: Sprite3D             # the fallen tree picture over it while the road is shut
var tasks: SiteTasks            # the cone rows on both sides (shared by every crew near the tree)
var crew: Node3D = null         # the rescue crew at work on it
var crew_cell := Vector2i.ZERO
var sawyer: Node3D              # the work figures (ladder_hand) while a crew is at it
var helper: Node3D
var saw: MeshInstance3D         # the chainsaw in the sawyer's hands
var chips: CPUParticles3D       # sawdust while sawing
var _cuts: Array = []           # cut points (world, on the ground beside the trunk)
var _carry: Piece = null        # the piece the figures are carrying
var _phase := 0                 # carry: 0 walking to it, 1 picking up, 2 carrying, 3 setting down
var _pt := 0.0                  # seconds into the carry phase
var _from := Vector3.ZERO       # start of the current move (a piece being picked up or set down)
var _fall_basis := Basis()      # the tree's basis as it stood
var _fall_pos := Vector3.ZERO


## A piece of the cut-up tree.
class Piece extends RefCounted:
	var node: MeshInstance3D
	var k := 0                  # its index in PIECES (0 at the stump)
	var model := "log"
	var at := Vector3.ZERO      # where it lies (world, on the ground)
	var drop := Vector3.ZERO    # where it goes on the sidewalk (world, on the ground)
	var drop_basis := Basis()   # how it lies there (along the kerb)
	var road := false           # it lies on the road (must go before the road opens)
	var st := 0
	var by: Node3D = null       # the ladder truck lifting it


func setup(g: Node, c: Vector2i, tr: MeshInstance3D, road_c: Vector2i, closed: Array[Vector2i]) -> void:
	game = g
	grid = g.grid
	tile = c
	road = road_c
	blocked = closed
	tree = tr
	var d: Vector3 = game.cell_to_world(road_c) - game.cell_to_world(c)
	fall = Vector3(d.x, 0.0, d.z).normalized()
	along = fall.cross(Vector3.UP)
	var at: Vector3 = tr.global_position
	trunk = Vector3(at.x, 0.0, at.z)
	if tr.mesh:
		var box: AABB = tr.mesh.get_aabb()
		length = box.end.y * tr.scale.y
		radius = maxf(box.size.x, box.size.z) * 0.5 * tr.scale.x
	tr.get_parent().remove_child(tr)
	add_child(tr)
	tr.global_position = at
	_fall_basis = tr.basis
	_fall_pos = tr.position
	saw_need = game.train_time(D.FALLEN_SAW_TIME, "cutting")
	for b in blocked:
		grid.blocked_set[b] = true
		grid.foot_set[b] = true  # crews climb over the tree
		if game.traffic:
			game.traffic.clear_tile(b)
	for k in PIECES.size() - 1:  # one cut between each two pieces, from the stump end
		var s: float = (PIECES[k][0] + PIECES[k + 1][0]) * 0.5 * length
		_cuts.append(trunk + fall * s)
	badge = SiteTasks.call_badge("t_fallen", BADGE_ART)
	add_child(badge)
	_make_cone_tasks()
	_place_badge()


## A cone row on each side of the tree along the road, set out from the closed lane tiles at the ends.
func _make_cone_tasks() -> void:
	tasks = SiteTasks.new(game)
	var lane: Vector2i = grid.lane_dir(blocked[0]) if not blocked.is_empty() else Vector2i.ZERO
	if lane == Vector2i.ZERO:
		lane = Vector2i(roundi(along.x), roundi(along.z))
	var ax := Vector2i(absi(lane.x), absi(lane.y))
	var axis := Vector3(ax.x, 0.0, ax.y)
	var a := tasks.add("cone_a", "cone", _cone_stand(-ax), D.FALLEN_CONE_TIME)
	var b := tasks.add("cone_b", "cone", _cone_stand(ax), D.FALLEN_CONE_TIME)
	tasks.add_cones(a, self, blocked, -axis, _cone_push(-ax))
	tasks.add_cones(b, self, blocked, axis, _cone_push(ax))
	tasks.make_icons(self, centre() + Vector3(0.0, 2.25, 0.0))


## How far past the closed tiles' edge the cone row on side `side` stands, in metres: FALLEN_CONE_GAP, clear
## of the crown, while the road goes on there; right at the edge (the end of the tree's own stretch of road)
## when a junction or the road's end comes next.
func _cone_push(side: Vector2i) -> float:
	for b in blocked:
		var c: Vector2i = b + side
		if not grid.in_bounds(c) or not grid.is_street(c) or grid.is_junction(c) or grid.crossing(c) != 0:
			return 0.0
	return D.FALLEN_CONE_GAP


## Where a crew stands to put out the cone row on side `side` (a grid step along the road): the open
## road tile just past the tree on that side, not where a carrier or ladder truck parks; the closed tile
## at that end if there is none.
func _cone_stand(side: Vector2i) -> Vector2i:
	var parks := [van_spot(), ladder_spot()]
	var fallback: Vector2i = blocked[0]
	for b in blocked:
		var c: Vector2i = b + side
		if grid.in_bounds(c) and grid.is_street(c) and not grid.blocked_set.has(c):
			if not parks.has(c):
				return c
			fallback = c
	return fallback


## Both cone rows stand.
func coned() -> bool:
	return tasks.is_done("cone_a") and tasks.is_done("cone_b")


## Tile c is close enough to the tree for a crew there to take on a cone row.
func _near_site(c: Vector2i) -> bool:
	for b in [tile] + blocked:
		if maxi(absi(c.x - b.x), absi(c.y - b.y)) <= D.FALLEN_SITE_NEAR:
			return true
	return false


## Where a troop carrier is sent: the lane tile just short of the tree, its nose to it (a vehicle parks
## with its body behind the tile it is sent to, so it never stands over the tree); the crew walks the rest.
func van_spot() -> Vector2i:
	for b in blocked:
		var c := _before(b, 1)
		if c.x >= 0:
			return c
	return _road_near(1)


## Where a ladder truck is sent: short of the tree in the other lane (the carrier takes the first), else
## further back in the same lane, clear of the carrier.
func ladder_spot() -> Vector2i:
	for k in range(blocked.size() - 1, -1, -1):
		var c := _before(blocked[k], 1)
		if c.x >= 0 and (blocked.size() > 1 or k > 0):
			return c
	for b in blocked:
		var c := _before(b, 3)
		if c.x >= 0:
			return c
	return _road_near(2)


## The free road tile n tiles back along the lane of closed tile b, or (-1, -1): every tile in between in the
## same lane, none of them a junction.
func _before(b: Vector2i, n: int) -> Vector2i:
	var lane: Vector2i = grid.lane_dir(b)
	if lane == Vector2i.ZERO:
		return Vector2i(-1, -1)
	for k in range(1, n + 1):
		var c: Vector2i = b - lane * k
		if not _free_road(c) or grid.lane_dir(c) != lane:
			return Vector2i(-1, -1)
	return b - lane * n


## Road tile c may take a parked vehicle: not closed, no junction, lot, hydrant or station apron.
func _free_road(c: Vector2i) -> bool:
	return grid.in_bounds(c) and grid.is_street(c) and not grid.blocked_set.has(c) and not grid.is_junction(c) \
		and not grid.lot_set.has(c) and not grid.water_at.has(c) and not grid.station_set.has(c)


## The n-th nearest free road tile to the tree's middle within 3 tiles; the tree's own tile if there is none.
func _road_near(n: int) -> Vector2i:
	var mid: Vector3 = centre()
	var found: Array = []
	for y in range(tile.y - 3, tile.y + 4):
		for x in range(tile.x - 3, tile.x + 4):
			var c := Vector2i(x, y)
			if not _free_road(c):
				continue
			var p: Vector3 = game.cell_to_world(c)
			found.append([Vector2(p.x - mid.x, p.z - mid.z).length(), c])
	if found.is_empty():
		return tile
	found.sort_custom(func(a, b): return a[0] < b[0])
	return found[mini(n, found.size()) - 1][1]


## Where the call shows on the job bar and the edge arrows: the middle of the fallen tree.
func centre() -> Vector3:
	return trunk + fall * length * 0.5


## The road is still shut (the job bar's card, the tap target).
func open() -> bool:
	return st == St.FALLING or st == St.DOWN or st == St.CUT


## 0 = just fallen, 1 = road open (the job bar's progress): sawing is the first half, clearing the second.
func progress() -> float:
	match st:
		St.FALLING:
			return 0.0
		St.DOWN, St.CUT:
			var n := 0
			var done := 0
			for pc: Piece in pieces:
				if pc.road:
					n += 1
					if pc.st == P.ASIDE:
						done += 1
			return clampf(sawn / saw_need, 0.0, 1.0) * 0.5 + 0.5 * (float(done) / maxf(1.0, n))
	return 1.0


## Cuts sawn through so far.
func cuts_done() -> int:
	return mini(int(sawn / (saw_need / _cuts.size()) + 0.0001), _cuts.size())


## Piece pc is sawn free: the cuts run from the stump end (the trunk snapped off the stump already), so a
## piece is free once the cut on its crown side is through; the crown tip comes free with the last cut.
func loose(pc: Piece) -> bool:
	return cuts_done() >= mini(_cuts.size(), pc.k + 1)


## Saw it through at once (the debug and test shortcut for a crew's work).
func saw_through() -> void:
	sawn = saw_need
	if st == St.DOWN:
		_cut_up()


func _process(delta: float) -> void:
	if not game.manual_step and game.is_playing():
		advance(delta)


## One step of the call. Called per frame, or directly by the test runner (main.step).
func advance(dt: float) -> void:
	t += dt
	match st:
		St.FALLING:
			_fall_step()
		St.DOWN, St.CUT:
			_claim_ladders()
			tasks.step(dt, _near_site)  # (first: a crew that comes alone puts the cones out before it saws)
			if crew == null:
				_look_for_crew()
			elif not _crew_still_here():
				_end_crew_job()
				game.callout(tr("radio.tree.crew_left"), "t_fallen", null, centre())
			if crew != null:
				_work(dt)
			_crash_step(dt)
		St.OPEN:
			if t >= D.FALLEN_CLEAR_DELAY:
				st = St.DONE
				game.incident_dir.on_fallen_done(self)
	_place_badge()


## The crash clock: runs while nobody is at work on the tree; once it is up, a car from traffic is sent to
## drive into it (looked for again every 2 s until one goes). Work starting calls the car off.
func _crash_step(dt: float) -> void:
	var car_on_way: bool = crash_car != null and is_instance_valid(crash_car) and not crash_car.done \
		and crash_car.end_kind == "crash"
	if crashed:
		return
	if crew != null or _lifting() or coned() or not tasks.workers().is_empty():
		if car_on_way:  # the crew is here: the driver sees them and drives on
			crash_car.remove_meta("tree")
			game.traffic.plan_trip(crash_car, false)
		crash_car = null
		return
	waited += dt
	if waited < D.FALLEN_CRASH_TIME or car_on_way:
		return
	_car_retry -= dt
	if _car_retry <= 0.0:
		_car_retry = 2.0
		crash_car = game.incident_dir.send_car_into_tree(self)


# ---------------------------------------------------------------- falling

## The tree tips over across the road, faster and faster.
func _fall_step() -> void:
	var k := clampf(t / D.FALLEN_FALL_TIME, 0.0, 1.0)
	var ang := deg_to_rad(FALL_ANGLE) * k * k
	var axis := Vector3.UP.cross(fall).normalized()
	tree.basis = Basis(axis, ang) * _fall_basis
	tree.position = _fall_pos + fall * 0.18 * k + Vector3(0.0, LIE_LIFT * k, 0.0)
	if k >= 1.0:
		st = St.DOWN
		t = 0.0
		game.audio.play_at("crash", centre())


# ---------------------------------------------------------------- the crew at work

## A rescue crew standing still on or next to the tree or the closed road, with nothing else to do, starts.
func _look_for_crew() -> void:
	for u in game.units:
		if not is_instance_valid(u) or not (u is RescueCrewScript) or not u.alive:
			continue
		if u.riding != null or u.boarding != null or u.carrying != null or u.target_victim != null or u.cutting != null:
			continue
		if not u.path.is_empty() or not _near(u.cell) or tasks.has_worker(u) or tasks.wants(u):
			continue
		_start_crew_job(u)
		return


## Tile c is on or next to the tree's tile or a closed road tile.
func _near(c: Vector2i) -> bool:
	for b in [tile] + blocked:
		if maxi(absi(c.x - b.x), absi(c.y - b.y)) <= 1:
			return true
	return false


func _start_crew_job(u: Node3D) -> void:
	crew = u
	crew.set_meta(SiteTasks.BUSY_META, true)  # (the cone rows leave a sawing crew alone)
	crew_cell = u.cell
	if crew.model:
		crew.model.visible = false
	var mat: Material = game.make_mat(Color(0.95, 0.95, 0.95))
	sawyer = UnitKit.make_rigged("ladder_hand", mat)
	helper = UnitKit.make_rigged("ladder_hand", mat)
	for f in [sawyer, helper]:
		add_child(f)
		f.global_position = Vector3(crew.global_position.x, 0.0, crew.global_position.z)
	helper.global_position += along * 0.4
	saw = UnitKit.make("chainsaw", mat)
	saw.position = Vector3(0.0, 0.36, -0.42)  # in the sawyer's hands, the bar down at the trunk
	saw.rotation.x = deg_to_rad(-18.0)
	saw.visible = false
	sawyer.add_child(saw)
	_make_chips()
	_carry = null
	game.callout(tr("radio.tree.sawing") if st == St.DOWN else tr("radio.tree.clearing"), "do_saw", crew, centre())


func _crew_still_here() -> bool:
	if crew == null or not is_instance_valid(crew) or crew.is_queued_for_deletion() or not crew.alive:
		return false
	return crew.cell == crew_cell and crew.path.is_empty() and crew.riding == null and crew.boarding == null \
		and crew.target_victim == null


## The figures go and the crew's own model shows again; a piece they carried goes back where it lay.
func _end_crew_job() -> void:
	if _carry != null and _carry.st == P.CARRIED:
		_carry.st = P.LYING
		_carry.node.global_position = _carry.at
		_carry.node.basis = _lie_basis(_carry).scaled(_carry.node.scale)
	_carry = null
	for n in [sawyer, helper]:
		if n != null and is_instance_valid(n):
			n.queue_free()
	sawyer = null
	helper = null
	saw = null
	chips = null
	if crew != null and is_instance_valid(crew):
		crew.remove_meta(SiteTasks.BUSY_META)
		crew.site_job = []
		if crew.model:
			crew.model.visible = true
	crew = null


func _work(dt: float) -> void:
	if st != St.DOWN and st != St.CUT:
		_end_crew_job()
	elif sawn < saw_need:
		crew.site_job = ["do_saw", "status.sawing"]
		_saw_step(dt)
	else:
		crew.site_job = ["t_fallen", "status.clearing_road"]
		_carry_step(dt)


## Sawing: the sawyer goes from cut to cut and saws each through; the helper stands by the stump.
func _saw_step(dt: float) -> void:
	var cut: Vector3 = _cuts[mini(cuts_done(), _cuts.size() - 1)]
	var stand := cut + along * SAW_FROM
	_walk(helper, trunk - fall * 0.5 + along * 0.6, dt, "idle", trunk + fall)
	if not _walk(sawyer, stand, dt, "saw", cut):
		saw.visible = false
		chips.emitting = false
		return
	saw.visible = true
	chips.emitting = true
	chips.global_position = cut + Vector3(0.0, 0.2, 0.0)
	var before := cuts_done()
	sawn = minf(sawn + dt, saw_need)
	if cuts_done() > before and st == St.DOWN:
		_cut_up()  # the first cut through: the tree lies in pieces, freed one by one
	if sawn >= saw_need:
		saw.visible = false
		chips.emitting = false
		game.callout(tr("radio.tree.sawn"), "st_ready", crew, centre())


## Figure f walks toward world point `to` (ground); true once there, facing `look`, playing `anim`.
func _walk(f: Node3D, to: Vector3, dt: float, anim: String, look: Vector3, speed := WALK_SPEED, walk := "walk") -> bool:
	var d := to - f.global_position
	d.y = 0.0
	if d.length() > 0.03:
		f.global_position += d.normalized() * minf(d.length(), speed * dt)
		f.basis = Basis.looking_at(d.normalized())
		UnitKit.move_anim(f, walk, speed)
		return false
	var lk := look - f.global_position
	lk.y = 0.0
	if lk.length() > 0.01:
		f.basis = Basis.looking_at(lk.normalized())
	UnitKit.play(f, anim)
	return true


func _make_chips() -> void:
	chips = CPUParticles3D.new()
	chips.amount = 24
	chips.lifetime = 0.6
	chips.direction = Vector3.UP
	chips.spread = 60.0
	chips.initial_velocity_min = 0.8
	chips.initial_velocity_max = 1.6
	chips.gravity = Vector3(0.0, -6.0, 0.0)
	chips.scale_amount_min = 0.02
	chips.scale_amount_max = 0.04
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	chips.mesh = bm
	chips.material_override = game.make_mat(Color(0.86, 0.7, 0.47))
	chips.emitting = false
	chips.top_level = true
	add_child(chips)


## The first cut is through: the lying tree turns into its pieces (logs from the trunk, brush from the
## crown); each is free to move once its cuts are through (loose).
func _cut_up() -> void:
	var veg = game.vegetation
	var spots := _aside_spots()
	for k in PIECES.size():
		var pc := Piece.new()
		pc.k = k
		pc.model = PIECES[k][1]
		pc.at = _piece_at(k)
		pc.road = grid.is_street(game.world_to_cell(pc.at))
		pc.node = veg.piece(pc.model, tree) if veg else MeshInstance3D.new()
		if pc.model == "brush":
			pc.node.scale = Vector3.ONE * clampf(radius / 1.2, 0.7, 1.1)
		add_child(pc.node)
		pc.node.global_position = pc.at
		pc.node.basis = _lie_basis(pc).scaled(pc.node.scale)
		pieces.append(pc)
	var n := 0
	for pc: Piece in pieces:  # the road pieces get the spots nearest the stump
		if pc.road:
			pc.drop = spots[mini(n, spots.size() - 1)]
			pc.drop_basis = _flat_basis(along if n % 2 == 0 else -along)  # along the kerb
			n += 1
	for pc: Piece in pieces:
		if not pc.road:
			pc.drop = pc.at
			pc.st = P.ASIDE
	tree.queue_free()
	tree = null
	st = St.CUT
	t = 0.0
	_check_open()


## Where piece k of PIECES lies once the tree is cut (world, on the ground).
func _piece_at(k: int) -> Vector3:
	return trunk + fall * (PIECES[k][0] * length) + along * (0.12 if k % 2 == 0 else -0.12)


## Every piece on the road as [where it lies, its spot on the sidewalk] (world, on the ground); while the
## tree is still whole, as it will be cut.
func road_pieces() -> Array:
	var out: Array = []
	if not pieces.is_empty():
		for pc: Piece in pieces:
			if pc.road and pc.st == P.LYING:
				out.append([pc.at, pc.drop])
		return out
	var spots := _aside_spots()
	for k in PIECES.size():
		var at := _piece_at(k)
		if grid.is_street(game.world_to_cell(at)):
			out.append([at, spots[mini(out.size(), spots.size() - 1)]])
	return out


## How piece pc lies where it was cut (unscaled): a log along the fallen trunk, brush turned a little.
func _lie_basis(pc: Piece) -> Basis:
	var x := fall if pc.model == "log" else fall.rotated(Vector3.UP, 0.6)
	return Basis(x, Vector3.UP, x.cross(Vector3.UP))


## The sidewalk spots beside the stump where the pieces go, nearest first (world, ground).
func _aside_spots() -> Array:
	var kerb: Vector3 = game.cell_to_world(tile) + fall * (game.TILE * 0.5 - KERB_IN)
	kerb.y = 0.0
	var out: Array = []
	for s in ASIDE_SPOTS:
		var p: Vector3 = kerb + along * s
		var c: Vector2i = game.world_to_cell(p)
		if grid.in_bounds(c) and not grid.is_street(c) and grid.mat[grid.idx(c)] != D.Mat.BUILDING:
			out.append(p)
	if out.is_empty():
		out.append(kerb)
	return out


## Carrying: both figures go to the nearest piece still on the road (not one a ladder truck has), pick
## it up between them, carry it to its spot on the sidewalk and set it down; then the next.
func _carry_step(dt: float) -> void:
	if _carry == null or _carry.st != P.CARRIED:
		_carry = _next_piece()
		_phase = 0
		_pt = 0.0
		if _carry == null:
			_walk(sawyer, trunk + along * 0.6, dt, "idle", centre())
			_walk(helper, trunk - along * 0.6, dt, "idle", centre())
			return
		_carry.st = P.CARRIED
	var pc := _carry
	var go := pc.drop - pc.at
	go.y = 0.0
	go = go.normalized() if go.length() > 0.01 else along
	match _phase:
		0:  # walk to the two ends of the piece, the front one on the side of the sidewalk
			var a := _walk(sawyer, pc.at + go * HOLD, dt, "idle", pc.at)
			var b := _walk(helper, pc.at - go * HOLD, dt, "idle", pc.at)
			if a and b:
				_phase = 1
				_pt = 0.0
				_from = pc.node.global_position
		1:  # lift it to the hands, turned along the way to go
			_pt += dt
			var k := clampf(_pt / T_PICK, 0.0, 1.0)
			pc.node.global_position = _from.lerp(pc.at + Vector3(0.0, HANDS_Y, 0.0), k)
			pc.node.basis = _lie_basis(pc).slerp(_flat_basis(go), k).orthonormalized().scaled(pc.node.scale)
			if k >= 1.0:
				_phase = 2
		2:  # carry it to the sidewalk, one figure in front, one behind
			var mid: Vector3 = pc.node.global_position
			var to := Vector3(pc.drop.x, HANDS_Y, pc.drop.z) - mid
			to.y = 0.0
			var pace: float = D.FALLEN_CARRY_SPEED * (D.FALLEN_LOG_PACE if pc.model == "log" else 1.0)
			var step := minf(to.length(), pace * dt)
			if to.length() > 0.02:
				var dir := to.normalized()
				mid += dir * step
				pc.node.global_position = mid
				pc.node.basis = _flat_basis(dir).scaled(pc.node.scale)
				sawyer.global_position = Vector3(mid.x, 0.0, mid.z) + dir * HOLD
				helper.global_position = Vector3(mid.x, 0.0, mid.z) - dir * HOLD
				for f in [sawyer, helper]:
					f.basis = Basis.looking_at(dir)
					UnitKit.move_anim(f, "carry", pace)
			else:
				_phase = 3
				_pt = 0.0
				_from = pc.node.global_position
		3:  # set it down along the kerb
			_pt += dt
			var k := clampf(_pt / T_PICK, 0.0, 1.0)
			pc.node.global_position = _from.lerp(pc.drop, k)
			for f in [sawyer, helper]:
				UnitKit.play(f, "saw" if k < 1.0 else "idle")
			if k >= 1.0:
				pc.node.basis = pc.drop_basis.scaled(pc.node.scale)
				_carry = null
				set_down(pc)


## Unscaled basis of a piece carried along flat direction dir (a log along it).
func _flat_basis(dir: Vector3) -> Basis:
	return Basis(dir, Vector3.UP, dir.cross(Vector3.UP))


## The nearest free piece still lying on the road, or null. Logs a ladder truck working the tree can reach
## are left to it.
func _next_piece() -> Piece:
	var best: Piece = null
	var best_d := INF
	var from: Vector3 = sawyer.global_position if sawyer else trunk
	for pc: Piece in pieces:
		if pc.road and pc.st == P.LYING and loose(pc) and not (pc.model == "log" and _ladder_reaches(pc)):
			var d := from.distance_to(pc.at)
			if d < best_d:
				best_d = d
				best = pc
	return best


# ---------------------------------------------------------------- the ladder truck's sling

## Ladder trucks with their legs down (or going down) within LADDER_NEAR tiles of the tree, not packing up
## and not working another tree, take this tree on (work_fallen): they lift its pieces once their crew is
## in the basket. Their ladder jobs.
func _claim_ladders() -> Array:
	var out: Array = []
	var mid := centre()
	for v in game.transports:
		if not is_instance_valid(v) or v.get("ladder") == null or v.at_home or v.ladder.is_stowed():
			continue
		var job = v.job
		if job.job == job.Job.LEAVING or (job.work_fallen != null and job.work_fallen != self):
			continue
		var axis: Vector3 = job.axis_point()
		if Vector2(axis.x - mid.x, axis.z - mid.z).length() > LADDER_NEAR * game.TILE:
			continue
		job.work_fallen = self
		out.append(job)
	return out


## A ladder truck working this tree (see _claim_ladders) can reach piece pc.
func _ladder_reaches(pc: Piece) -> bool:
	for job in _claim_ladders():
		if job._lift_height(pc) >= 0.0:
			return true
	return false


## Freed pieces still on the road that nobody is moving (for the ladder truck): only the logs while a crew
## works the tree (they carry the brush), every piece once no crew is here.
func liftable() -> Array:
	var out: Array = []
	if st != St.CUT:
		return out
	for pc: Piece in pieces:
		if pc.road and pc.st == P.LYING and loose(pc) and (crew == null or pc.model == "log"):
			out.append(pc)
	return out


## Ladder truck `by` hooks piece pc to its sling. False if it is no longer free.
func take(pc: Piece, by: Node3D) -> bool:
	if pc.st != P.LYING or st != St.CUT or not loose(pc):
		return false
	pc.st = P.LIFTED
	pc.by = by
	return true


## The ladder truck lets go of piece pc before it got to the sidewalk: it lands where it hangs.
func release(pc: Piece) -> void:
	if pc.st != P.LIFTED:
		return
	pc.st = P.LYING
	pc.by = null
	var p: Vector3 = pc.node.global_position
	pc.at = Vector3(p.x, 0.0, p.z)
	pc.road = grid.is_street(game.world_to_cell(pc.at))
	pc.node.global_position = pc.at
	if not pc.road:
		set_down(pc)


## Piece pc is on the sidewalk (set down by the crew or a ladder truck).
func set_down(pc: Piece) -> void:
	pc.st = P.ASIDE
	pc.by = null
	_check_open()


## A ladder truck has a piece on its sling.
func _lifting() -> bool:
	for pc: Piece in pieces:
		if pc.st == P.LIFTED:
			return true
	return false


## Nothing left on the road: it opens and the call pays.
func _check_open() -> void:
	if st != St.CUT or sawn < saw_need:
		return
	for pc: Piece in pieces:
		if pc.road and pc.st != P.ASIDE:
			return
	for b in blocked:
		grid.blocked_set.erase(b)
		grid.foot_set.erase(b)
	st = St.OPEN
	t = 0.0
	paid = true
	tasks.pack_props()
	tasks.show_icons(false)
	_end_crew_job()
	game.incident_dir.on_fallen_cleared(self)


func _place_badge() -> void:
	badge.visible = open()
	if badge.visible:
		var pulse := 1.0 + 0.12 * sin(Time.get_ticks_msec() / 1000.0 * 5.0)
		badge.global_position = tasks.badge_at()
		badge.scale = Vector3.ONE * pulse
