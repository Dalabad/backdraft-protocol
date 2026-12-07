extends RefCounted
## Music, synthesised in code like every other sound (no audio files). Each song is 16 bars
## that loop without a seam (note tails past the end wrap round to the start), mono 16-bit.
## Songs are note lists built from their chords and tunes (SONGS); render(id) plays them
## on a small orchestra: strings, horn, trumpet, tuba, low strings, timpani, snare, bass
## drum and cymbal. Heroic, but kept soft: it is background music.
##   march   "Brass march", 108 bpm, B flat: trumpet tune, horns and tuba, marching snare.
##   anthem  "Rising anthem", 84 bpm, B flat: strings swell, French horn tune, timpani.
##   drive   "Ready to roll", 116 bpm, D minor: low strings drive, drums, brass tune in B.
## Each song's last bar is the home key's dominant, so the loop leads back into bar 1.
## In the game: CALM_SONG behind the menu and a quiet city, ALARM_SONG while an incident is on
## (audio.gd hands over at a phrase line). render() takes a few seconds: audio.gd calls it on
## a worker thread, one song after the other (the tone tables are shared).

const RATE := 22050
const TABLE := 1024
const BARS := 16
const CALM_SONG := "anthem"
const ALARM_SONG := "drive"
const SONGS := {
	"march": {"name": "Brass march", "bpm": 108.0},
	"anthem": {"name": "Rising anthem", "bpm": 84.0},
	"drive": {"name": "Ready to roll", "bpm": 116.0},
}

static var _tabs := {}


static func hz(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


## Seconds one loop of song `id` lasts.
static func length(id: String) -> float:
	return BARS * 4 * 60.0 / float(SONGS[id].bpm)


## Seconds one bar of song `id` lasts.
static func bar_secs(id: String) -> float:
	return 4 * 60.0 / float(SONGS[id].bpm)


# ---------------------------------------------------------------- the songs
# Events: [instrument, beat, MIDI note, length in beats, loudness]. Chords per bar:
# [[beat in the bar, chord notes (strings), bass root], ...].

static func _chords_of(id: String) -> Array:
	var B := [58, 62, 65]
	var Eb := [58, 63, 67]
	var F := [57, 60, 65]
	var Gm := [58, 62, 67]
	var Cm := [55, 60, 63]
	var Ab := [56, 60, 63]
	var Dm := [57, 62, 65]
	var Bb := [58, 62, 65]
	var C := [55, 60, 64]
	var A := [57, 61, 64]
	match id:
		"march":
			return [[[0, B, 46]], [[0, Eb, 51]], [[0, B, 46]], [[0, F, 41]],
				[[0, B, 46]], [[0, Eb, 51]], [[0, Gm, 43], [2, F, 41]], [[0, B, 46]],
				[[0, Eb, 51]], [[0, B, 46]], [[0, Cm, 48]], [[0, F, 41]],
				[[0, Eb, 51]], [[0, B, 46]], [[0, Cm, 48], [2, F, 41]], [[0, F, 41]]]
		"anthem":
			return [[[0, B, 46]], [[0, Ab, 44]], [[0, Eb, 51]], [[0, B, 46]],
				[[0, Gm, 43]], [[0, Eb, 51]], [[0, F, 41]], [[0, F, 41]],
				[[0, Eb, 51]], [[0, F, 41]], [[0, Gm, 43]], [[0, Eb, 51]],
				[[0, B, 46]], [[0, F, 41]], [[0, Eb, 51]], [[0, F, 41]]]
		_:  # drive
			return [[[0, Dm, 38]], [[0, Bb, 46]], [[0, F, 41]], [[0, C, 48]],
				[[0, Dm, 38]], [[0, Bb, 46]], [[0, F, 41]], [[0, C, 48]],
				[[0, Gm, 43]], [[0, Bb, 46]], [[0, F, 41]], [[0, C, 48]],
				[[0, Dm, 38]], [[0, Bb, 46]], [[0, C, 48]], [[0, A, 45]]]


static func _events(id: String) -> Array:
	var ev: Array = []
	var chords := _chords_of(id)
	for bar in BARS:
		var parts: Array = chords[bar]
		for p in parts.size():
			var at: float = bar * 4 + float(parts[p][0])
			var len: float = (float(parts[p + 1][0]) if p + 1 < parts.size() else 4.0) - float(parts[p][0])
			var notes: Array = parts[p][1]
			var root: int = parts[p][2]
			for m in notes:
				ev.append(["strings", at, m, len, 0.05 if id != "anthem" else 0.065])
			match id:
				"march":  # horns on the chord, tuba root and fifth
					for m in notes:
						ev.append(["horn", at, m, len * 0.9, 0.035])
					ev.append(["tuba", at, root - 12 if root > 44 else root, 1.6, 0.2])
					if len >= 4.0:
						ev.append(["tuba", at + 2.0, root - 5 if root > 44 else root + 7, 1.6, 0.17])
				"anthem":  # low strings hold the root, piano-less: warm and wide
					ev.append(["tuba", at, root - 12 if root > 44 else root, len, 0.12])
				"drive":  # low strings in driving eighths: root, octave, fifth, octave
					for k in int(len * 2.0):
						var m2: int = root + [0, 12, 7, 12][k % 4] - (12 if root > 44 else 0)
						ev.append(["ostinato", at + k * 0.5, m2, 0.45, 0.14])
	var tune: Array
	var lead := "trumpet"
	match id:
		"march":
			tune = [[0, 65, 0.75], [0.75, 65, 0.25], [1, 70, 1], [2, 74, 1.5], [3.5, 72, 0.5],
				[4, 70, 1], [5, 67, 1], [6, 75, 2],
				[8, 74, 1.5], [9.5, 72, 0.5], [10, 70, 1], [11, 74, 1],
				[12, 72, 3], [15, 65, 1],
				[16, 70, 0.75], [16.75, 70, 0.25], [17, 74, 1], [18, 77, 1.5], [19.5, 75, 0.5],
				[20, 74, 1], [21, 72, 1], [22, 70, 2],
				[24, 67, 1], [25, 70, 1], [26, 72, 1], [27, 69, 1],
				[28, 70, 3]]
			for t in [[32, 63, 2], [34, 67, 2], [36, 70, 3], [39, 67, 1], [40, 63, 1.5], [41.5, 67, 0.5],
					[42, 72, 2], [44, 69, 4], [48, 67, 2], [50, 70, 2], [52, 74, 3], [55, 72, 1],
					[56, 70, 1], [57, 72, 1], [58, 74, 1], [59, 72, 1]]:
				ev.append(["horn", t[0], t[1], t[2], 0.17])
			tune += [[60, 65, 0.5], [60.5, 65, 0.5], [61, 70, 1], [62, 74, 2]]
			# Marching snare: hit on 1, a flam on the "and" of 2, a short roll into 4; bass drum on 1 and 3.
			for b in BARS:
				var s: float = b * 4
				ev.append(["bassdrum", s, 0, 0.5, 0.35])
				ev.append(["bassdrum", s + 2, 0, 0.5, 0.3])
				ev.append(["snare", s, 0, 0.2, 0.09])
				ev.append(["snare", s + 1.5, 0, 0.2, 0.07])
				ev.append(["snare", s + 2.5, 0, 0.2, 0.06])
				for r in 4:
					ev.append(["snare", s + 3 + r * 0.125, 0, 0.1, 0.035 + r * 0.008])
			ev.append(["cymbal", 28, 0, 4, 0.06])
			ev.append(["cymbal", 60, 0, 4, 0.06])
		"anthem":
			lead = "horn"
			tune = [[0, 58, 1], [1, 65, 2], [3, 63, 0.5], [3.5, 65, 0.5],
				[4, 63, 2], [6, 60, 2], [8, 58, 1], [9, 63, 1], [10, 67, 2], [12, 65, 4],
				[16, 62, 1], [17, 65, 1], [18, 70, 2], [20, 70, 1.5], [21.5, 72, 0.5], [22, 67, 2],
				[24, 69, 2], [26, 72, 2], [28, 72, 2], [30, 69, 2]]
			var high := [[32, 70, 1], [33, 75, 3], [36, 74, 1.5], [37.5, 72, 0.5], [38, 69, 2],
				[40, 70, 2], [42, 74, 2], [44, 75, 4], [48, 77, 3], [51, 74, 1],
				[52, 72, 2], [54, 69, 2], [56, 67, 2], [58, 70, 2], [60, 69, 4]]
			for t in high:  # B: trumpet on the tune, the horn an octave below
				ev.append(["trumpet", t[0], t[1], t[2], 0.13])
				ev.append(["horn", t[0], t[1] - 12, t[2], 0.12])
			# Timpani on each bar, a roll into each half; cymbal swells at the turns.
			for b in BARS:
				var root: int = chords[b][0][2]
				ev.append(["timpani", b * 4, root - 12 if root > 44 else root, 2.0, 0.3])
				if b % 2 == 1:
					ev.append(["timpani", b * 4 + 3, root - 12 if root > 44 else root, 1.0, 0.18])
			for b in [7, 15]:
				for r in 16:
					ev.append(["timpani", b * 4 + 2 + r * 0.125, 41, 0.3, 0.05 + r * 0.008])
				ev.append(["cymbal", b * 4, 0, 4, 0.07])
		"drive":
			lead = "horn"
			tune = [[0, 62, 4], [4, 65, 4], [8, 69, 2], [10, 67, 2], [12, 64, 4],
				[16, 62, 2], [18, 65, 2], [20, 70, 4], [24, 69, 2], [26, 72, 2], [28, 67, 4]]
			for t in [[32, 67, 1.5], [33.5, 70, 0.5], [34, 74, 2], [36, 74, 1], [37, 72, 1], [38, 70, 2],
					[40, 72, 1.5], [41.5, 69, 0.5], [42, 65, 2], [44, 67, 4], [48, 69, 1.5], [49.5, 72, 0.5],
					[50, 74, 2], [52, 77, 2], [54, 74, 2], [56, 76, 2], [58, 72, 2], [60, 73, 4]]:
				ev.append(["trumpet", t[0], t[1], t[2], 0.15])
				ev.append(["horn", t[0], t[1] - 12, t[2], 0.08])
			# Drums: timpani on 1 and the "and" of 2, a soft snare on 2 and 4.
			for b in BARS:
				var s: float = b * 4
				var root: int = chords[b][0][2]
				var tp: int = root - 12 if root > 44 else root
				ev.append(["timpani", s, tp, 1.5, 0.28])
				ev.append(["timpani", s + 1.5, tp, 1.0, 0.18])
				ev.append(["timpani", s + 2.5, tp + 7, 1.0, 0.14])
				ev.append(["snare", s + 1, 0, 0.2, 0.05])
				ev.append(["snare", s + 3, 0, 0.2, 0.05])
			ev.append(["cymbal", 28, 0, 4, 0.06])
			ev.append(["cymbal", 60, 0, 4, 0.07])
	for t in tune:
		ev.append([lead, t[0], t[1], t[2], 0.17 if lead == "trumpet" else 0.18])
	return ev


# ---------------------------------------------------------------- rendering

static func render(id: String) -> AudioStreamWAV:
	var beat: float = 60.0 / float(SONGS[id].bpm)
	var n := int(round(length(id) * RATE))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	for e in _events(id):
		var s0 := int(float(e[1]) * beat * RATE)
		var secs: float = float(e[3]) * beat
		var f := hz(float(e[2]))
		var amp: float = e[4]
		match e[0]:
			"strings":
				_sustain(buf, "strings", "strings", s0, secs, f, amp, 0.5, 0.8, 0.0045, 0.0)
			"horn":
				_sustain(buf, "horn_soft", "horn", s0, secs, f, amp, 0.08, 0.2, 0.003, 0.35)
			"trumpet":
				_sustain(buf, "horn", "trumpet", s0, secs, f, amp, 0.03, 0.12, 0.004, 0.75)
			"tuba":
				_sustain(buf, "tuba", "horn_soft", s0, secs, f, amp, 0.04, 0.12, 0.0, 0.2)
			"ostinato":
				_sustain(buf, "strings", "strings", s0, secs, f, amp, 0.012, 0.06, 0.0, 0.0)
			"timpani":
				_timpani(buf, s0, f, amp, rng)
			"snare":
				_snare(buf, s0, amp, rng)
			"bassdrum":
				_bassdrum(buf, s0, amp)
			"cymbal":
				_cymbal(buf, s0, secs, amp, rng)
	return _to_wav(buf)


## One cycle of a named tone colour.
static func _tab(name: String) -> PackedFloat32Array:
	if _tabs.has(name):
		return _tabs[name]
	var h: Array = {
		"strings": [1.0, 0.5, 0.33, 0.25, 0.18, 0.13, 0.09, 0.06],
		"horn_soft": [1.0, 0.4, 0.16, 0.06],
		"horn": [1.0, 0.6, 0.38, 0.22, 0.12, 0.06],
		"trumpet": [1.0, 0.8, 0.62, 0.48, 0.36, 0.26, 0.18, 0.12, 0.08],
		"tuba": [1.0, 0.5, 0.2, 0.08],
	}[name]
	var t := PackedFloat32Array()
	t.resize(TABLE)
	var peak := 0.0
	for i in TABLE:
		var v := 0.0
		for k in h.size():
			v += float(h[k]) * sin(TAU * (k + 1) * i / TABLE)
		t[i] = v
		peak = maxf(peak, absf(v))
	for i in TABLE:
		t[i] /= peak
	_tabs[name] = t
	return t


static func _put(buf: PackedFloat32Array, i: int, v: float) -> void:
	buf[i % buf.size()] += v


## A held note: attack, hold, release; the tone moves from `soft` to `bright` as it swells
## (`shine` = how far), vibrato `vib` (depth) after a moment.
static func _sustain(buf: PackedFloat32Array, soft: String, bright: String, s0: int, secs: float, f: float,
		amp: float, attack: float, release: float, vib: float, shine: float) -> void:
	var ta := _tab(soft)
	var tb := _tab(bright)
	var hold := int(maxf(0.02, secs - release * 0.3) * RATE)
	var att := maxi(1, int(attack * RATE))
	var rel := maxi(1, int(release * RATE))
	var ph := 0.0
	for i in hold + rel:
		var t := float(i) / RATE
		var fm := 1.0 + vib * sin(TAU * 5.2 * t) * clampf((t - 0.25) * 3.0, 0.0, 1.0)
		ph += f * fm * TABLE / RATE
		if ph >= TABLE:
			ph -= TABLE
		var a := minf(1.0, float(i) / att)
		if i > hold:
			a *= 1.0 - float(i - hold) / rel
		var j := int(ph)
		var sh := shine * minf(1.0, t / maxf(attack * 2.0, 0.01))
		_put(buf, s0 + i, (ta[j] + (tb[j] - ta[j]) * sh) * a * amp)


## Kettle drum: a low tone that sags a little in pitch, a soft thump, long decay.
static func _timpani(buf: PackedFloat32Array, s0: int, f: float, amp: float, rng: RandomNumberGenerator) -> void:
	var count := int(1.6 * RATE)
	var ph := 0.0
	var lp := 0.0
	for i in count:
		var t := float(i) / RATE
		ph += f * (1.0 + 0.04 * exp(-t * 12.0)) / RATE
		var tone := sin(TAU * ph) + 0.35 * sin(TAU * ph * 1.5) * exp(-t * 6.0)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.08
		var v := tone * exp(-t * 2.6) + lp * 1.5 * exp(-t * 30.0)
		_put(buf, s0 + i, v * amp * minf(1.0, i / (0.003 * RATE)))


static func _snare(buf: PackedFloat32Array, s0: int, amp: float, rng: RandomNumberGenerator) -> void:
	var count := int(0.18 * RATE)
	var lp := 0.0
	for i in count:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.5
		var v := (w - lp * 0.6) * exp(-t * 22.0) + sin(TAU * 185.0 * t) * 0.6 * exp(-t * 35.0)
		_put(buf, s0 + i, v * amp)


static func _bassdrum(buf: PackedFloat32Array, s0: int, amp: float) -> void:
	var count := int(0.4 * RATE)
	var ph := 0.0
	for i in count:
		var t := float(i) / RATE
		ph += (55.0 + 60.0 * exp(-t * 30.0)) / RATE
		_put(buf, s0 + i, sin(TAU * ph) * exp(-t * 9.0) * amp)


## Soft cymbal swell: bright noise rising into the next bar.
static func _cymbal(buf: PackedFloat32Array, s0: int, secs: float, amp: float, rng: RandomNumberGenerator) -> void:
	var count := int(secs * RATE)
	var lp := 0.0
	for i in count:
		var k := float(i) / count
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.6
		_put(buf, s0 + i, (w - lp) * k * k * amp)


static func _to_wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var peak := 0.0
	for v in buf:
		peak = maxf(peak, absf(v))
	var gain := 0.8 / maxf(peak, 0.001)
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(tanh(buf[i] * gain * 1.1) / 1.1, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = buf.size()
	return w
