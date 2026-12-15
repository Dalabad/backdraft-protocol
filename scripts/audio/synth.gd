extends RefCounted
## Every sound of the game, synthesised in code (no audio files): sirens, engines, spray,
## tools, events, UI chimes and the city's ambience. make(name) renders a mono 16-bit
## AudioStreamWAV once and caches it. LOOPS loop seamlessly (the tail is crossfaded
## into the head); the rest are one-shots.

const RATE := 22050
const LOOPS := ["siren", "siren_horn", "siren_bell", "diesel", "spray_water", "spray_foam", "spray_co2", "cutter", "tow_beeper",
	"rotor", "amb_day", "amb_night", "rain"]
const SHOTS := ["door", "crash", "collapse", "steam", "radio", "alarm", "saved", "lost", "ui", "thunder", "thunder_near",
	"bird_a", "bird_b", "bird_c"]
const NAMES := LOOPS + SHOTS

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
	match name:
		"siren":  # two-tone, 0.55 s each
			return _tones([[466.0, 0.55], [622.0, 0.55]], 0.4, 0.06, true)
		"siren_horn":  # 1990s air horn: deeper and slower two-tone (tatü-tata), 0.8 s each
			return _horn([[330.0, 0.8], [440.0, 0.8]], 0.32)
		"siren_bell":  # oldtimer: wind-up siren wailing up and down under a ringing bell
			return _wail_bell()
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
