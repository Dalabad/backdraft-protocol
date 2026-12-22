extends RefCounted
## Every sound of the game, synthesised in code (no audio files): sirens, engines, spray,
## tools, events, UI chimes and the city's ambience. make(name) renders a mono 16-bit
## AudioStreamWAV once and caches it. LOOPS loop seamlessly (the tail is crossfaded
## into the head); the rest are one-shots.

const RATE := 22050
const LOOPS := ["siren", "siren_horn", "siren_bell", "hand_bell", "diesel", "spray_water", "spray_foam", "spray_co2", "cutter", "tow_beeper",
	"rotor", "amb_day", "amb_night", "rain"]
const SHOTS := ["door", "crash", "collapse", "steam", "radio", "alarm", "saved", "lost", "ui", "thunder", "thunder_near",
	"bird_a", "bird_b", "bird_c", "pump_good", "pump_miss",
	"snort_a", "snort_b", "nicker", "whinny"]
## One horseshoe landing, on paving and on soft ground, in several versions.
const HOOF_PAVED := ["hoof_paved_a", "hoof_paved_b", "hoof_paved_c", "hoof_paved_d", "hoof_paved_e", "hoof_paved_f"]
const HOOF_SOFT := ["hoof_soft_a", "hoof_soft_b", "hoof_soft_c", "hoof_soft_d", "hoof_soft_e", "hoof_soft_f"]
const NAMES := LOOPS + SHOTS + HOOF_PAVED + HOOF_SOFT

static var _cache := {}


static func make(name: String) -> AudioStreamWAV:
	if _cache.has(name):
		return _cache[name]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var loop := name in LOOPS
	var buf := _render(name, rng)
	if buf.is_empty():
		return null
	var fade := int(RATE * 0.05)
	if loop:
		buf = _loopify(buf, fade)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000.0))
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	_cache[name] = w
	return w


## Seconds of a sound (loops: one cycle).
static func length(name: String) -> float:
	var w := make(name)
	return w.data.size() / 2.0 / RATE if w else 0.0


# ---------------------------------------------------------------- rendering

static func _render(name: String, rng: RandomNumberGenerator) -> PackedFloat32Array:
	if name in HOOF_PAVED or name in HOOF_SOFT:
		return _hoof(rng, name in HOOF_PAVED)
	match name:
		"siren":  # two-tone, 0.55 s each
			return _tones([[466.0, 0.55], [622.0, 0.55]], 0.4, 0.06, true)
		"siren_horn":  # 1990s air horn: deeper and slower two-tone (tatü-tata), 0.8 s each
			return _horn([[330.0, 0.8], [440.0, 0.8]], 0.32)
		"siren_bell":  # oldtimer: wind-up siren wailing up and down under a ringing bell
			return _wail_bell()
		"hand_bell":  # horse carriage: a hand bell swung to and fro
			return _bell([0.0, 0.26, 0.56, 0.82], 1560.0, 1.12)
		"snort_a", "snort_b":
			return _snort(rng)
		"nicker":
			return _nicker(rng)
		"whinny":
			return _whinny(rng)
		"pump_good":  # a good stroke of the hand pump: a rising blip
			return _tones([[587.0, 0.06], [880.0, 0.1]], 0.3, 0.006, false)
		"pump_miss":  # a stroke out of time: a dull low one
			return _tones([[196.0, 0.12]], 0.3, 0.01, true)
		"diesel":
			return _diesel(rng)
		"spray_water":
			return _noise(1.0, 0.25, 0.9, 0.0, rng, 0.0)
		"spray_foam":
			return _noise(1.0, 0.08, 0.6, 0.0, rng, 12.0)
		"spray_co2":
			return _noise(1.0, 0.6, 1.0, 0.35, rng, 0.0)
		"cutter":
			return _cutter(rng)
		"tow_beeper":
			var b := _tones([[1050.0, 0.22]], 0.3, 0.004, false)
			b.resize(int(RATE * 0.6))  # beep, silence
			return b
		"rotor":
			return _rotor(rng)
		"amb_day":
			return _ambience(rng, false)
		"amb_night":
			return _ambience(rng, true)
		"rain":  # a steady hiss with soft patters
			return _noise(2.0, 0.45, 0.7, 0.25, rng, 30.0)
		"thunder":  # far away: a low rumble rolling on
			return _thunder(rng, false)
		"thunder_near":  # close by: a sharp crack, then the rumble
			return _thunder(rng, true)
		"door":
			return _rattle(rng)
		"crash":
			return _crash(rng)
		"collapse":
			return _collapse(rng)
		"steam":
			var s := _noise(0.9, 0.7, 1.0, 0.3, rng, 0.0)
			_envelope(s, 0.03, 0.85)
			return s
		"radio":
			var r := _tones([[1400.0, 0.06], [0.0, 0.04], [1800.0, 0.07]], 0.25, 0.004, false)
			var hiss := _noise(r.size() / float(RATE), 0.5, 0.06, 0.2, rng, 0.0)
			for i in r.size():
				r[i] += hiss[i]
			return r
		"alarm":  # station bell: three strikes
			return _bell([0.0, 0.3, 0.6], 880.0, 1.3)
		"saved":  # rising major arpeggio
			return _tones([[523.0, 0.12], [659.0, 0.12], [784.0, 0.12], [1047.0, 0.3]], 0.35, 0.01, false)
		"lost":  # falling minor
			return _tones([[392.0, 0.22], [311.0, 0.22], [262.0, 0.45]], 0.35, 0.02, false)
		"ui":
			return _tones([[1600.0, 0.035]], 0.3, 0.003, false)
		"bird_a", "bird_b", "bird_c":
			return _bird(rng, ["bird_a", "bird_b", "bird_c"].find(name))
	return PackedFloat32Array()


## Notes [[hz (0 = rest), seconds], ...] on a soft square-ish tone with short ramps.
static func _tones(notes: Array, amp: float, ramp: float, square: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var ph := 0.0
	for nt in notes:
		var hz: float = nt[0]
		var n := int(RATE * float(nt[1]))
		var r := maxi(1, int(RATE * ramp))
		for i in n:
			var env := minf(1.0, minf(float(i) / r, float(n - i) / r))
			var v := 0.0
			if hz > 0.0:
				ph += hz / RATE
				var s := sin(TAU * ph)
				v = (s + 0.3 * sin(TAU * ph * 3.0) + 0.15 * sin(TAU * ph * 5.0)) * 0.7 if square else s
			out.append(v * amp * env)
	return out


## Air horn notes [[hz, seconds], ...]: a buzzy reed tone (eight harmonics falling off as 1/k) that
## bends up into pitch at the start of each note, with soft ramps between them.
static func _horn(notes: Array, amp: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var ph := 0.0
	for nt in notes:
		var hz: float = nt[0]
		var n := int(RATE * float(nt[1]))
		var r := int(RATE * 0.04)
		for i in n:
			var env := minf(1.0, minf(float(i) / r, float(n - i) / r))
			ph += hz * (1.0 - 0.06 * exp(-float(i) / (RATE * 0.05))) / RATE
			var v := 0.0
			for k in range(1, 9):
				v += sin(TAU * ph * k) / k
			out.append(v * 0.55 * amp * env)
	return out


## Wind-up siren and bell, 4 s: the siren's pitch winds up from 300 Hz to 700 Hz, holds and winds
## back down to where it started (so the loop is seamless); a bell rings four strikes a second.
static func _wail_bell() -> PackedFloat32Array:
	var secs := 4.0
	var out := PackedFloat32Array()
	var ph := 0.0
	for i in int(RATE * secs):
		var t := float(i) / RATE
		var k := 0.5 - 0.5 * cos(TAU * t / secs)  # 0 at both ends, 1 in the middle
		var hz := lerpf(300.0, 700.0, pow(k, 0.6))
		ph += hz / RATE
		out.append((sin(TAU * ph) + 0.35 * sin(TAU * ph * 2.0) + 0.15 * sin(TAU * ph * 3.0)) * 0.22)
	var strikes := []
	for s in int(secs * 4.0):
		strikes.append(s * 0.25)
	var bell := _bell(strikes, 1250.0, secs)
	for i in out.size():
		out[i] += bell[i] * 0.8
	return out

## Filtered noise for `secs`: lp / hp in 0..1 (one-pole coefficients), `bubble` Hz of
## random amplitude blips (foam), `amp` loudness.
static func _noise(secs: float, lp: float, amp: float, hp: float, rng: RandomNumberGenerator, bubble: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var a := 0.0
	var h := 0.0
	var blip := 0.0
	for i in int(RATE * secs):
		var w := rng.randf() * 2.0 - 1.0
		a += (w - a) * lp
		var v := a
		if hp > 0.0:
			h += (a - h) * (1.0 - hp)
			v = a - h
		if bubble > 0.0:
			if rng.randf() < bubble / RATE:
				blip = rng.randf_range(0.6, 1.4)
			blip *= 0.9993
			v *= 0.5 + blip
		out.append(v * amp * 0.5)
	return out


static func _diesel(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var a := 0.0
	var f := 42.0  # firing frequency; loop length is a whole number of cycles
	for i in RATE:
		var t := float(i) / RATE
		var ph := fmod(t * f, 1.0)
		var pulse := exp(-ph * 9.0)  # each cylinder firing: a knock that dies away
		a += ((rng.randf() * 2.0 - 1.0) - a) * 0.15
		var v := pulse * (0.55 + 0.45 * a) + 0.25 * sin(TAU * f * 0.5 * t)
		out.append(v * 0.45)
	return out


static func _cutter(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var ph := 0.0
	for i in int(RATE * 1.2):
		var t := float(i) / RATE
		var hz := 980.0 + 60.0 * sin(TAU * 3.0 * t) + rng.randf_range(-15.0, 15.0)
		ph += hz / RATE
		var v := sin(TAU * ph) * 0.5 + sin(TAU * ph * 2.01) * 0.25 + (rng.randf() - 0.5) * 0.25
		out.append(v * 0.35)
	return out


static func _rotor(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var a := 0.0
	var bpm := 15.0  # blade passes per second (loop holds 15 of them)
	for i in RATE:
		var t := float(i) / RATE
		var ph := fmod(t * bpm, 1.0)
		a += ((rng.randf() * 2.0 - 1.0) - a) * 0.08
		var thump := exp(-ph * 7.0)
		out.append((a * thump * 1.6 + sin(TAU * 55.0 * t) * 0.1 * thump) * 0.6)
	return out


## City bed: low traffic rumble, with birds by day or crickets by night.
static func _ambience(rng: RandomNumberGenerator, night: bool) -> PackedFloat32Array:
	var secs := 4.0
	var out := _noise(secs, 0.02, 0.5 if not night else 0.25, 0.0, rng, 0.0)
	if night:
		var t0 := 0.0
		while t0 < secs - 0.4:
			for c in 3:  # cricket: three quick chirps
				var s0 := int((t0 + c * 0.06) * RATE)
				for i in int(RATE * 0.035):
					if s0 + i < out.size():
						out[s0 + i] += sin(TAU * 4300.0 * i / RATE) * 0.08 * sin(PI * i / (RATE * 0.035))
			t0 += rng.randf_range(0.5, 0.9)
	return out  # birds by day are one-shots (bird_a..c), played now and then by audio.gd


## A short birdsong phrase: 2-5 whistles, each its own sweep; three different birds.
static func _bird(rng: RandomNumberGenerator, kind: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var notes := rng.randi_range(2, 5)
	for nt in notes:
		var n := int(RATE * [0.09, 0.14, 0.06][kind])
		var f0: float = [3400.0, 2600.0, 4200.0][kind] * rng.randf_range(0.92, 1.08)
		var f1: float = f0 * [0.7, 1.25, 0.85][kind]
		var ph := 0.0
		for i in n:
			var k := float(i) / n
			ph += lerpf(f0, f1, k) / RATE
			var trill := 1.0 if kind != 2 else 0.6 + 0.4 * sin(TAU * 60.0 * i / RATE)
			out.append(sin(TAU * ph) * 0.22 * sin(PI * k) * trill)
		for i in int(RATE * rng.randf_range(0.04, 0.12)):
			out.append(0.0)
	return out


static func _rattle(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _noise(1.2, 0.35, 0.9, 0.2, rng, 0.0)
	for i in out.size():
		var t := float(i) / RATE
		out[i] *= (0.4 + 0.6 * absf(sin(TAU * 22.0 * t))) * (1.0 - t / 1.2)
	return out


static func _crash(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _noise(1.3, 0.6, 1.6, 0.0, rng, 0.0)
	_envelope(out, 0.002, 0.25)
	for i in out.size():  # metal ringing
		var t := float(i) / RATE
		out[i] += (sin(TAU * 523.0 * t) + sin(TAU * 1307.0 * t) * 0.6 + sin(TAU * 2211.0 * t) * 0.4) * 0.12 * exp(-t * 3.5)
	return out


## Thunder: deep noise swelling and rolling for a few seconds; `near` starts with a crack.
static func _thunder(rng: RandomNumberGenerator, near: bool) -> PackedFloat32Array:
	var secs := 3.5
	var out := _noise(secs, 0.012, 3.2, 0.0, rng, 4.0)
	var roll := rng.randf_range(2.0, 3.5)
	for i in out.size():
		var t := float(i) / RATE
		var env := minf(1.0, t / (0.05 if near else 0.4)) * exp(-t * 0.9)
		out[i] *= env * (0.7 + 0.3 * sin(TAU * roll * t))
	if near:
		var crack := _noise(0.35, 0.7, 1.4, 0.1, rng, 0.0)
		_envelope(crack, 0.001, 0.1)
		for i in crack.size():
			out[i] += crack[i]
	return out


static func _collapse(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _noise(2.5, 0.03, 2.6, 0.0, rng, 6.0)
	_envelope(out, 0.05, 0.7)
	return out


## Bell strikes at the given times (s): inharmonic partials, long decay.
static func _bell(at: Array, hz: float, secs: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(RATE * secs))
	for t0 in at:
		var s0 := int(float(t0) * RATE)
		for i in range(s0, out.size()):
			var t := float(i - s0) / RATE
			out[i] += (sin(TAU * hz * t) + 0.5 * sin(TAU * hz * 2.76 * t) + 0.3 * sin(TAU * hz * 5.4 * t)) * 0.22 * exp(-t * 4.0)
	return out


## One horseshoe landing. On paving a clop: the click of the iron, the hollow ring of the hoof and a
## short thud. On soft ground (`paved` false) mostly a dull thud, with a rustle of grass and earth.
static func _hoof(rng: RandomNumberGenerator, paved: bool) -> PackedFloat32Array:
	var n := int(RATE * (0.16 if paved else 0.2))
	var hit := PackedFloat32Array()    # the blow itself: a burst of noise that drives the resonances
	var grit := PackedFloat32Array()   # the hoof settling
	hit.resize(n)
	grit.resize(n)
	var soft := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		soft += (w - soft) * (1.0 if paved else 0.12)
		hit[i] = soft * exp(-t * (420.0 if paved else 130.0))
		grit[i] = w * minf(1.0, t / 0.012) * exp(-t * (45.0 if paved else 28.0))
	var out := PackedFloat32Array()
	out.resize(n)
	var parts: Array = [  # [source, Hz, Q, loudness]
		[hit, rng.randf_range(780.0, 1050.0), 7.0, 1.0], [hit, rng.randf_range(1650.0, 2100.0), 9.0, 0.5],
		[hit, rng.randf_range(3900.0, 5200.0), 22.0, 0.22], [grit, 3000.0, 0.8, 0.07]] if paved else [
		[hit, rng.randf_range(210.0, 290.0), 2.5, 0.8], [grit, 1500.0, 0.7, 0.13]]
	for p in parts:
		_add_scaled(out, _band(p[0], p[1], p[2]), p[3])
	var hz := rng.randf_range(125.0, 160.0) if paved else rng.randf_range(72.0, 95.0)
	var ph := 0.0
	for i in n:  # the thud: a low note that drops as it dies away
		var t := float(i) / RATE
		ph += hz * (1.0 + 0.8 * exp(-t * 60.0)) / RATE
		out[i] += sin(TAU * ph) * (0.4 if paved else 0.95) * minf(1.0, t / 0.002) * exp(-t * (38.0 if paved else 24.0))
		out[i] *= minf(1.0, float(n - i) / (RATE * 0.02))
	return _level(out, 0.75)


## A horse blowing through its nose: a rush of air chopped by the fluttering nostrils and lips.
static func _snort(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var secs := rng.randf_range(0.65, 0.9)
	var air := PackedFloat32Array()
	var ph := 0.0
	for i in int(RATE * secs):
		var k := float(i) / (RATE * secs)
		ph += lerpf(27.0, 15.0, k) * rng.randf_range(0.7, 1.3) / RATE
		var flap := pow(0.5 + 0.5 * sin(TAU * ph), 2.0)
		air.append(rng.randf_range(-1.0, 1.0) * minf(1.0, k / 0.05) * pow(1.0 - k, 1.4) * lerpf(1.0, flap, minf(0.9, k * 5.0)))
	var out := PackedFloat32Array()
	out.resize(air.size())
	for p in [[420.0, 1.5, 1.0], [1150.0, 1.8, 0.7], [2600.0, 1.2, 0.4]]:
		_add_scaled(out, _band(air, p[0], p[1]), p[2])
	return _level(out, 0.6)


## A nicker: a low, friendly rumble with the mouth shut, in quick pulses.
static func _nicker(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var secs := 0.95
	var voice := PackedFloat32Array()
	var ph := 0.0
	var beat := 0.0
	for i in int(RATE * secs):
		var k := float(i) / (RATE * secs)
		beat += lerpf(15.0, 10.0, k) / RATE
		var pulse := pow(0.5 + 0.5 * sin(TAU * beat), 1.5)
		ph += lerpf(135.0, 95.0, k) * (0.9 + 0.2 * pulse) / RATE
		var v := 0.0
		for h in range(1, 10):
			v += sin(TAU * ph * h) / h
		voice.append((v + rng.randf_range(-0.5, 0.5)) * (0.12 + 0.88 * pulse) * minf(1.0, k / 0.08) * minf(1.0, (1.0 - k) / 0.35))
	var out := PackedFloat32Array()
	out.resize(voice.size())
	for p in [[260.0, 2.0, 1.0], [620.0, 3.0, 0.7], [1350.0, 3.0, 0.25]]:
		_add_scaled(out, _band(voice, p[0], p[1]), p[2])
	return _level(out, 0.6)


## A whinny: the call jumps up, holds, then falls while it shakes harder and harder, and ends in breath.
static func _whinny(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var secs := 1.75
	var voice := PackedFloat32Array()
	var ph := 0.0
	var ph2 := 0.0
	var shake := 0.0
	var drift := 0.0
	for i in int(RATE * secs):
		var k := float(i) / (RATE * secs)
		drift += (rng.randf_range(-1.0, 1.0) - drift) * 0.004
		shake += lerpf(12.5, 8.5, k) / RATE
		var wob := sin(TAU * shake)
		var deep := smoothstep(0.18, 0.6, k)
		var hz := lerpf(520.0, 1020.0, smoothstep(0.0, 0.14, k)) * lerpf(1.0, 0.42, smoothstep(0.25, 1.0, k))
		hz *= 1.0 + wob * lerpf(0.015, 0.11, deep) + drift * 0.5
		ph += hz / RATE
		ph2 += hz * 1.47 / RATE  # a horse calls with two voices at once
		var v := 0.45 * sin(TAU * ph2)
		for h in range(1, 8):
			v += sin(TAU * ph * h) / pow(h, 0.8)
		var breath := rng.randf_range(-1.0, 1.0) * lerpf(0.35, 1.3, smoothstep(0.55, 1.0, k))
		var env := minf(1.0, k / 0.05) * minf(1.0, (1.0 - k) / 0.3) * (1.0 - deep * 0.65 * (0.5 - 0.5 * wob))
		voice.append((v + breath) * env)
	var out := PackedFloat32Array()
	out.resize(voice.size())
	for p in [[950.0, 1.6, 1.0], [1900.0, 2.5, 0.7], [3300.0, 3.0, 0.4]]:
		_add_scaled(out, _band(voice, p[0], p[1]), p[2])
	return _level(out, 0.65)


## `buf` through a resonance at `hz` (band-pass; a higher `q` rings longer).
static func _band(buf: PackedFloat32Array, hz: float, q: float) -> PackedFloat32Array:
	var w := TAU * hz / RATE
	var alpha := sin(w) / (2.0 * q)
	var a0 := 1.0 + alpha
	var g := alpha / a0
	var a1 := -2.0 * cos(w) / a0
	var a2 := (1.0 - alpha) / a0
	var out := PackedFloat32Array()
	out.resize(buf.size())
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in buf.size():
		var x := buf[i]
		var y := g * (x - x2) - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		out[i] = y
	return out


## Add `buf` to `out`, its loudest sample brought to `amp`.
static func _add_scaled(out: PackedFloat32Array, buf: PackedFloat32Array, amp: float) -> void:
	var b := _level(buf, amp)
	for i in out.size():
		out[i] += b[i]


## `buf` with its loudest sample at `peak`.
static func _level(buf: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var top := 0.0001
	for v in buf:
		top = maxf(top, absf(v))
	for i in buf.size():
		buf[i] *= peak / top
	return buf


## Attack ramp, then an exponential fade reaching ~0 at the end; `hold` = share kept flat.
static func _envelope(buf: PackedFloat32Array, attack: float, hold: float) -> void:
	var n := buf.size()
	var a := maxi(1, int(RATE * attack))
	for i in n:
		var k := float(i) / n
		var env := minf(1.0, float(i) / a)
		if k > hold * 0.3:
			env *= exp(-(k - hold * 0.3) * 5.0) * (1.0 - k)
		buf[i] *= env


## Crossfade the last `fade` samples into the first, so the loop has no click.
static func _loopify(buf: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var n := buf.size() - fade
	if n <= fade:
		return buf
	for i in fade:
		var k := float(i) / fade
		buf[i] = buf[i] * k + buf[n + i] * (1.0 - k)
	buf.resize(n)
	return buf
