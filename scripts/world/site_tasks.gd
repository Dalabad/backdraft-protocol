extends RefCounted
## A call's shared task list (a gas leak's evacuation, valve and cones; see gas_leak.gd). Every crew on
## foot near the site with nothing else to do takes the next free task it can do, in list order, walks to
## the task's tile and works there until the task is done; no two crews take the same task. Crews from the
## same vehicle or from different ones are treated alike. A crew that is sent elsewhere (or lost, or boxed
## in) gives its task back to the list; a crew the player sends onto a task's tile takes that task (claim).
## Workers: a troop carrier's rescue crew (any task), and an engine's hand-line crew standing by with no
## fire to hit (tasks marked any_crew; with nothing to spray they walk past their hose reach, the line
## following them).
## A task with a work_anim shows its work: while a crew works on it, the crew's own model hides and two
## ladder_hand figures stand in: one at work_reach metres from work_at, facing it and playing work_anim
## (with the kit model `tool` at work_at, turned to and fro in step with the animation), the other
## standing by. The owner calls step(dt) every step and reads the tasks finished in that step from its
## result.

const D = preload("res://scripts/core/game_data.gd")
const Icons = preload("res://scripts/ui/icons.gd")
const RescueCrewScript = preload("res://scripts/units/rescue_crew.gd")
const AttackCrewScript = preload("res://scripts/units/attack_crew.gd")
const UnitKit = preload("res://scripts/world/unit_kit.gd")
const ConeLamp = preload("res://scripts/fx/cone_lamp.gd")
const VictimScript = preload("res://scripts/units/victim.gd")

const BUSY_META := "site_busy"  # set on a crew another job holds (a fallen tree's sawing crew): no tasks for it
const STUCK_TIME := 1.5   # seconds a worker may stand still off its task's tile before it gives the task back
const RETRY_TIME := 4.0   # seconds before a worker that could not walk to a task tries that task again
const ICON_GAP := 0.62    # units between the task icons over the site
const ICON_PIXEL := 0.0075
const BADGE_ICON := 68    # px of the call's icon on its 128 px badge disc: inside the red ring
const BADGE_LIFT := 1.4   # metres from the task icons up to the middle of the call's badge: clear of them at full pulse
const BADGE_CLEAR := 1.4  # screen-plane metres from a victim's badge up to the middle of the call's badge
const CONE_EDGE := 0.42             # a cone row stands this far out from the middle of its end tiles, in tiles
const CONE_ACROSS := [-0.28, 0.28]  # two cones across each tile, at these offsets, in tiles
const LAMP_STEP := 0.14  # share of a flash cycle between one cone's warning lamp and the next one's
## The worker's status text (mobile_unit.site_job) for a task, by the task's icon.
const WORK_TEXT := {"cone": "status.setting_cones", "pump": "status.placing_pump", "w_valve": "status.water_off", "valve": "status.gas_off",
	"person": "status.getting_people_out"}
const TOOL_SWEEP := 0.35  # radians a work tool turns each way about work_at (make_units_kit.py "wrench")


## One job on the list.
class Task extends RefCounted:
	var id := ""
	var icon := ""
	var cell := Vector2i.ZERO   # where the worker stands to do it
	var need := 1.0             # seconds of work
	var t := 0.0                # seconds of work done
	var any_crew := true        # false: rescue crews only (evacuation)
	var engine_only := false    # true: an engine's hand-line crew only (gear only the engines carry: a pump)
	var done := false
	var cancelled := false
	var by: Node3D = null       # the crew doing it (walking there or at work)
	var stuck := 0.0            # seconds `by` has stood still off the task's tile
	var sprite: Sprite3D = null
	var tick: Sprite3D = null
	var props: Array = []       # what the work puts out (cones): shown one by one as it goes on
	var work_anim := ""         # the worker figure's animation (ladder_hand), "" for no work figures
	var work_at := Vector3.ZERO     # world point the work is done at (a valve's nut)
	var work_from := Vector3.FORWARD  # flat unit direction from work_at toward where the worker stands
	var work_reach := 0.7       # metres from work_at to the worker
	var tool := ""              # kit model of the tool at work_at ("" for none)
	var figures: Array = []     # [worker, helper, tool] while a crew is at work on it
	var hidden: Node3D = null   # the crew whose own model is hidden meanwhile
	var shown_on: Node3D = null # the crew whose site_job shows this task (see _show_job)

	func open() -> bool:
		return not done and not cancelled

	func working() -> bool:
		return by != null and is_instance_valid(by) and by.cell == cell and by.path.is_empty()


var game: Node
var tasks: Array = []          # Task, in priority order
var _skip := {}                # "<unit id>/<task id>" -> seconds before that unit tries that task again
var _icons: Node3D             # the row of task pictures over the site (null in tests without a world)
var _parent: Node3D            # the owner's node: the icons and the work figures go under it
var _icon_at := Vector3.ZERO


func _init(g: Node) -> void:
	game = g


## Add a task; its picture joins the row over the site (see make_icons).
func add(id: String, icon: String, cell: Vector2i, need: float, any_crew := true, engine_only := false) -> Task:
	var tk := Task.new()
	tk.id = id
	tk.icon = icon
	tk.cell = cell
	tk.need = need
	tk.any_crew = any_crew
	tk.engine_only = engine_only
	tasks.append(tk)
	return tk


func get_task(id: String) -> Task:
	for tk: Task in tasks:
		if tk.id == id:
			return tk
	return null


func is_done(id: String) -> bool:
	var tk := get_task(id)
	return tk != null and tk.done


## No task is left to do (done or taken off the list).
func all_done() -> bool:
	return not tasks.any(func(tk): return tk.open())


## Take task `id` off the list (its picture goes); its worker is free again.
func cancel(id: String) -> void:
	var tk := get_task(id)
	if tk == null or not tk.open():
		return
	tk.cancelled = true
	_release(tk)
	_end_work(tk)
	_show_job(tk)
	if tk.sprite:
		tk.sprite.visible = false


## Share of the tasks (not cancelled) done, 0 to 1.
func progress() -> float:
	var n := 0
	var done := 0.0
	for tk: Task in tasks:
		if tk.cancelled:
			continue
		n += 1
		done += 1.0 if tk.done else clampf(tk.t / tk.need, 0.0, 1.0) * 0.9
	return done / n if n > 0 else 1.0


## Task tk puts out a row of cones across road tiles `tiles`, on their edge toward flat direction `out`
## and `push` metres further out (under `parent`): they appear one by one as the work goes on (see step)
## and stay until pack_props.
func add_cones(tk: Task, parent: Node3D, tiles: Array, out: Vector3, push := 0.0) -> void:
	var accent: Material = game.make_mat(Color(1.0, 0.45, 0.05))
	var across := out.cross(Vector3.UP)
	for c: Vector2i in tiles:
		var mid: Vector3 = game.cell_to_world(c) + out * (CONE_EDGE * game.TILE + push)
		for off in CONE_ACROSS:
			var cone := UnitKit.make("traffic_cone", accent)
			parent.add_child(cone)
			var p: Vector3 = mid + across * (off * game.TILE)
			cone.global_position = Vector3(p.x, 0.0, p.z)
			cone.rotation.y = game.rng.randf_range(-0.4, 0.4)
			cone.visible = false
			ConeLamp.add(game, cone, tk.props.size() * LAMP_STEP)
			tk.props.append(cone)



## The call is over: every task's cones are packed up.
func pack_props() -> void:
	for tk: Task in tasks:
		_end_work(tk)
		for n in tk.props:
			if is_instance_valid(n):
				n.visible = false
		tk.props.clear()


## The crews at work on the list (walking to a task or doing it).
func workers() -> Array:
	var out: Array = []
	for tk: Task in tasks:
		if tk.open() and tk.by != null and is_instance_valid(tk.by):
			out.append(tk.by)
	return out


## Crew u is on its way to or at work on a task of this list.
func has_worker(u: Node3D) -> bool:
	return workers().has(u)


## The player sent crew u onto task tk's tile: u takes it over (from any crew that had it) and leaves any
## other task it had. False if u cannot do it.
func claim(tk: Task, u: Node3D) -> bool:
	if tk == null or not tk.open() or not can_do(u, tk):
		return false
	for other: Task in tasks:
		if other.by == u and other != tk:
			_release(other)
	if tk.by != null and tk.by != u:
		_release(tk)
	tk.by = u
	tk.stuck = 0.0
	return true


## A free task waits that crew u can do and may try now (another job leaves u to the list).
func wants(u: Node3D) -> bool:
	for tk: Task in tasks:
		if tk.open() and tk.by == null and can_do(u, tk) and not _skip.has("%d/%s" % [u.get_instance_id(), tk.id]):
			return true
	return false


## Crew u may do task tk: a rescue crew any task but an engine_only one, a hand-line crew an any_crew or
## engine_only task.
func can_do(u: Node3D, tk: Task) -> bool:
	if u is RescueCrewScript:
		return not tk.engine_only
	if u is AttackCrewScript:
		return (tk.any_crew or tk.engine_only) and u.engine != null and is_instance_valid(u.engine)
	return false


## Crew u is on foot, standing still, with nothing else to do (no victim, no wreck, no grass fire, no
## fire in reach of its hand line).
static func idle(u: Node3D) -> bool:
	if u == null or not is_instance_valid(u) or u.is_queued_for_deletion() or not u.alive:
		return false
	if u.riding != null or u.boarding != null or not u.path.is_empty() or u.has_meta(BUSY_META):
		return false
	if u is RescueCrewScript:
		return u.carrying == null and u.target_victim == null and u.cutting == null and u.beating == null \
			and not u.returning
	if u is AttackCrewScript:
		var e: Node3D = u.engine
		return u.st == u.St.OUT and u.target.x < 0 and e != null and is_instance_valid(e) and e.path.is_empty() \
			and not e.is_packing()
	return false


## One step: workers that left give their tasks back, idle crews for which near(cell) is true take free
## tasks, and the work goes on. The tasks finished in this step.
func step(dt: float, near: Callable) -> Array:
	var finished: Array = []
	for k in _skip.keys():
		_skip[k] -= dt
		if _skip[k] <= 0.0:
			_skip.erase(k)
	for tk: Task in tasks:
		if tk.open() and tk.by != null:
			_check_worker(tk, dt)
	_hand_out(near)
	for tk: Task in tasks:
		if not tk.open() or not tk.working():
			continue
		tk.t += dt
		if tk.t >= tk.need:
			tk.done = true
			tk.by = null
			finished.append(tk)
	for tk: Task in tasks:
		var shown: int = tk.props.size() if tk.done else int(floor(tk.t / tk.need * tk.props.size()))
		for k in tk.props.size():
			tk.props[k].visible = k < shown
		_work_looks(tk)
		_show_job(tk)
	_place_icons()
	return finished


## The crew at work on task tk shows it above itself (mobile_unit.site_job); it goes once they stop.
func _show_job(tk: Task) -> void:
	var u: Node3D = tk.by if tk.open() and tk.working() else null
	if u == tk.shown_on:
		return
	var old := tk.shown_on
	if old != null and is_instance_valid(old) and not old.site_job.is_empty() and old.site_job[0] == tk.icon:
		old.site_job = []
	tk.shown_on = u
	if u != null:
		u.site_job = [tk.icon, WORK_TEXT.get(tk.icon, "status.working")]


# ---------------------------------------------------------------- the work figures

## Task tk's work figures: there while a crew works on it (see the header), gone otherwise.
func _work_looks(tk: Task) -> void:
	if tk.work_anim == "" or _parent == null:
		return
	if not (tk.open() and tk.working()):
		_end_work(tk)
		return
	if tk.hidden != tk.by:
		_end_work(tk)
		_start_work(tk)
	if tk.figures.size() < 3:
		return
	var ap := (tk.figures[0] as Node3D).get_node_or_null("Anim") as AnimationPlayer
	if ap == null or ap.current_animation == "" or ap.current_animation_length <= 0.0:
		return
	var ph := TAU * ap.current_animation_position / ap.current_animation_length
	(tk.figures[2] as Node3D).basis = Basis.looking_at(-tk.work_from).rotated(Vector3.UP, TOOL_SWEEP * sin(ph))


func _start_work(tk: Task) -> void:
	var u: Node3D = tk.by
	tk.hidden = u
	if u.model:
		u.model.visible = false
	var mat: Material = game.make_mat(Color(0.95, 0.95, 0.95))
	var from := Vector3(tk.work_from.x, 0.0, tk.work_from.z).normalized()
	var stand := tk.work_at + from * tk.work_reach
	stand.y = 0.0
	var worker := UnitKit.make_rigged("ladder_hand", mat)
	_parent.add_child(worker)
	worker.global_position = stand
	worker.basis = Basis.looking_at(-from)
	UnitKit.play(worker, tk.work_anim)
	var helper := UnitKit.make_rigged("ladder_hand", mat)
	_parent.add_child(helper)
	helper.global_position = stand + from * 0.15 + from.cross(Vector3.UP) * 0.75
	var look := tk.work_at - helper.global_position
	look.y = 0.0
	helper.basis = Basis.looking_at(look.normalized())
	UnitKit.play(helper, "idle")
	tk.figures = [worker, helper]
	if tk.tool != "":
		var t := UnitKit.make(tk.tool, mat)
		_parent.add_child(t)
		t.global_position = tk.work_at
		t.basis = Basis.looking_at(-from)
		tk.figures.append(t)


## The work figures go and the crew's own model shows again.
func _end_work(tk: Task) -> void:
	for n in tk.figures:
		if is_instance_valid(n):
			n.queue_free()
	tk.figures.clear()
	if tk.hidden != null and is_instance_valid(tk.hidden) and tk.hidden.model:
		tk.hidden.model.visible = true
	tk.hidden = null


## Task tk's worker is gone, sent elsewhere or boxed in: the task is free again.
func _check_worker(tk: Task, dt: float) -> void:
	var u: Node3D = tk.by
	if u == null or not is_instance_valid(u) or u.is_queued_for_deletion() or not u.alive or u.riding != null:
		_release(tk)
		return
	if u is RescueCrewScript and (u.carrying != null or u.target_victim != null or u.cutting != null or u.beating != null):
		_release(tk)
		return
	if not u.path.is_empty():
		tk.stuck = 0.0
		if u.path.back() != tk.cell:
			_release(tk)  # the player sent them somewhere else
		return
	if u.cell == tk.cell:
		tk.stuck = 0.0
		return
	tk.stuck += dt
	if tk.stuck >= STUCK_TIME:
		_skip["%d/%s" % [u.get_instance_id(), tk.id]] = RETRY_TIME
		_release(tk)


func _release(tk: Task) -> void:
	tk.by = null
	tk.stuck = 0.0


## Idle crews near the site take the first free task (in list order) each can do and walk there.
func _hand_out(near: Callable) -> void:
	var busy := {}
	for u in workers():
		busy[u] = true
	for u in game.units:
		if busy.has(u) or not idle(u) or not near.call(u.cell):
			continue
		for tk: Task in tasks:
			if not tk.open() or tk.by != null or not can_do(u, tk):
				continue
			if _skip.has("%d/%s" % [u.get_instance_id(), tk.id]):
				continue
			if u.cell != tk.cell and not _send(u, tk.cell):
				_skip["%d/%s" % [u.get_instance_id(), tk.id]] = RETRY_TIME
				continue
			tk.by = u
			tk.stuck = 0.0
			busy[u] = true
			break


## Walk crew u to tile c, quietly (no callout when there is no way; a hand-line crew past its hose reach).
func _send(u: Node3D, c: Vector2i) -> bool:
	return u._path_to({c: true}, true) and (not u.path.is_empty() or u.cell == c)


# ---------------------------------------------------------------- the pictures over the site

## The row of task pictures over world point `at` (each gets a tick once done), under `parent`.
func make_icons(parent: Node3D, at: Vector3) -> void:
	_parent = parent
	_icons = Node3D.new()
	parent.add_child(_icons)
	_icon_at = at
	for tk: Task in tasks:
		tk.sprite = _sprite(tk.icon, ICON_PIXEL)
		_icons.add_child(tk.sprite)
		tk.tick = _sprite("check", ICON_PIXEL * 0.6)
		tk.tick.modulate = Color(0.35, 1.0, 0.45)
		tk.tick.render_priority = 11
		tk.sprite.add_child(tk.tick)
		tk.tick.position = Vector3(0.18, -0.18, 0.0)
	_place_icons()


func _sprite(icon: String, px: float) -> Sprite3D:
	var s := Sprite3D.new()
	s.layers = D.LABEL_LAYER
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.no_depth_test = true
	s.render_priority = 10
	s.pixel_size = px
	s.texture = Icons.tex(icon, 64)
	return s


static var _badges := {}  # icon -> Texture2D, the call badges drawn so far


## The picture that marks a call on the map: `icon` on the victims' badge disc, at the same size, so every
## call is found as easily as a person waving for help. `art`: SVG shapes drawn on the disc in place of the
## icon, for an icon too flat to be made out at that size.
static func call_badge(icon: String, art := "") -> Sprite3D:
	var s := Sprite3D.new()
	s.layers = D.BADGE_LAYER
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.no_depth_test = true
	s.shaded = false
	s.render_priority = 10
	s.texture = badge_texture(icon, art)
	s.pixel_size = VictimScript.BADGE_SIZE / float(s.texture.get_width())
	return s


## The picture of such a badge (see call_badge).
static func badge_texture(icon: String, art := "") -> Texture2D:
	if not _badges.has(icon):
		var img := Image.new()
		img.load_svg_from_string(VictimScript.BADGE_FRAME + art + "</svg>", 1.0)
		img.convert(Image.FORMAT_RGBA8)
		if art == "":
			var pic := Icons.image(icon, BADGE_ICON)
			img.blend_rect(pic, Rect2i(Vector2i.ZERO, pic.get_size()), (img.get_size() - pic.get_size()) / 2)
		img.generate_mipmaps()
		_badges[icon] = ImageTexture.create_from_image(img)
	return _badges[icon]


## Where the task pictures over the site stand now (world); [] while they are hidden.
func icon_spots() -> Array:
	if _icons == null or not _icons.visible:
		return []
	return tasks.filter(func(tk): return not tk.cancelled).map(func(tk): return tk.sprite.global_position)


## Where the call's badge goes (world): over the row of task icons and, on screen, over the badges of those
## `people` who still show theirs.
func badge_at(people: Array = []) -> Vector3:
	var at := _icon_at + Vector3(0.0, BADGE_LIFT, 0.0)
	if game.camera == null:
		return at
	var up: Vector3 = game.camera.global_transform.basis.y
	for v in people:
		if is_instance_valid(v) and v.badge != null and v.badge.visible:
			var short: float = up.dot(v.badge.global_position - at) + BADGE_CLEAR
			if short > 0.0:
				at.y += short / up.y
	return at


## Show or hide the pictures over the site. Hidden, the call is over: a crew still shown at a task's work
## shows its own work again.
func show_icons(on: bool) -> void:
	if _icons:
		_icons.visible = on
	if not on:
		for tk: Task in tasks:
			if tk.shown_on != null and is_instance_valid(tk.shown_on) and not tk.shown_on.site_job.is_empty() \
					and tk.shown_on.site_job[0] == tk.icon:
				tk.shown_on.site_job = []
			tk.shown_on = null


## Lay the open and done tasks out in a row facing the camera; a task being worked on pulses.
func _place_icons() -> void:
	if _icons == null or not _icons.visible:
		return
	var shown: Array = tasks.filter(func(tk): return not tk.cancelled)
	var side := Vector3.RIGHT
	if game.camera:
		side = game.camera.global_transform.basis.x
	var pulse := 1.0 + 0.15 * sin(Time.get_ticks_msec() / 1000.0 * 6.0)
	for k in shown.size():
		var tk: Task = shown[k]
		tk.sprite.global_position = _icon_at + side * (k - (shown.size() - 1) * 0.5) * ICON_GAP
		tk.sprite.modulate = Color(1, 1, 1, 0.55) if tk.done else Color.WHITE
		tk.sprite.scale = Vector3.ONE * (pulse if tk.working() else 1.0)
		tk.tick.visible = tk.done
