"""Small offline orchestra: SFZ sample playback, expression, hall reverb and mastering.

A track script creates a Score, writes notes in beats, and calls render().
Instruments are rendered in parallel processes and mixed afterwards.
"""
import contextlib
import fcntl
import os
import re
import time
import inspect
import json
import hashlib
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from functools import lru_cache

import numpy as np
import soundfile as sf
import soxr
from scipy.ndimage import minimum_filter1d, uniform_filter1d
from scipy.signal import butter, sosfilt, fftconvolve

SR = 44100
ROOT = os.path.dirname(os.path.abspath(__file__))
LIB = os.path.join(ROOT, "lib", "vsco")
CACHE = os.path.join(ROOT, "cache")
PRE = SR  # pre-roll: early attacks of the first notes, folded onto the end of the loop

NAMES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def n(name):
    """Note name to MIDI number, C4 = 60."""
    if isinstance(name, (int, np.integer)):
        return int(name)
    m = re.fullmatch(r"([A-G])([#b]*)(-?\d)", name)
    return NAMES[m[1]] + m[2].count("#") - m[2].count("b") + 12 * (int(m[3]) + 1)


# ---------------------------------------------------------------- samples

def parse_sfz(name):
    text = open(os.path.join(LIB, name + ".sfz"), encoding="latin-1").read()
    text = re.sub(r"//.*", "", text)
    base, scopes, regions = "", {"global": {}, "group": {}}, []
    for tag, body in re.findall(r"<(\w+)>([^<]*)", text):
        ops = {}
        for line in body.splitlines():
            line = line.strip()
            if line.startswith(("sample=", "default_path=")):
                k, v = line.split("=", 1)
                ops[k] = v.strip()
            else:
                ops.update(re.findall(r"(\w+)=(\S+)", line))
        if tag == "control":
            base = ops.get("default_path", "")
        elif tag == "global":
            scopes["global"] = ops
        elif tag == "group":
            scopes["group"] = ops
        elif tag == "region":
            r = {**scopes["global"], **scopes["group"], **ops}
            path = (base + r["sample"]).replace("\\", "/")
            regions.append(dict(
                path=os.path.join(LIB, path),
                lo=int(r.get("lokey", 0)), hi=int(r.get("hikey", 127)),
                key=int(r.get("pitch_keycenter", 60)),
                lv=int(r.get("lovel", 0)), hv=int(r.get("hivel", 127))))
    return [r for r in regions if os.path.exists(r["path"])]


def detect_midi(x, expect):
    """Fractional MIDI pitch near `expect`, or None when the signal is unclear."""
    f0 = 440 * 2 ** ((expect - 69) / 12)
    a = int(0.25 * SR)
    seg = x[a:a + int(0.8 * SR)] if len(x) > a + int(0.5 * SR) else x
    if len(seg) < int(0.15 * SR):
        return None
    seg = seg * np.hanning(len(seg))
    size = 1 << 18
    spec = np.abs(np.fft.rfft(seg, size))
    cents = np.arange(-150, 151, 2)
    score = np.zeros(len(cents))
    for h in range(1, 6):
        f = f0 * h * 2 ** (cents / 1200)
        if f[-1] > SR / 2.2:
            break
        score += np.interp(f, np.arange(len(spec)) * SR / size, spec) / h ** 0.5
    i = int(np.argmax(score))
    if i in (0, len(cents) - 1) or score[i] < 3 * np.median(score):
        return None
    return expect + cents[i] / 100


def _follow(mono, win):
    c = np.cumsum(np.concatenate([[0.0], mono.astype(np.float64) ** 2]))
    i = np.arange(len(mono))
    lo, hi = np.maximum(i - win // 2, 0), np.minimum(i + win // 2 + 1, len(mono))
    return np.sqrt((c[hi] - c[lo]) / (hi - lo) + 1e-14)


def analyse(path, key, kind):
    """Decode, trim, level and tune one sample. kind: "sus", "hit" or "perc"."""
    x, sr = sf.read(path, always_2d=True, dtype="float32")
    if sr != SR:
        x = soxr.resample(x, sr, SR)
    if x.shape[1] == 1:
        x = np.repeat(x, 2, 1)
    x = x[:, :2]
    env = _follow(x.mean(1), 441)
    peak = env.max()
    on = max(0, int(np.argmax(env > peak * 0.02)) - 200)
    x, env = x[on:], env[on:]
    if kind == "sus":
        # Even out the player's slow swell and decay so that short and long notes match.
        alive = np.nonzero(env > peak * 0.08)[0]
        x = x[:alive[-1]]
        slow = _follow(x.mean(1), int(0.30 * SR))
        body = np.median(slow)
        gain = np.clip(body / slow, 10 ** (-8 / 20), 10 ** (10 / 20))
        x = x * _follow(gain, int(0.10 * SR)).astype(np.float32)[:, None]
        env = _follow(x.mean(1), 882)
        x = x[max(0, int(np.argmax(env > 0.12 * body)) - 300):]
        env = _follow(x.mean(1), 882)
        attack = int(np.argmax(env > 0.7 * body))
        ref = np.sqrt(np.mean(env ** 2))
        end = len(x)
    else:
        attack = int(np.argmax(env > peak * 0.5))
        ref = np.sqrt(np.mean(np.sort(env)[::-1][:int(0.12 * SR)] ** 2))
        end = int(np.nonzero(env > peak * 0.03)[0][-1])
    tune = detect_midi(x.mean(1), key) if kind != "perc" else None
    return x.astype(np.float32), dict(ref=float(ref), attack=attack, end=end,
                                      tune=float(tune if tune is not None else key))


ANALYSIS = hashlib.sha1("".join(inspect.getsource(f) for f in (_follow, analyse, detect_midi)).encode()).hexdigest()[:8]


@lru_cache(maxsize=None)
def load(path, key, kind):
    base = os.path.join(CACHE, "samples", hashlib.sha1(f"{ANALYSIS}{path}{key}{kind}".encode()).hexdigest()[:24])
    if not os.path.exists(base + ".json"):
        os.makedirs(os.path.dirname(base), exist_ok=True)
        x, info = analyse(path, key, kind)
        tmp = f"{base}.{os.getpid()}"
        np.save(tmp + ".npy", x)
        os.replace(tmp + ".npy", base + ".npy")
        with open(tmp + ".json", "w") as f:
            json.dump(info, f)
        os.replace(tmp + ".json", base + ".json")
    return dict(x=np.load(base + ".npy", mmap_mode="r"), **json.load(open(base + ".json")))


# ---------------------------------------------------------------- instruments

# mode "sus" holds a note and releases it, "hit" lets the sample ring.
# shift corrects mappings that sound an octave high, so scores use sounding pitch.
# pan -1..1, dist 0 (close) .. 1 (back of the hall), gain in dB.
PATCHES = {
    "vln":      dict(sfz="ViolinEnsSusVib", mode="sus", pan=-.45, dist=.35, rel=.30),
    "vla":      dict(sfz="ViolaEnsSusVib", mode="sus", pan=.15, dist=.40, rel=.32),
    "vc":       dict(sfz="CelloEnsSusVib", mode="sus", pan=.40, dist=.35, rel=.35),
    "cb":       dict(sfz="ContrabassSusVB", mode="sus", pan=.50, dist=.45, rel=.35),
    "vln_sp":   dict(sfz="ViolinEnsSpic", mode="hit", pan=-.45, dist=.35),
    "vla_sp":   dict(sfz="ViolaEnsSpic", mode="hit", pan=.15, dist=.38),
    "vc_sp":    dict(sfz="CelloEnsSpic", mode="hit", pan=.40, dist=.35),
    "vln_pz":   dict(sfz="ViolinEnsPizz", mode="hit", pan=-.40, dist=.32),
    "vla_pz":   dict(sfz="ViolaEnsPizz", mode="hit", pan=.15, dist=.34),
    "vc_pz":    dict(sfz="CelloEnsPizz", mode="hit", pan=.38, dist=.32),
    "cb_pz":    dict(sfz="ContrabassPizz", mode="hit", pan=.45, dist=.36),
    "vln_tr":   dict(sfz="ViolinEnsTrem", mode="sus", pan=-.45, dist=.40, rel=.35),
    "vla_tr":   dict(sfz="ViolaEnsTrem", mode="sus", pan=.15, dist=.40, rel=.35),
    "flute":    dict(sfz="FluteSusVib", mode="sus", pan=-.15, dist=.45, rel=.18),
    "oboe":     dict(sfz="OboeSusVib", mode="sus", pan=.08, dist=.45, rel=.16),
    "clar":     dict(sfz="ClarinetSus", mode="sus", pan=-.10, dist=.48, rel=.18),
    "bsn":      dict(sfz="BassoonSus", mode="sus", pan=.18, dist=.50, rel=.18),
    "picc":     dict(sfz="PiccoloSus", mode="sus", shift=-12, pan=-.22, dist=.50, rel=.15),
    "horn":     dict(sfz="FHornSus", mode="sus", pan=-.30, dist=.65, rel=.35),
    "tpt":      dict(sfz="TrumpetSus", mode="sus", pan=.22, dist=.65, rel=.22),
    "tpt_st":   dict(sfz="TrumpetStac", mode="hit", pan=.22, dist=.65),
    "tbn":      dict(sfz="TromboneSus", mode="sus", pan=.35, dist=.68, rel=.28),
    "tuba":     dict(sfz="TubaSus", mode="sus", pan=.42, dist=.70, rel=.30),
    "harp":     dict(sfz="Harp", mode="hit", pan=-.50, dist=.35),
    "piano":    dict(sfz="VSUpright1", mode="hit", pan=-.05, dist=.22, damp=.5),
    "glock":    dict(sfz="Glockenspiel", mode="hit", shift=-12, pan=.30, dist=.50),
    "marimba":  dict(sfz="Marimba", mode="hit", pan=.28, dist=.38),
    "bells":    dict(sfz="TubularBells", mode="hit", pan=-.35, dist=.65),
    "timp":     dict(sfz="Timpani", mode="hit", pan=.10, dist=.65),
    "timp_r":   dict(sfz="TimpaniRolls", mode="sus", pan=.10, dist=.65, rel=.5),
    "perc":     dict(sfz="GM-StylePerc", mode="hit", pan=.0, dist=.55, unpitched=True),
}


class Track:
    def __init__(self, score, name, patch, gain, **over):
        self.score, self.name, self.gain = score, name, gain
        self.patch = {**PATCHES[patch], **over}
        self.notes, self.expr = [], []

    def note(self, beat, pitch, dur, vel=80, legato=False):
        self.notes.append((float(beat), n(pitch), float(dur), float(vel), bool(legato)))

    def line(self, beat, seq, vel=80, legato=True, transpose=0):
        """Melody: [(pitch or None, beats[, velocity offset]), ...]; returns the end beat."""
        first = True
        for item in seq:
            p, d = item[0], item[1]
            dv = item[2] if len(item) > 2 else 0
            if p is not None:
                self.note(beat, n(p) + transpose, d, vel + dv, legato and not first)
                first = False
            else:
                first = True
            beat += d
        return beat

    def chord(self, beat, pitches, dur, vel=80, strum=0.0, legato=False):
        for i, p in enumerate(pitches):
            self.note(beat + i * strum, p, dur - i * strum, vel, legato)

    def swell(self, *points):
        """Expression breakpoints (beat, dB), interpolated linearly."""
        self.expr += [(float(b), float(g)) for b, g in points]


class Score:
    def __init__(self, bpm, beats, seed=1):
        self.beats, self.seed = beats, seed
        self.tempo = [(0.0, float(bpm))]
        self.tracks = []

    def set_tempo(self, *points):
        """Tempo breakpoints (beat, bpm), interpolated linearly between points."""
        self.tempo = [(float(b), float(t)) for b, t in points]

    def track(self, name, patch, gain=0.0, **over):
        t = Track(self, name, patch, gain, **over)
        self.tracks.append(t)
        return t

    def clock(self):
        grid = np.arange(0, self.beats + 16.001, 1 / 16)
        b, t = zip(*sorted(self.tempo))
        spb = 60 / np.interp(grid, b, t)
        secs = np.concatenate([[0], np.cumsum((spb[1:] + spb[:-1]) / 2 / 16)])
        return grid, secs


def _resample(x, ratio, length):
    """Cubic interpolation playback at `ratio` speed, at most `length` samples."""
    m = min(length, int((len(x) - 4) / ratio))
    if m <= 0:
        return np.zeros((0, 2), np.float32)
    pos = np.arange(m) * ratio + 1
    i = pos.astype(np.int64)
    f = (pos - i).astype(np.float32)[:, None]
    a, b, c, d = x[i - 1], x[i], x[i + 1], x[np.minimum(i + 2, len(x) - 1)]
    return b + 0.5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)))


def _hold(x, need, ratio):
    """Extend a held sample by crossfading back into its steady part."""
    need = int(need * ratio) + 8
    if len(x) >= need:
        return x
    a, b = int(len(x) * 0.35), int(len(x) * 0.80)
    fade = min(int(0.35 * SR), (b - a) // 2)
    out = x[:b].copy()
    w = np.linspace(0, 1, fade, dtype=np.float32)[:, None]
    while len(out) < need:
        seg = x[a:b].copy()
        out[-fade:] = out[-fade:] * np.cos(w * np.pi / 2) + seg[:fade] * np.sin(w * np.pi / 2)
        out = np.concatenate([out, seg[fade:]])
    return out


def render_track(job):
    name, patch, notes, grid, secs, total, seed = job
    key = hashlib.sha1(json.dumps([{k: v for k, v in patch.items() if k not in ("pan", "dist")}, notes, secs[::16].tolist(), total, seed]).encode()
                       + ANALYSIS.encode() + "".join(inspect.getsource(f) for f in (render_track, _resample, _hold, parse_sfz)).encode()).hexdigest()[:20]
    cached = os.path.join(CACHE, key + ".npy")
    if os.path.exists(cached):
        return name, cached
    rng = np.random.default_rng([seed, int(hashlib.sha1(name.encode()).hexdigest()[:8], 16)])
    regions = parse_sfz(patch["sfz"])
    pitched = not patch.get("unpitched")
    sus = patch["mode"] == "sus"
    kind = "perc" if not pitched else patch["mode"]
    out = np.zeros((total, 2), np.float32)
    turn = {}
    for beat, pitch, dur, vel, legato in sorted(notes):
        pitch += patch.get("shift", 0)
        v = float(np.clip(vel + rng.normal(0, 2.5), 1, 127))
        fit = [r for r in regions if r["lo"] <= pitch <= r["hi"]]
        if not fit:
            if not pitched:
                raise ValueError(f"{name}: no sample for {pitch}")
            fit = [min(regions, key=lambda r: abs(r["key"] - pitch))]
            fit = [r for r in regions if r["key"] == fit[0]["key"]]
        layer = [r for r in fit if r["lv"] <= v <= r["hv"]] or \
            [min(fit, key=lambda r: min(abs(r["lv"] - v), abs(r["hv"] - v)))]
        turn[pitch] = turn.get(pitch, int(rng.integers(8))) + 1
        r = layer[turn[pitch] % len(layer)]
        s = load(r["path"], r["key"], kind)
        ratio = 2 ** ((pitch - s["tune"]) / 12) if pitched else 1.0
        if pitched:
            ratio *= 2 ** (rng.normal(0, 2.0) / 1200)
        t0 = np.interp(beat, grid, secs)
        t1 = np.interp(beat + dur, grid, secs)
        # Start early by the sample's own attack so that notes speak on the beat.
        lead = min(s["attack"] / SR / ratio, (0.05 if legato else 0.10) if sus else 0.05)
        start = t0 - lead * 0.8 + rng.normal(0, 0.006 if sus else 0.004)
        if not pitched and pitch in (47, 48, 50):  # cymbal swells peak on the beat
            start = t0 - s["attack"] / SR
        amp = 10 ** (((v / 127) ** 0.8 * 30 - 30) / 20) * 0.1 / s["ref"]
        if sus:
            rel = patch["rel"]
            hold = max(t1 - start, 0.08)
            length = int((hold + rel) * SR)
            body = s["x"][:max(s["end"], int(0.3 * SR))]
            # Joined notes skip most of the attack; the overlap with the last note covers it.
            skip = max(0, s["attack"] - int((0.03 if legato else 0.10) * SR))
            body = body[skip:]
            y = _resample(_hold(body, length, ratio), ratio, length)
            env = np.ones(len(y), np.float32)
            fi = min(int((0.07 if legato else 0.015) * SR), len(y))
            env[:fi] = np.sin(np.linspace(0, np.pi / 2, fi))
            k = min(int(hold * SR), len(y))
            tail = len(y) - k
            if hold > 0.7:  # held notes bloom and relax instead of standing still
                depth = min(1.0, (hold - 0.7) / 0.8) * 3.5
                w = np.linspace(0, 1, len(y)) ** 0.85
                env *= (10 ** ((np.sin(np.pi * w) - 0.75) * depth / 20)).astype(np.float32)
            if tail > 0:
                env[k:] *= np.cos(np.linspace(0, np.pi / 2, tail)) ** 2
        else:
            y = _resample(s["x"], ratio, min(int(9 * SR), int(s["end"] / ratio) + SR // 2))
            env = np.ones(len(y), np.float32)
            env[:90] = np.linspace(0, 1, 90)[:len(y)]
            damp = patch.get("damp")
            if damp:
                k = int(max(t1 - start, 0.05) * SR)
                if k < len(y):
                    env[k:] = np.exp(-np.arange(len(y) - k) / (damp * SR / 3))
            f = min(int(0.02 * SR), len(y))
            env[len(y) - f:] *= np.linspace(1, 0, f)
        y = y * (env * amp)[:, None]
        a = int(start * SR) + PRE
        if a < 0:
            y, a = y[-a:], 0
        e = min(a + len(y), total)
        if e > a:
            out[a:e] += y[:e - a]
    os.makedirs(CACHE, exist_ok=True)
    np.save(cached, out)
    return name, cached


# ---------------------------------------------------------------- room and master

def hall(rt=2.3, seed=7):
    """Stereo hall impulse response: early reflections and a darkening diffuse tail."""
    rng = np.random.default_rng(seed)
    m = int(rt * 1.3 * SR)
    t = np.arange(m) / SR
    ir = np.zeros((m, 2))
    bands = [(None, 250, 1.10, .8), (250, 1000, 1.0, 1.0), (1000, 3500, .80, .8),
             (3500, 8000, .50, .5), (8000, 14000, .28, .25)]
    for lo, hi, k, g in bands:
        noise = rng.normal(size=(m, 2))
        sos = butter(2, hi, "low", fs=SR, output="sos") if lo is None else \
            butter(2, [lo, hi], "band", fs=SR, output="sos")
        ir += g * sosfilt(sos, noise, axis=0) * np.exp(-6.91 * t / (rt * k))[:, None]
    ir *= np.clip((t - 0.018) / 0.05, 0, 1)[:, None] ** 0.7
    level = np.abs(ir).max()
    for _ in range(26):
        at = rng.uniform(0.012, 0.085)
        ir[int(at * SR), rng.integers(2)] += rng.choice([-1, 1]) * level * 0.9 * np.exp(-at * 14)
    ir = ir + 0.25 * ir[:, ::-1]
    return ir / np.sqrt((ir ** 2).sum(0)).mean()


def place(track, path, grid, secs):
    """Apply expression, level and position in the hall to one rendered track."""
    out = np.load(path)
    if track.expr:
        b, g = zip(*sorted(track.expr))
        step = 256
        t = np.arange(0, len(out) + step, step)
        curve = 10 ** (np.interp(np.interp((t - PRE) / SR, secs, grid), b, g) / 20)
        out *= np.interp(np.arange(len(out)), t, curve).astype(np.float32)[:, None]
    d, p = track.patch["dist"], track.patch["pan"]
    level = np.float32(1.414 * 10 ** (track.gain / 20))
    side = (out[:, 0] - out[:, 1]) * np.float32(0.27 * (1 - 0.5 * d) * level)
    mid = (out[:, 0] + out[:, 1]) * np.float32(0.5 * level)
    ang = (p * 0.62 + 1) * np.pi / 4
    return np.stack([mid * np.float32(np.cos(ang)) + side, mid * np.float32(np.sin(ang)) - side], 1)


def mix(score, stems, wet=0.42, rt=2.3):
    total = len(stems[0][1])
    dry, send = np.zeros((total, 2), np.float32), np.zeros((total, 2), np.float32)
    for tr, y in stems:
        d = tr.patch["dist"]
        dry += y * np.float32(1 - 0.35 * d)
        send += y * np.float32(0.35 + 0.9 * d)
    send = sosfilt(butter(2, 140, "high", fs=SR, output="sos"), send, axis=0)
    ir = hall(rt)
    with ThreadPoolExecutor(2) as ex:
        rev = np.stack(list(ex.map(lambda c: fftconvolve(send[:, c], ir[:, c])[:total], (0, 1))), 1)
    return dry + wet * rev


def limit(x, ceiling=0.84, look=0.012):
    """Look-ahead peak limiter without make-up gain; never exceeds the ceiling."""
    w = int(look * SR) | 1
    g = ceiling / np.maximum(np.abs(x).max(1), ceiling)
    g = uniform_filter1d(minimum_filter1d(g, w), w)
    return x * g[:, None]


def master(x, lufs=-16.0):
    import pyloudnorm
    from pedalboard import (Pedalboard, HighpassFilter, LowShelfFilter, HighShelfFilter,
                            PeakFilter, Compressor)
    x = x / np.abs(x).max() * 0.5
    board = Pedalboard([
        HighpassFilter(28), LowShelfFilter(110, 1.0), PeakFilter(400, -2.0, 0.7),
        PeakFilter(2800, -0.8, 0.9), HighShelfFilter(6000, 3.5),
        Compressor(threshold_db=-24, ratio=1.8, attack_ms=40, release_ms=350)])
    x = board(x.T.astype(np.float32), SR).T
    meter = pyloudnorm.Meter(SR)
    for _ in range(2):
        x = limit(x * 10 ** ((lufs - meter.integrated_loudness(x)) / 20))
    return x


@contextlib.contextmanager
def render_slot(slots=2):
    """Allow only `slots` renders at a time on this machine: each needs several GB."""
    os.makedirs(CACHE, exist_ok=True)
    files = [open(os.path.join(CACHE, f"slot{i}.lock"), "w") for i in range(slots)]
    while True:
        for f in files:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                continue
            try:
                yield
            finally:
                for g in files:
                    g.close()
            return
        time.sleep(0.3)


def render(score, out, lufs=-16.0, wet=0.42, rt=2.3, workers=8, loop=True):
    """Render to `out`.wav and .ogg. loop=False keeps the ring-out instead of folding it."""
    with render_slot():
        return _render(score, out, lufs, wet, rt, workers, loop)


def _render(score, out, lufs, wet, rt, workers, loop):
    grid, secs = score.clock()
    end = int(np.interp(score.beats, grid, secs) * SR)
    total = PRE + end + 7 * SR
    tracks = [t for t in score.tracks if t.notes]
    jobs = [(t.name, t.patch, t.notes, grid, secs, total, score.seed)
            for t in sorted(tracks, key=lambda t: -len(t.notes))]
    with ProcessPoolExecutor(workers) as ex:
        done = dict(ex.map(render_track, jobs))
    with ThreadPoolExecutor(6) as ex:
        stems = list(zip(tracks, ex.map(lambda t: place(t, done[t.name], grid, secs), tracks)))
    x = mix(score, stems, wet, rt)
    if loop:
        body = x[PRE:PRE + end].copy()
        body[:7 * SR] += x[PRE + end:]
        body[-PRE:] += x[:PRE]
        x = body
    else:
        # Keep 0.1 s of lead-in and let the last chord ring out.
        x = x[PRE - SR // 10:].copy()
        x[-3 * SR:] *= np.linspace(1, 0, 3 * SR)[:, None] ** 2
        end = len(x)
    # Master three copies' worth of context so that the compressor is settled at the seam.
    ctx = 6 * SR
    if loop:
        y = master(np.concatenate([x[-ctx:], x, x[:ctx]]), lufs)[ctx:ctx + end]
    else:
        y = master(x, lufs)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    sf.write(out + ".wav", y, SR, subtype="PCM_16")
    with sf.SoundFile(out + ".ogg", "w", SR, 2, format="OGG", subtype="VORBIS",
                      compression_level=0.35) as f:
        for i in range(0, len(y), SR):
            f.write(y[i:i + SR])
    return y, stems


def report(score, y, stems, sections, bpb=4):
    """Loudness per section and the K-weighted level of each track in it, loudest first."""
    import pyloudnorm
    grid, secs = score.clock()
    k = [butter(2, 90, "high", fs=SR, output="sos"), butter(1, 1500, "high", fs=SR, output="sos")]

    def weigh(a):
        m = sosfilt(k[0], a, axis=0)
        return m + 0.6 * sosfilt(k[1], m, axis=0)
    def power(item):
        return item[0].name, np.add.reduceat(weigh(item[1].mean(1)) ** 2, np.arange(PRE, len(item[1]), SR // 10))
    with ThreadPoolExecutor(8) as ex:
        small = dict(ex.map(power, stems))
    meter = pyloudnorm.Meter(SR)
    for name, a, b in sections:
        t0, t1 = np.interp([a * bpb, b * bpb], grid, secs)
        i, j = int(t0 * 10), int(t1 * 10)
        lv = {q: 10 * np.log10(v[i:j].mean() / (SR // 10) + 1e-12) for q, v in small.items()}
        top = max(lv.values())
        seg = y[int(t0 * SR):int(t1 * SR)]
        print(f"{name:10s} {t0:5.1f}s {meter.integrated_loudness(seg):6.1f} LUFS peak {np.abs(seg).max():.2f} | " +
              " ".join(f"{q}{v - top:+.0f}" for q, v in sorted(lv.items(), key=lambda q: -q[1]) if v > top - 30))
