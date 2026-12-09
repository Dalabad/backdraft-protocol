extends RefCounted
## One save slot's career: its stars. Every shift earns stars; the lifetime total fills
## the big bar (never spent), the unspent ones are the skill-tree wallet.
##   slot_N.cfg [career] lifetime, spent, debug, kept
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
	var shifts := int(saves.get_value("meta", "shifts", 0))
	lifetime = maxi(0, int(saves.get_value("career", "lifetime", shifts)))
	spent = clampi(int(saves.get_value("career", "spent", 0)), 0, lifetime)
	debug_used = bool(saves.get_value("career", "debug", false))
	kept = Array(saves.get_value("career", "kept", []))
	if int(saves.get_value("career", "lifetime", -1)) < 0:
		_keep_owned()  # a slot from before stars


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


func save() -> void:
	saves.set_values({"career/lifetime": lifetime, "career/spent": spent, "career/debug": debug_used,
		"career/kept": kept})


## A big bar unlock is open: its mark reached, or kept from before stars.
func has_mark(id: String) -> bool:
	if id in kept:
		return true
	var m := D.bar_mark(id)
	return not m.is_empty() and lifetime >= int(m.stars)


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


func add(n: int) -> void:
	if n <= 0:
		return
	lifetime += n
	save()


## The goals (D.STAR_GOALS ids) a finished normal shift met, one star each.
static func shift_goals(won: bool, victims_lost: int, buildings_lost: int, time: float) -> Array[String]:
	var out: Array[String] = []
	if victims_lost == 0:
		out.append("heart")
	if buildings_lost == 0:
		out.append("house")
	if won and time <= D.STAR_PAR_TIME:
		out.append("clock")
	out.append("shift")
	return out


func start_shift() -> void:
	shift_stars = 0
	blocks_done = 0
	blocks.clear()
	lifetime_at_start = lifetime
	_block_lost = Vector2i.ZERO


## Endless: once per finished block, its stars go onto the career at once (kept if the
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


## A fresh career: no stars (later also no tree nodes and default looks). The station
## and money are not part of the career and stay.
func debug_reset() -> void:
	debug_used = true
	kept.clear()
	lifetime = 0
	spent = 0
	start_shift()
	save()
