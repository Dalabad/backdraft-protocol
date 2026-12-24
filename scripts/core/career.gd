extends RefCounted
## One save slot's career: its stars. Every shift earns stars; the lifetime total fills
## the big bar (never spent), the unspent ones are the skill-tree wallet.
##   slot_N.cfg [career] lifetime, spent, debug, kept, nodes, style, uniform
## nodes: skill tree node ids bought (D.TREES). style, uniform: the looks picked (Looks page).
## kept: big bar unlocks a slot from before stars already had (bays built, the district
## it plays), so it never loses them.
## A slot from before stars starts with one star per shift already played.
## debug: the debug modal changed this slot (its best scores are no longer kept).

const D = preload("res://scripts/core/game_data.gd")

var saves  # saves.gd
var lifetime := 0
var spent := 0
var debug_used := false
var kept: Array = []  # bar mark ids owned without the stars (old saves)
var nodes: Array = []  # skill tree node ids owned
var style := "today"  # station style picked (D.STATION_STYLES; needs the "paint" node)
var uniform := "black"  # crew uniform picked (D.UNIFORMS; needs the "uniforms" node)
## The tutorial gave its star with no save in the slot: the star and what it bought stay in memory
## until the first new game takes them over (main.gd new_game).
var unsaved := false
var ready_override := {}  # tests: node id -> true or false, as if that node were (or were not) in the game already
## Endless shift: stars earned so far, 5-minute blocks counted, and the losses
## (victims, buildings) when the current block began.
var shift_stars := 0
var blocks_done := 0
## Endless: each finished block's [stars, clean, victims lost, buildings lost in it]
## (stars 0 once the cap is reached).
var blocks: Array = []
## Lifetime stars when the shift began (the end card fills the bar from here).
var lifetime_at_start := 0
var _block_lost := Vector2i.ZERO


func setup(s) -> void:
	saves = s
	load_slot()


## Read the active slot.
func load_slot() -> void:
	unsaved = false
	var shifts := int(saves.get_value("meta", "shifts", 0))
	lifetime = maxi(0, int(saves.get_value("career", "lifetime", shifts)))
	spent = clampi(int(saves.get_value("career", "spent", 0)), 0, lifetime)
	debug_used = bool(saves.get_value("career", "debug", false))
	kept = Array(saves.get_value("career", "kept", []))
	nodes = Array(saves.get_value("career", "nodes", []))
	style = str(saves.get_value("career", "style", "today"))
	uniform = str(saves.get_value("career", "uniform", "black"))
	if int(saves.get_value("career", "lifetime", -1)) < 0 and shifts > 0:
		_keep_owned()  # a slot from before stars, played already


## An old slot keeps what it already has: its built bays and the district it plays.
func _keep_owned() -> void:
	kept.clear()
	var bays: Array = saves.get_value("station", "bays", [])
	for k in D.BAY_MARKS:
		if bays.size() > k:
			kept.append(D.BAY_MARKS[k])
	var district := str(saves.get_value("settings", "district", "elm"))
	if D.DISTRICT_MARKS.has(district):
		kept.append(D.DISTRICT_MARKS[district])
	# They have played with these already: keep them (free, ticked in the tree).
	for id in ["electric", "car_fire", "fuel_leak", "flag"]:
		if not id in nodes:
			nodes.append(id)


func save() -> void:
	if unsaved:
		return
	saves.set_values({"career/lifetime": lifetime, "career/spent": spent, "career/debug": debug_used,
		"career/kept": kept, "career/nodes": nodes, "career/style": style, "career/uniform": uniform})


# ---------------------------------------------------------------- looks

## The uniform the crews wear: the pick once Uniforms is bought, black + yellow before.
func uniform_worn() -> String:
	return uniform if has("uniforms") and D.UNIFORMS.has(uniform) else "black"


## The station style built: the pick once Station styles is bought, today's before.
func style_built() -> String:
	return style if has("paint") and D.STATION_STYLES.has(style) else "today"


## A look can be picked: kind "uniform" or "style". The default one always can.
func can_pick(kind: String, id: String) -> bool:
	if kind == "uniform":
		return D.UNIFORMS.has(id) and (id == "black" or has("uniforms"))
	return D.STATION_STYLES.has(id) and (id == "today" or has("paint"))


## Pick a look (Looks page). False if it isn't unlocked.
func pick(kind: String, id: String) -> bool:
	if not can_pick(kind, id):
		return false
	if kind == "uniform":
		uniform = id
	else:
		style = id
	save()
	return true


# ---------------------------------------------------------------- skill trees

## Crew training: how much better stat gets (1.0 = untrained). Speeds and amounts are
## multiplied by it, times divided. Veteran crews add a little on top of every stat,
## trained or not.
func mult(stat: String) -> float:
	var m: float = D.TRAINING[stat] if has(stat) else 1.0
	return m * (D.VETERAN_MULT if has("veteran") else 1.0)


## Longer hose: extra tiles of supply line.
func extra_hose() -> int:
	return D.TRAINING_HOSE_TILES if has("hose") else 0


## A skill tree node is owned.
func has(id: String) -> bool:
	return id in nodes


## Nodes owned in tree tree_id.
func tree_count(tree_id: String) -> int:
	var n := 0
	for t in D.TREES:
		if t.id == tree_id:
			for nd in t.nodes:
				if nd.id in nodes:
					n += 1
	return n


## Why node id can't be bought now: "" (it can), "owned", "soon" (not in the game
## yet), "before" (the node before it isn't owned), "stars" (wallet too small).
func unlock_block(id: String) -> String:
	var info := D.tree_node(id)
	if info.is_empty():
		return "soon"
	if has(id):
		return "owned"
	if not ready_override.get(id, info.node.get("ready", false)):
		return "soon"
	if info.k > 0 and not has(str(info.tree.nodes[info.k - 1].id)):
		return "before"
	if wallet() < int(info.cost):
		return "stars"
	return ""


var _any_unlock := false  # can_unlock_any's last answer, and what it was worked out from
var _any_unlock_for: Array = []


## A node of the skill trees can be bought right now. The star badges ask every frame, so the
## trees are only searched again once something the answer depends on has changed.
func can_unlock_any() -> bool:
	var now := [wallet(), nodes, ready_override]
	if now != _any_unlock_for:
		_any_unlock_for = now.duplicate(true)
		_any_unlock = _find_unlock()
	return _any_unlock


func _find_unlock() -> bool:
	if wallet() <= 0:
		return false
	for t in D.TREES:
		for k in t.nodes.size():
			# (only nodes next in line are worth the full check)
			if (k == 0 or has(str(t.nodes[k - 1].id))) and unlock_block(str(t.nodes[k].id)) == "":
				return true
	return false


## Buy node id with stars. False if it can't be bought (see unlock_block).
func unlock(id: String) -> bool:
	if unlock_block(id) != "":
		return false
	nodes.append(id)
	spent += int(D.tree_node(id).cost)
	save()
	return true


## A big bar unlock is open: its mark reached, or kept from before stars.
func has_mark(id: String) -> bool:
	if id in kept:
		return true
	var m := D.bar_mark(id)
	return not m.is_empty() and lifetime >= int(m.stars)


## Lifetime stars still missing until big bar unlock id opens; 0 = open.
func mark_left(id: String) -> int:
	if has_mark(id):
		return 0
	return maxi(1, int(D.bar_mark(id).get("stars", 0)) - lifetime)


## The bar marks passed going from `from` to `to` lifetime stars, in order.
static func marks_between(from: int, to: int) -> Array:
	var out := []
	for m in D.BAR_MARKS:
		if from < int(m.stars) and int(m.stars) <= to:
			out.append(m)
	return out


## The first big bar mark not reached yet ({} when all are).
func next_mark() -> Dictionary:
	for m in D.BAR_MARKS:
		if lifetime < int(m.stars):
			return m
	return {}


## Stars that can still be spent in the skill trees.
func wallet() -> int:
	return lifetime - spent


## Stars missing in the wallet for the price of node id; 0 = the price can be paid.
func node_left(id: String) -> int:
	return maxi(0, int(D.tree_node(id).get("cost", 0)) - wallet())


func add(n: int) -> void:
	if n <= 0:
		return
	lifetime += n
	save()


## The tutorial reaches the skill trees (tutorial.gd): a career that never had a star gets one to spend there.
func add_first_star() -> void:
	if lifetime > 0:
		return
	unsaved = not saves.slot_used(saves.active)  # a slot's file only comes with a new game
	add(1)


## The goals (D.STAR_GOALS ids) a finished normal shift met, one star each.
## `par`: the shift's clock star time (main.par_time).
static func shift_goals(won: bool, victims_lost: int, buildings_lost: int, time: float, par: float) -> Array[String]:
	var out: Array[String] = []
	if victims_lost == 0:
		out.append("heart")
	if buildings_lost == 0:
		out.append("house")
	if won and time <= par:
		out.append("clock")
	out.append("shift")
	return out


func start_shift() -> void:
	shift_stars = 0
	blocks_done = 0
	blocks.clear()
	lifetime_at_start = lifetime
	_block_lost = Vector2i.ZERO


## Endless: how far the running block is, 0 to 1 (`time` as in endless_tick).
func block_progress(time: float) -> float:
	return clampf(time / D.ENDLESS_STAR_BLOCK - blocks_done, 0.0, 1.0)


## Endless: `time` is real playing time (main.play_time). Once per finished block, its stars go onto the career at once (kept if the
## shift is lost). Returns [stars, clean] for that block, or [] (no block finished yet,
## or the shift's cap is reached).
func endless_tick(time: float, victims_lost: int, buildings_lost: int) -> Array:
	if time < (blocks_done + 1) * D.ENDLESS_STAR_BLOCK:
		return []
	blocks_done += 1
	var lost := Vector2i(victims_lost, buildings_lost)
	var in_block := lost - _block_lost
	var clean := in_block == Vector2i.ZERO
	_block_lost = lost
	var n := maxi(0, mini(2 if clean else 1, D.ENDLESS_STAR_CAP - shift_stars))
	blocks.append([n, clean, in_block.x, in_block.y])
	if n <= 0:
		return []
	shift_stars += n
	add(n)
	return [n, clean]


# ---------------------------------------------------------------- debug modal

func debug_add(n: int) -> void:
	debug_used = true
	lifetime = maxi(0, lifetime + n)
	spent = mini(spent, lifetime)
	save()


## Lifetime stars to n (the wallet keeps what was spent, as far as it fits).
func debug_set(n: int) -> void:
	debug_used = true
	lifetime = maxi(0, n)
	spent = mini(spent, lifetime)
	save()


func debug_empty_wallet() -> void:
	debug_used = true
	spent = lifetime
	save()


## Debug: switch node id on (free, no matter what comes before it) or off (its stars
## come back only if they were paid: never more than was spent).
func debug_toggle(id: String) -> void:
	debug_used = true
	if has(id):
		nodes.erase(id)
	else:
		nodes.append(id)
	save()


## Debug: every node of a tree on (free).
func debug_tree_all(tree_id: String) -> void:
	debug_used = true
	for t in D.TREES:
		if t.id == tree_id:
			for nd in t.nodes:
				if not nd.id in nodes:
					nodes.append(nd.id)
	save()


## Debug: a tree back to nothing owned, its nodes' stars back in the wallet.
func debug_tree_reset(tree_id: String) -> void:
	debug_used = true
	for t in D.TREES:
		if t.id == tree_id:
			for k in t.nodes.size():
				if t.nodes[k].id in nodes:
					nodes.erase(t.nodes[k].id)
					spent -= int(D.TREE_COSTS[k])
	spent = clampi(spent, 0, lifetime)
	save()


## Debug: pick uniform u (Uniforms switched on, free).
func debug_uniform(u: String) -> void:
	debug_used = true
	uniform = u
	if not has("uniforms"):
		nodes.append("uniforms")
	save()


## Debug: pick station style s (Station styles switched on, free).
func debug_style(s: String) -> void:
	debug_used = true
	style = s
	if not has("paint"):
		nodes.append("paint")
	save()


## A fresh career: no stars, no tree nodes, default looks. The station and money are
## not part of the career and stay.
func debug_reset() -> void:
	debug_used = true
	nodes.clear()
	kept.clear()
	lifetime = 0
	spent = 0
	style = "today"
	uniform = "black"
	start_shift()
	save()
