extends RefCounted
## The manual pump of the horse carriage (horse_carriage.gd) and its timing game. A marker runs along
## a bar from side to side in step with the pump's beam; a press while it is inside the marked area at
## either end is a good stroke and raises the pressure, a press anywhere else lowers it. Pressure
## leaks away by itself. Without any presses the pump gives a weak but steady stream (FLOW_IDLE).
## No nodes: the carriage steps it, scripts/ui/pump_game.gd draws it.

enum Stroke { NONE, GOOD, MISS }

## The marked areas reach from ZONE to 1 on both sides (the marker runs from -1 to 1).
const ZONE := 0.68
## Seconds for one run from side to side, with no and with full pressure.
const SWEEP_SLOW := 1.35
const SWEEP_FAST := 1.0
const GOOD_GAIN := 0.22
const MISS_LOSS := 0.12
const LEAK := 0.05        # pressure lost per second while pumping
const LEAK_IDLE := 0.25   # ... and while the crew rests
## Two men at the handles. Hand line flow, as a share of an engine's (D.HANDLINE_FLOW), and extra reach in tiles.
const FLOW_IDLE := 0.9
const FLOW_FULL := 1.6
const REACH_FULL := 1.5

var pressure := 0.0   # 0..1
var marker := 0.0     # -1 (left end) .. 1 (right end)
var way := 1.0        # the direction the marker runs
var last := Stroke.NONE   # result of the last press
var presses := 0          # presses judged so far (the bar flashes when this changes)
var _used := false        # this visit to a marked area already had its stroke


func in_zone() -> bool:
	return absf(marker) >= ZONE


## One press. A second press during the same visit to a marked area counts for nothing.
func press() -> int:
	if in_zone():
		if _used:
			return Stroke.NONE
		_used = true
		pressure = minf(1.0, pressure + GOOD_GAIN)
		last = Stroke.GOOD
	else:
		pressure = maxf(0.0, pressure - MISS_LOSS)
		last = Stroke.MISS
	presses += 1
	return last


func step(delta: float, pumping: bool) -> void:
	pressure = maxf(0.0, pressure - (LEAK if pumping else LEAK_IDLE) * delta)
	if not pumping:
		return
	var left := 2.0 / lerpf(SWEEP_SLOW, SWEEP_FAST, pressure) * delta
	while left > 0.0:
		var room := 1.0 - marker * way  # to the end the marker is running to
		if left < room:
			marker += left * way
			break
		marker = way
		way = -way
		left -= room
	if not in_zone():
		_used = false


func flow() -> float:
	return lerpf(FLOW_IDLE, FLOW_FULL, pressure)


func reach() -> float:
	return REACH_FULL * pressure
