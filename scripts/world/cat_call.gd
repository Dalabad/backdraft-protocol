extends Node3D
## Cat in a tree (a "cat" alarm, Incidents node 1; see D.CAT_GIVE_UP and on). A cat sits high in a
## healthy tree near a road; a child stands under it, waving. Two ways to get it down:
## - A troop carrier's rescue crew sent to the tree (camera_input.send_to_cat): once they stand on
##   or next to the tree tile, still, they put up a short ladder; one foots it, the other climbs,
##   takes the cat and carries it down to the child. Their own model hides meanwhile (two
##   ladder_hand figures do the work); a new order to the crew stops the job and the cat stays up.
## - The ladder truck in rescue mode: the cat is a "person waiting high up" for ladder_job.gd
##   (the inner class Cat has the fields and calls it reads), so the basket fetches it like a
##   person at a window; once the basket is down the child walks over and takes it from the basket.
## Got down: MONEY_CAT, the child walks off with the cat. Left alone for CAT_GIVE_UP seconds the
## cat climbs down the trunk by itself (no pay, no penalty). It meows until it is down, each call with
## one of two cats' voices. advance(dt) runs it every step.

const D = preload("res://scripts/core/game_data.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const DecoKit = preload("res://scripts/world/deco_kit.gd")
const MobileUnitScript = preload("res://scripts/units/mobile_unit.gd")
const VictimScript = preload("res://scripts/units/victim.gd")

enum St { WAITING, CREW, BASKET, CLIMB_DOWN, LEAVING, DONE, FETCH }

## The ladder of a crew rescue: rails and rungs (practice_yard.gd look), length from the tree.
const RUNG_STEP := 0.3
const LADDER_W := 0.4
## Crew rescue timeline (seconds from the start): ladder up, climb, take the cat, climb down,
## carry it to the child, hand it over, ladder down.
const T_RAISE := 1.2
const CLIMB_PACE := 0.55   # seconds per unit climbed (up or down the ladder)
const LADDER_PITCH := 1.22  # 70 degrees: how steep the crew stands the ladder
const T_GRAB := 0.6
const T_WALK := 1.4
const T_HAND := 0.5
const T_LOWER := 1.0
const CLIMBER_OUT := 0.24  # the climber stands this far off the ladder (toward the road)
const FEET_BELOW_CAT := 0.85  # where the climber's feet stop under the cat
const HANDS_UP := 0.62     # the climber's hands above the feet (the cat rides there)
const CAT_DOWN_TIME := 2.5  # climbing down the trunk by itself
const LEAVE_TIME := 4.0    # the child walks off with the cat, then the call is gone
const WALK_SPEED := 0.55   # the child's pace, units per second
const FETCH_SPEED := 0.9   # the child hurrying over to the ladder truck's basket, units per second
const VOICES := ["meow_a", "meow_b"]
const MEOW_GAP := Vector2(6.0, 14.0)  # seconds between two meows
const CHILD_HANDS := 0.42  # height of the child's arms, where the cat rides

var game: Node
var voice: String = VOICES.pick_random()  # which cat this is, for the whole call
var _meow_left := 1.5
var tile := Vector2i.ZERO   # the tree's tile
var tree: Node3D            # the vegetation tree the cat is in
var face := Vector3.RIGHT   # flat unit vector from the trunk toward the road
## Flat unit vector from the trunk to the crew's ladder: mostly along the road, a little toward it,
## so a carrier parked at the kerb in front of the tree doesn't hide the ladder.
var lean := Vector3.RIGHT
var trunk := Vector3.ZERO   # world point at the foot of the trunk
var height := 1.5           # the tree's height, units
var radius := 0.6           # the crown's radius, units
var seat := Vector3.ZERO    # where the cat sits (world)
var st: int = St.WAITING
var waited := 0.0           # seconds the cat has been up there
var t := 0.0                # seconds into the current step
var paid := false           # got down by a crew or the ladder truck
var cat: Cat
var child: Node3D
var badge: Sprite3D         # cat badge over the tree while it waits, on top of the beacon
var beam: MeshInstance3D    # the victims' light column, standing on the crown
var marker: MeshInstance3D  # the victims' pulsing ring at the column's foot
var crew: Node3D = null     # rescue crew working the ladder
var crew_cell := Vector2i.ZERO
var ladder: Node3D
var footer: Node3D
var climber: Node3D
var _foot := Vector3.ZERO   # the ladder's foot (world)
var _pitch := 1.2           # its angle up from the ground, radians
var _length := 1.4
var _climb_to := 0.5        # along the ladder: where the climber's feet stop
var _t_climb := 2.0         # seconds up (and down) the ladder
var _from := Vector3.ZERO   # the cat's start for the current move
var _fetch_to := Vector3.ZERO  # FETCH: where the child stands to take the cat from the basket (world, ground)
var handover := false       # FETCH: the basket is down, the cat may hop over


## The cat: what ladder_job.gd reads of a person waiting high up (cell, storey, window, window_face,
## body, held, st, carried_by, needs_ladder, _update_label), plus where the basket lets it out.
class Cat extends Node3D:
	var incident  # the cat_call.gd it belongs to
	var cell := Vector2i.ZERO
	var storey := 1
	var window := Vector3.ZERO
	var window_face := Vector3.ZERO
	var body: Node3D
	var held := false
	var st := 0
	var carried_by: Node3D = null

	## Up the tree, nobody on the way to it.
	func needs_ladder() -> bool:
		return incident.st == incident.St.WAITING and not held

	func is_active() -> bool:
		return needs_ladder()

	func _update_label() -> void:
		pass

	## In the basket on its way down: the child runs to `spot` (world, where the basket's flap lands).
	func call_child(spot: Vector3) -> void:
		incident.fetch_from(spot)

	## The basket is down, flap open: the child may take it.
	func hand_over() -> void:
		incident.handover = true

	## The child has it: it may leave the basket's count.
	func picked_up() -> bool:
		return incident.st == incident.St.LEAVING or incident.st == incident.St.DONE


func setup(g: Node, c: Vector2i, tr: Node3D, road: Vector2i) -> void:
	game = g
	tile = c
	tree = tr
	trunk = Vector3(tr.position.x, 0.0, tr.position.z)
	var d: Vector3 = game.cell_to_world(road) - game.cell_to_world(c)
	face = Vector3(d.x, 0.0, d.z).normalized()
	var side := face.cross(Vector3.UP)
	lean = (side * 0.85 + face * 0.5).normalized()
	var mi := tr as MeshInstance3D
	if mi and mi.mesh:
		var box: AABB = mi.mesh.get_aabb()
		height = box.end.y * tr.scale.y
		radius = maxf(box.size.x, box.size.z) * 0.5 * tr.scale.x
	seat = _crown_shoulder(tr) - lean * 0.06
	cat = Cat.new()
	cat.incident = self
	cat.cell = c
	cat.window = seat
	cat.window_face = lean
	cat.body = DecoKit.make("cat")
	cat.body.scale = Vector3.ONE * D.CAT_SCALE
	cat.add_child(cat.body)
	cat.position = seat
	_face_cat(lean)
	add_child(cat)
	child = UnitKit.make_rigged(UnitKit.CIVILIANS[g.rng.randi_range(0, UnitKit.CIVILIANS.size() - 1)], g.make_mat(Color(0.95, 0.3, 0.3)))
	child.scale = Vector3.ONE * 0.62
	var to_child := (-side * 0.8 + face * 0.6).normalized()  # the other side of the tree from the ladder
	child.position = trunk + to_child * (radius + 0.5)  # clear of the crown, in view from above
	child.basis = Basis.looking_at(-to_child).scaled(child.scale)
	UnitKit.play(child, "wave")
	add_child(child)
	_build_beacon()
	_place_badge()


## The same beacon as a victim who needs saving (victim.gd), so the tree is found as easily as
## a window: a light column over the crown, a pulsing ring at its foot and a badge on top, here
## with a cat's face in place of the waving person.
func _build_beacon() -> void:
	var r: Dictionary = VictimScript.shared_parts()
	beam = _beacon_part(r.beam_mesh, r.beam_mat)
	marker = _beacon_part(r.ring_mesh, r.ring_mat)
	badge = Sprite3D.new()
	badge.layers = D.LABEL_LAYER
	badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge.no_depth_test = true
	badge.shaded = false
	badge.render_priority = 10
	badge.texture = _badge_tex()
	badge.pixel_size = VictimScript.BADGE_SIZE / float(badge.texture.get_width())
	add_child(badge)


func _beacon_part(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m


## The victims' badge frame (cream disc, ink outline, rescue-red ring) around an orange cat's face.
const BADGE_SVG := VictimScript.BADGE_FRAME + """<g stroke="#1a1020" stroke-width="3.5" stroke-linejoin="round" stroke-linecap="round">
<path d="M38 58 L41 28 L60 44 Z M90 58 L87 28 L68 44 Z" fill="#ff9a33"/>
<path d="M44 50 L45 37 L54 45 Z M84 50 L83 37 L74 45 Z" fill="#ffc7c0" stroke="none"/>
<ellipse cx="64" cy="66" rx="29" ry="24" fill="#ff9a33"/>
<path d="M58 74 L70 74 L64 80 Z" fill="#e8251a" stroke-width="2"/>
<path d="M64 80 L64 84 M30 72 L46 75 M30 82 L46 79 M98 72 L82 75 M98 82 L82 79" fill="none" stroke-width="2.5"/>
</g>
<circle cx="53" cy="63" r="4.5" fill="#1a1020"/>
<circle cx="75" cy="63" r="4.5" fill="#1a1020"/>
</svg>"""
static var _badge: Texture2D


static func _badge_tex() -> Texture2D:
	if _badge == null:
		var img := Image.new()
		img.load_svg_from_string(BADGE_SVG, 1.0)
		img.generate_mipmaps()
		_badge = ImageTexture.create_from_image(img)
	return _badge


## Where a carrier is sent: a tile two along the road from the tree on the child's side, so it parks
## clear of the tree and the ladder (the crew walks the rest); the tree's own tile if there is none.
func van_spot() -> Vector2i:
	var side := face.cross(Vector3.UP)
	var dir := Vector2i(roundi(side.x), roundi(side.z))
	if dir == Vector2i.ZERO:
		return tile
	for n in [2, 1]:
		var c: Vector2i = tile - dir * n
		if game.grid.in_bounds(c) and game.grid.mat[game.grid.idx(c)] != D.Mat.BUILDING:
			return c
	return tile


## Where a ladder truck is sent: the road tile (no junction, no hydrant) within 3 tiles of the tree
## nearest a point out on the cat's side of the crown, so the ladder reaches the cat from the front
## instead of through the crown; the tree's own tile if there is none.
func ladder_spot() -> Vector2i:
	var g = game.grid
	var want: Vector3 = seat + lean * game.TILE * 1.5
	var best := tile
	var best_d := INF
	for y in range(tile.y - 3, tile.y + 4):
		for x in range(tile.x - 3, tile.x + 4):
			var c := Vector2i(x, y)
			if not g.in_bounds(c) or g.mat[g.idx(c)] != D.Mat.ROAD or g.is_junction(c) or g.water_at.has(c) \
					or g.lot_set.has(c):
				continue
			var p: Vector3 = game.cell_to_world(c)
			var d := Vector2(p.x - want.x, p.z - want.z).length()
			if d < best_d:
				best_d = d
				best = c
	return best


## The cat's perch: the crown's vertex highest up and furthest out toward the ladder side (the upper
## shoulder of the crown), so it sits on the foliage in view, not inside it. World point.
func _crown_shoulder(tr: Node3D) -> Vector3:
	var mi := tr as MeshInstance3D
	var fallback := trunk + lean * radius * 0.35 + Vector3(0.0, height * 0.86, 0.0)
	if mi == null or mi.mesh == null:
		return fallback
	var best := fallback
	var best_score := -INF
	for k in mi.mesh.get_surface_count():
		var verts: PackedVector3Array = mi.mesh.surface_get_arrays(k)[Mesh.ARRAY_VERTEX]
		for v in verts:
			var w: Vector3 = tr.transform * v
			if w.y < height * 0.55:
				continue
			var out := Vector3(w.x - trunk.x, 0.0, w.z - trunk.z).dot(lean)
			var score := w.y + 0.8 * out
			if score > best_score:
				best_score = score
				best = w
	return best


## Where the call shows on the job bar and the edge arrows.
func centre() -> Vector3:
	return trunk + Vector3(0.0, height * 0.5, 0.0)


## Still waiting for help (the job bar's card, the tap target).
func open() -> bool:
	return st == St.WAITING


## 0 = waiting, 1 = got down (the job bar's progress).
func progress() -> float:
	match st:
		St.WAITING:
			return 0.0
		St.CREW:
			return clampf(t / _crew_total(), 0.0, 0.95)
		St.BASKET:
			return 0.5
		St.FETCH:
			return 0.9
	return 1.0


func _process(delta: float) -> void:
	if not game.manual_step and game.is_playing():
		advance(delta)


## One step of the call. Called per frame, or directly by the test runner (main.step).
func advance(dt: float) -> void:
	t += dt
	if st != St.LEAVING and st != St.DONE:
		_meow(dt)
	match st:
		St.WAITING:
			if cat.held:
				st = St.BASKET  # the ladder truck's basket has it
				t = 0.0
				_place_badge()
				return
			_idle(dt)
			if _basket_coming():
				return  # the ladder truck is reaching for it
			waited += dt
			if waited >= D.CAT_GIVE_UP:
				_start_climb_down()
				return
			_look_for_crew()
		St.CREW:
			_crew_step()
		St.BASKET:
			if not is_instance_valid(cat.carried_by) or not cat.held:
				if st == St.BASKET and not paid:  # the truck dropped the job: back up the tree
					cat.held = false
					cat.carried_by = null
					cat.position = seat
					st = St.WAITING
		St.FETCH:
			_fetch_step(dt)
		St.CLIMB_DOWN:
			var k := clampf(t / CAT_DOWN_TIME, 0.0, 1.0)
			cat.position = _from.lerp(child.position.lerp(trunk, 0.25), smoothstep(0.0, 1.0, k))
			if k >= 1.0:
				got_down(false)
		St.LEAVING:
			var side := face.cross(Vector3.UP)
			child.position += side * WALK_SPEED * dt
			child.basis = Basis.looking_at(side).scaled(child.scale)
			UnitKit.move_anim(child, "walk", WALK_SPEED * 1.2)
			cat.position = child.position + Vector3(0.0, 0.42, 0.0) - side * 0.05
			_face_cat(side)
			if t >= LEAVE_TIME:
				st = St.DONE
				game.incident_dir.on_cat_call_done(self)
	_place_badge()


## The ladder truck's basket has the cat and comes down: the child runs to `spot`, where the basket
## lands, and takes the cat once it is down (hand_over).
func fetch_from(spot: Vector3) -> void:
	if st != St.BASKET and not (st == St.WAITING and cat.held):
		return
	handover = false
	_fetch_to = Vector3(spot.x, 0.0, spot.z)
	st = St.FETCH
	t = 0.0
	_from = cat.position


## FETCH: the child hurries to where the basket lands, waits for it, then the cat hops from the basket
## into their arms (paid).
func _fetch_step(dt: float) -> void:
	var to := _fetch_to - child.position
	to.y = 0.0
	if to.length() > 0.02:
		child.position += to.normalized() * minf(to.length(), FETCH_SPEED * dt)
		child.basis = Basis.looking_at(to.normalized()).scaled(child.scale)
		UnitKit.move_anim(child, "walk", FETCH_SPEED * 1.2)
		t = 0.0
		_from = cat.position
		return
	if not handover:
		UnitKit.play(child, "wave")  # waiting for the basket to come down
		t = 0.0
		_from = cat.position
		return
	UnitKit.play(child, "idle")
	var hands: Vector3 = child.position + Vector3(0.0, CHILD_HANDS, 0.0)
	var k := clampf(t / T_HAND, 0.0, 1.0)
	cat.position = _from.lerp(hands, smoothstep(0.0, 1.0, k)) + Vector3(0.0, sin(k * PI) * 0.15, 0.0)
	if k >= 1.0:
		got_down(true)


## The cat is down with the child: by a crew or the ladder truck (paid), or by itself.
func got_down(rescued: bool) -> void:
	if st == St.LEAVING or st == St.DONE:
		return
	paid = rescued
	cat.held = false
	cat.carried_by = null
	_end_crew_job()
	st = St.LEAVING
	t = 0.0
	UnitKit.play(child, "idle")
	game.incident_dir.on_cat_down(self)


# ---------------------------------------------------------------- waiting

func _meow(dt: float) -> void:
	_meow_left -= dt
	if _meow_left <= 0.0:
		_meow_left = randf_range(MEOW_GAP.x, MEOW_GAP.y)
		game.audio.play_at(voice, cat.global_position, -4.0, randf_range(0.96, 1.04))


## Up there: a small bob and turn now and then, the badge pulsing over it.
func _idle(_dt: float) -> void:
	var s := Time.get_ticks_msec() / 1000.0
	cat.position = seat + Vector3(0.0, absf(sin(s * 2.2)) * 0.02, 0.0)
	cat.body.rotation.y = sin(s * 0.7) * 0.5


func _place_badge() -> void:
	badge.visible = st == St.WAITING
	beam.visible = badge.visible
	marker.visible = badge.visible
	if not badge.visible:
		return
	# Paced like the victims' beacon (victim._pulse): the column breathes, the ring swells, the badge bobs.
	var s := Time.get_ticks_msec() / 1000.0
	var p := 0.5 + 0.5 * sin(s * 4.0)
	var top := trunk + Vector3(0.0, height, 0.0)
	beam.scale = Vector3(1.0, VictimScript.BEACON_HEIGHT, 1.0)
	beam.position = top + Vector3(0.0, VictimScript.BEACON_HEIGHT * 0.5, 0.0)
	beam.set_instance_shader_parameter("pulse", 0.7 + 0.3 * p)
	marker.position = top + Vector3(0.0, 0.08, 0.0)
	marker.scale = Vector3.ONE * (0.85 + 0.3 * p)
	badge.position = top + Vector3(0.0, VictimScript.BEACON_HEIGHT + VictimScript.BADGE_SIZE * 0.5 + sin(s * 3.9) * 0.08, 0.0)


func _face_cat(dir: Vector3) -> void:
	cat.body.rotation = Vector3(0.0, atan2(-dir.x, -dir.z), 0.0)  # the kit's cat faces -Z


## A rescue crew standing still on or next to the tree tile, with nothing else to do, starts.
func _look_for_crew() -> void:
	for u in game.units:
		if not is_instance_valid(u) or u.kind != MobileUnitScript.Kind.CREW or not u.alive:
			continue
		if u.riding != null or u.boarding != null or u.get("carrying") != null or u.get("target_victim") != null:
			continue
		if not u.path.is_empty() or maxi(absi(u.cell.x - tile.x), absi(u.cell.y - tile.y)) > 1:
			continue
		_start_crew_job(u)
		return


## A ladder truck is on its way to the cat, or its basket is reaching for it.
func _basket_coming() -> bool:
	for v in game.transports:
		if is_instance_valid(v) and v.get("job") != null and (v.job.person == cat or v.job.work_victim == cat):
			return true
	return false


func _start_climb_down() -> void:
	st = St.CLIMB_DOWN
	t = 0.0
	_from = cat.position
	game.callout(tr("radio.cat.climbed_down"), "t_cat", null, centre())


# ---------------------------------------------------------------- the crew's ladder

func _crew_total() -> float:
	return T_RAISE + _t_climb + T_GRAB + _t_climb + T_WALK + T_HAND + T_LOWER


func _start_crew_job(u: Node3D) -> void:
	crew = u
	crew_cell = u.cell
	st = St.CREW
	t = 0.0
	crew.site_job = ["t_cat", "status.rescuing_cat"]
	if crew.model:
		crew.model.visible = false
	# The ladder leans on the crown just under the cat, its foot out past the crown's edge.
	var top := seat - lean * 0.1 - Vector3(0.0, 0.45, 0.0)
	var top_out := Vector2(top.x - trunk.x, top.z - trunk.z).length()
	var run := maxf(top.y / tan(LADDER_PITCH), radius + 0.25 - top_out)
	_foot = Vector3(top.x, 0.0, top.z) + lean * run
	_pitch = atan2(top.y, run)
	_length = Vector2(run, top.y).length()
	_climb_to = clampf((seat.y - FEET_BELOW_CAT) / sin(_pitch), 0.2, _length - 0.4)
	_t_climb = maxf(1.2, _climb_to * CLIMB_PACE)
	ladder = _make_ladder(_length)
	ladder.position = _foot + Vector3(0.0, 0.03, 0.0)
	ladder.rotation = Vector3(0.0, atan2(lean.z, -lean.x), 0.0)  # local +X toward the trunk
	add_child(ladder)
	var mat: Material = game.make_mat(Color(0.95, 0.95, 0.95))
	footer = UnitKit.make_rigged("ladder_hand", mat)
	climber = UnitKit.make_rigged("ladder_hand", mat)
	for f in [footer, climber]:
		f.basis = Basis.looking_at(-lean)
		add_child(f)
	footer.position = _foot + lean * 0.45
	climber.position = _foot + lean * 0.45 + lean.cross(Vector3.UP) * 0.45
	game.callout(tr("radio.cat.ladder_up"), "t_cat", crew, centre())


## A crew rescue frame: everything placed from the time into the job (t).
func _crew_step() -> void:
	if not _crew_still_here():
		_end_crew_job()
		st = St.WAITING
		cat.position = seat
		game.callout(tr("radio.cat.crew_left"), "t_cat", null, centre())
		return
	var a := T_RAISE
	var b := a + _t_climb
	var c := b + T_GRAB
	var d := c + _t_climb
	var e := d + T_WALK
	var f := e + T_HAND
	var g := f + T_LOWER
	var up := Vector3.UP
	var along := -lean  # the ladder runs from its foot toward the trunk
	# The ladder: raised, standing, lowered.
	var th := _pitch * smoothstep(0.0, a, t)
	if t >= f:
		th = _pitch * (1.0 - smoothstep(f, g, t))
	ladder.rotation.z = th
	UnitKit.play(footer, "brace" if t >= a and t < f else "raise", 1.0 if t >= a and t < f else (0.7 if t < a or t >= f else 0.0))
	# The climber: up, take the cat, down, carry it to the child.
	var climb := -1.0
	if t < a:
		UnitKit.play(climber, "idle")
	elif t < b:
		climb = lerpf(0.0, _climb_to, (t - a) / _t_climb)
		UnitKit.play(climber, "climb", 1.0)
	elif t < c:
		climb = _climb_to
		UnitKit.play(climber, "climb", 0.0)
	elif t < d:
		climb = lerpf(_climb_to, 0.0, (t - c) / _t_climb)
		UnitKit.play(climber, "climb", -1.0)
	var start := _foot + lean * CLIMBER_OUT
	if climb >= 0.0:
		var on := _foot + along * climb * cos(_pitch) + up * climb * sin(_pitch) + lean * CLIMBER_OUT
		climber.position = start.lerp(on, clampf(climb / 0.3, 0.0, 1.0))
		climber.basis = Basis.looking_at(along)
	elif t >= d and t < e:
		var to := child.position - (child.position - start).normalized() * 0.45
		climber.position = start.lerp(to, smoothstep(d, e, t))
		var dir := to - start
		dir.y = 0.0
		if dir.length() > 0.01:
			climber.basis = Basis.looking_at(dir.normalized())
		UnitKit.move_anim(climber, "walk", 0.8)
	elif t >= e:
		UnitKit.play(climber, "idle")
	# The cat: up the tree, into the climber's hands, then the child's arms.
	var hands := climber.position + up * HANDS_UP - climber.basis.z * 0.18
	if t < b:
		_idle(0.0)
	elif t < c:
		cat.position = seat.lerp(hands, smoothstep(b, c, t))
	elif t < e + T_HAND * 0.5:
		cat.position = hands
		_face_cat(-climber.basis.z)
	else:
		var at_child := child.basis.z.normalized() * -0.08  # in front of the child (models face -Z)
		cat.position = child.position + Vector3(0.0, 0.42, 0.0) + at_child
		_face_cat(-child.basis.z)
	if t >= g:
		got_down(true)


func _crew_still_here() -> bool:
	if crew == null or not is_instance_valid(crew) or crew.is_queued_for_deletion() or not crew.alive:
		return false
	return crew.cell == crew_cell and crew.path.is_empty() and crew.riding == null and crew.boarding == null \
		and crew.get("target_victim") == null


## The ladder and the two figures go; the crew's own model shows again.
func _end_crew_job() -> void:
	for n in [ladder, footer, climber]:
		if n != null and is_instance_valid(n):
			n.queue_free()
	ladder = null
	footer = null
	climber = null
	if crew != null and is_instance_valid(crew):
		crew.site_job = []
		if crew.model:
			crew.model.visible = true
	crew = null


## A ladder `length_u` long, its foot at the origin, lying along +X; rotation.z raises it.
func _make_ladder(length_u: float) -> Node3D:
	var lad := Node3D.new()
	var alu: Material = game.make_mat(Color(0.78, 0.8, 0.84))
	for z in [-LADDER_W * 0.5, LADDER_W * 0.5]:
		_box(lad, Vector3(length_u, 0.05, 0.05), Vector3(length_u * 0.5, 0.0, z), alu)
	var n := int(length_u / RUNG_STEP)
	for i in n:
		_box(lad, Vector3(0.04, 0.04, LADDER_W), Vector3(0.15 + i * RUNG_STEP, 0.0, 0.0), alu)
	return lad


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)
