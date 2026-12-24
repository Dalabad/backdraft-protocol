"""The sound effects of the game: one function per sound, rendered by build.py.

rec(number, from, to) cuts seconds out of a recording; the number is its Freesound number (recordings.csv).
"""
import numpy as np, soundfile as sf, soxr
from dsp import *

R = np.random.default_rng
S = {}  # name -> (function, loops)


def snd(name, loops=False):
    def keep(f):
        S[name] = (f, loops)
        return f
    return keep


def noise(secs, seed=1): return R(seed).normal(0, 1, int(secs * SR))
def T(secs): return np.arange(int(secs * SR)) / SR


# ---------------------------------------------------------------- sirens and vehicles

def horn(hz, secs, seed, detune=.003):
    """One compressed-air horn note: two horns a hair out of tune, the metal diaphragm buzzing hard."""
    t = T(secs); r = R(seed); y = 0
    for f0 in (hz, hz * (1 + detune)):
        f = f0 * (1 - .05 * np.exp(-t / .02)) * (1 + .0008 * np.sin(2 * np.pi * 31 * t + r.random() * 6)); ph = np.cumsum(f) / SR + r.random()
        for k in range(1, 40):
            if f0 * k > 15000: break
            y = y + k ** -.6 * (1 - np.exp(-t / .02)) ** (k * .2) * np.sin(2 * np.pi * k * ph)
    return env(np.tanh(unit(y) * 2.5), .01, .025)


def two_tone(lo, hi, secs, rep, **k):
    x = np.concatenate([horn(f, secs, i, **k) for i, f in enumerate((lo, hi) * rep)]); return street(lp(eq(hp(x, 150), 2400, 5, 1.6), 8000, 1), .3, .5, 3, wrap=True)


def brass(hz, secs, seed, vel=1.0, hard=1.0):
    """Struck bell: hum, prime, tierce, quint, nominal ..., each doubled a little for the slow beating."""
    t = T(secs); r = R(seed); y = np.zeros(len(t))
    for ratio, a, d in ((.5, .35, 1.6), (1, .8, 1.1), (1.2, .55, .9), (1.5, .3, .7), (2, 1, .75), (2.66, .5, .45), (3.01, .4, .4), (4.17, .32, .25), (5.43, .22, .16), (6.8, .16, .1), (8.2, .1, .07)):
        for s in (1, 1 + .0016 * r.random()): y += a * hard ** ratio ** .3 * np.sin(2 * np.pi * hz * ratio * s * t + r.random() * 6) * np.exp(-t / d * 1.6)
    y += hp(noise(secs, seed), 3000) * np.exp(-t / .004) * 2; return vel * env(y, .0008, .1)


@snd("siren", True)
def _():
    t = T(.5); out = []
    for i, f in enumerate((440, 585) * 3):
        ph = (np.cumsum(f * (1 - .02 * np.exp(-t / .01))) / SR) % 1; sq = np.tanh(6 * np.sin(2 * np.pi * ph)) + .35 * np.sin(4 * np.pi * ph + .4); out.append(env(sq, .006, .008))
    x = hp(lp(np.concatenate(out), 4200, 3), 420, 2); x = eq(eq(x, 1700, 5, .8), 3100, 4, .5); return street(np.tanh(unit(x) * .9), .3, .5, 5, wrap=True)


@snd("siren_horn", True)
def _(): return two_tone(392, 523, .6, 2, detune=.006)


@snd("siren_bell", True)
def _():  # only the bell: a heavy brass bell struck by hand, fast
    o = np.zeros(int(2.4 * SR)); r = R(4)
    for i in range(8):
        d = brass(620, 2.2, 40 + i, 1.0 if i % 2 == 0 else .75); k = int((i * .3 + r.normal(0, .006) * (i > 0)) * SR) % len(o)
        for a in range(0, len(d), len(o)): seg = d[a:a + len(o)]; idx = (np.arange(len(seg)) + k) % len(o); np.add.at(o, idx, seg)
    return street(o, .2, .5, wrap=True)


@snd("hand_bell", True)
def _(): return loop(even(speed(rec("200318", .12, 4.95), .72), .8, .6), .3, .9)


@snd("diesel", True)
def _():
    x = loop(even(speed(rec("268526", 1, 11), 1.18), 1), .6, 1.0); return eq(eq(hp(x, 50), 110, 5, 1.2), 3500, -5, 2)


@snd("rotor", True)
def _(): return eq(loop(even(rec("181071", 8, 20), 2), .6, 1.5), 90, 5, 1.2)


@snd("tow_beeper", True)
def _():
    x = hp(rec("196567"), 400); e = np.sqrt(uniform_filter1d(x ** 2, 441)); on = e > e.max() * .3; ups = np.flatnonzero(np.diff(on.astype(int)) == 1); ups = ups[np.insert(np.diff(ups) > SR * .3, 0, True)]
    a, b = ups[3] - 600, ups[4] - 600; return street(env(lp(x[a:b], 3500), .004, .02), .3, .4, wrap=True)


@snd("car_pass")
def _(): return env(rec("233465", .6, 7.8), .6, .9)


@snd("street", True)
def _():  # single cars rolling by, one after another
    a, b, c = (env(rec(i, *r), 1.5, 1.5) for i, r in (("233465", (0, 8.1)), ("233471", (1, 13.5)), ("233464", (2, 10.8))))
    bed = loop(even(lp(rec("184609", 1, 20), 700, 1), 3), 1.5, 2); x = mix((a, 0, 0), (b, 0, 6.5), (c, 0, 17.5)); return loop(mix((x, 0, 0), (unit(tile(bed, len(x) / SR)), -38, 0)), 1.2, .5)


@snd("door")
def _():  # the latch, then the motor: as long as a door takes to roll up
    latch, motor = hp(rec("414820", .98, 1.55), 40), hp(rec("414820", 2.3, 4.0), 40)
    return mix((env(latch, .005, .25), 0, 0), (env(motor, .15, .6), 0, .12))


# ---------------------------------------------------------------- fire, water, tools, accidents, storm

@snd("hookup")
def _():
    c = rec("386182", 0, .5); r = env(rec("386208", .2, .9), .004, .05)
    return mix((unit(c), 0, 0), (unit(r), -6, .3), (unit(speed(c, .8)), 0, .95), (unit(env(lp(speed(rec("421519", 3, 4.6), .8), 2500, 1), .3, 1.0)), -13, 1.05))


@snd("fire", True)
def _():
    bed = loop(even(rec("394754", 1, 24), 2), 1, 2); n = len(bed) / SR; c = loop(hp(rec("378639", 1.6, 13.8), 350), .4, 1)
    c2 = loop(hp(rec("418274", .5, 17), 500), .4, 1); y = mix((unit(bed), 0, 0), (unit(tile(c, n)), -1, 0), (unit(tile(c2, n)), -5, 0)); return loop(y, .5, .5)


@snd("spray_water", True)
def _():
    x = loop(even(rec("119145", 1, 20), 1), .8, 1); y = speed(x, .8); jet = eq(lp(hp(noise(len(y) / SR, 6), 150), 1800, 1), 600, 5, 1.5); return loop(eq(mix((unit(y), 0, 0), (unit(jet), -4, 0)), 6500, -5, 2), .5, .5)


@snd("spray_foam", True)
def _():
    a = loop(even(speed(rec("265579", 2, 6.4), .55), 1), .5, 1); b = loop(even(hp(rec("411761", 8, 12), 200), .5, .8), .3, .5); return loop(mix((unit(lp(a, 5000, 1)), 0, 0), (unit(tile(b, len(a) / SR)), -9, 0)), .4, .4)


@snd("spray_co2", True)
def _():
    x = loop(even(hp(rec("388568", .3, 3.6), 300), .5), .4, .6); return loop(mix((unit(x), 0, 0), (unit(tile(loop(even(rec("265579", 2, 6.4), 1), .4, .5), len(x) / SR)), -8, 0)), .2, .2)


@snd("steam")
def _(): return mix((unit(env(rec("405754", .9, 2.4), .004, .4)), 0, 0), (unit(env(rec("425046", 18.6, 21.5), .05, 2.0)), -5, .2))


@snd("cutter", True)
def _():  # hydraulic cutter on its power pack
    return loop(even(hp(rec("340686", .5, 15), 60), 3, .5), .6, 1.5)


@snd("chainsaw", True)
def _(): return eq(loop(even(rec("396464", 11.0, 17.4), 2, .7), .4, 1), 6000, -5, 2)


@snd("crash")
def _(): return env(rec("426021", .5, 3.4), .05, .5)


@snd("collapse")
def _():
    w = rec("109359"); w = w[max(0, np.abs(w).argmax() - 3000):][:int(1.0 * SR)]
    return mix((unit(env(speed(w, .6), .002, .4)), -3, 0), (unit(env(speed(rec("367622", .05, 5.0), .85), .06, 1.2)), 0, .45), (unit(rec("321143", 0, 2)), -5, 1.0))


@snd("thunder")
def _(): return env(lp(rec("427417", .2, 14), 500, 1), .3, 3)


@snd("thunder_near")
def _(): return env(rec("253953", .6, 11), .004, 3)


# ---------------------------------------------------------------- signals

def chime(hz, secs, seed=1):
    t = T(secs); return env(sum(a * np.sin(2 * np.pi * hz * r * t) * np.exp(-t / d) for r, a, d in ((1, 1, .9), (2.0, .35, .5), (2.76, .22, .3), (4.07, .16, .16), (5.4, .1, .08))) + hp(noise(secs, seed), 2000) * np.exp(-t / .003) * .1, .001, .2)


@snd("alarm_bell")
def _():  # the bell in the station hall
    return street(env(rec("323238", 7.2, 11.0), .003, .5), .3, .9, 6)


@snd("alarm_gong")
def _():  # three-note station gong, D major
    return street(mix((chime(587.3, 2.4), 0, 0), (chime(880, 2.4), 0, .32), (chime(1174.7, 2.6), 1, .64)), .4, 1.2, 6)


def band(x): return np.tanh(unit(hp(lp(x, 3200, 3), 380, 3)) * .7)


@snd("radio")
def _():  # the three quick pips of a digital set
    p = lambda f, s: env(np.sin(2 * np.pi * f * T(s)) + .15 * np.sin(4 * np.pi * f * T(s)), .004, .006)
    return band(mix((p(880, .05), 0, 0), (p(880, .05), 0, .08), (p(1174.7, .11), 0, .16), (env(noise(.3, 3), .02, .1), -34, 0)))


def knock(hz, seed=1, secs=.25):
    t = T(secs); return env(sum(a * np.sin(2 * np.pi * hz * r * t) * np.exp(-t / d) for r, a, d in ((1, 1, .05), (2.7, .4, .025), (5.1, .2, .012))) + lp(noise(secs, seed), 3000) * np.exp(-t / .004) * .5, .0008, .05)


@snd("pump_good")
def _():  # the lever hits home, water shoots
    return mix((unit(knock(210)), -2, 0), (unit(env(eq(rec("421519", 5, 5.65), 900, 5, 2), .05, .45)), -3, .06), (unit(env(rec("411761", 9.0, 9.4), .02, .2)), -8, .1))


@snd("pump_miss")
def _():  # the lever knocks and creaks, no water
    return mix((unit(knock(120, 2)), 0, 0), (unit(env(speed(rec("429130", 2.2, 2.6), .8), .03, .2)), -9, .06))


@snd("ui")
def _():
    t = T(.035)
    return env(np.sin(2 * np.pi * 1600 * t), .003, .003)


# ---------------------------------------------------------------- town and animals

@snd("amb_day", True)
def _():  # quiet residential street, a few birds far off
    s = loop(even(lp(rec("184609", 1, 20), 900, 1), 3), 1.5, 2); f = loop(even(hp(rec("427085", 1, 21), 1500), 3, .7), 1.5, 2); n = 18; return loop(mix((unit(tile(s, n)), 0, 0), (unit(tile(f, n)), -13, 0)), 1, 1)


@snd("amb_night", True)
def _():  # one cricket close by, the town far off
    c = loop(denoise(hp(rec("134772", 0, 22.4), 2500, 4), hp(rec("134772", 0, 22.4), 2500, 4), .9, 2.5), .1, .8); n = len(c) / SR; s = tile(loop(even(lp(rec("184609", 1, 20), 400, 1), 3), 1.5, 2), n); return mix((unit(s), 0, 0), (unit(c), -4, 0))


def cut(i, a, b, lo=1800, hi=None, q=None, a_=.02, r_=.08):
    x = rec(i, a, b); x = denoise(x, rec(i, *q), .92) if q else x; x = hp(x, lo, 4); return env(lp(x, hi, 3) if hi else x, a_, r_)


@snd("bird_1")
def _(): return cut("122618", .4, 1.5, 2500)  # chaffinch
@snd("bird_2")
def _(): return cut("429156", 0, 1.6, 2800)  # great tit
@snd("bird_3")
def _(): return cut("241333", 12.9, 14.6, 2200, None, (10, 12))  # whitethroat


def snort(a, b): return env(hp(denoise(rec("400702", a, b), rec("400702", 10, 13), .95), 90), .02, .1)
@snd("snort_1")
def _(): return snort(6.1, 6.95)
@snd("snort_2")
def _(): return snort(17.6, 18.45)


@snd("nicker_1")
def _(): return env(hp(denoise(rec("398091", 17.0, 18.6), rec("398091", 9, 10), .85), 120), .08, .2)


@snd("nicker_2")
def _(): return env(speed(hp(rec("149024", 5.42, 6.72), 150), .8), .03, .2)


@snd("whinny_1")
def _(): return env(hp(rec("347036", 1.25, 3.75), 200), .03, .2)


@snd("whinny_2")
def _(): return env(hp(rec("149024", 3.32, 5.35), 200), .03, .2)


def hits(x, n, secs, gap=.14, pre=.004):
    """The n cleanest single strikes of a recording."""
    e = np.abs(hp(x, 300)); e = uniform_filter1d(e, 90); on = []
    for k in np.argsort(-e)[::1]:
        if all(abs(k - o) > gap * SR for o in on):
            on.append(int(k))
            if len(on) >= n: break
    return [unit(env(np.pad(x[max(0, k - int(pre * SR)):k + int(secs * SR)], (0, 10)), .001, secs * .4)) * .1 for k in on]


def hoofs(paved):
    """Six single strikes: horseshoes on the road with an echo off the houses, or a soft thud on grass."""
    hs = hits(hp(rec("345656", 1, 7.8), 90), 6, .16 if paved else .18)
    if paved: return [mix((speed(h, .87), 0, 0), (speed(h, .87) * .35, 0, .031), (unit(knock(135, i, .16)), -36, 0)) for i, h in enumerate(hs)]
    return [mix((lp(h, 700), 0, 0), (unit(knock(78, i, .2)), -25, 0), (unit(env(hp(noise(.16, i), 1200), .01, .12)), -34, .01)) for i, h in enumerate(hs)]


def ride(hs, seed=5, secs=4.5):
    """Two horses at a gallop: to measure how loud a set of strikes is in use."""
    r = R(seed); o = np.zeros(int((secs + 1) * SR)); last = -1
    for phase, bar in ((0, .52), (.21, .535)):
        t = phase
        while t < secs:
            for d, g in ((0, .75), (.11, .9), (.2, 1), (.31, .7)):
                k = r.choice([i for i in range(len(hs)) if i != last]); last = k; p = int((t + d + .02) * SR); o[p:p + len(hs[k])] += hs[k] * g
            t += bar
    return o


# ---------------------------------------------------------------- cat in the tree: two cats, three meows each

MEOWS = {"meow_a_1": "64014", "meow_a_2": "64015", "meow_a_3": "64005", "meow_b_1": "66512", "meow_b_2": "66515", "meow_b_3": "66517"}


def meow(number):
    x = hp(rec(number), 250); on = np.flatnonzero(np.abs(x) > np.abs(x).max() * .015)
    return env(x[max(0, on[0] - 400):on[-1] + 800], .01, .08)


for name, number in MEOWS.items(): S[name] = ((lambda number=number: meow(number)), False)


def trim(x, th=.02, pre=.004, post=.05):
    """Without the silence before and after."""
    on = np.flatnonzero(np.abs(x) > np.abs(x).max() * th)
    return x[max(0, on[0] - int(pre * SR)):on[-1] + int(post * SR)]


# ---------------------------------------------------------------- fireworks, gas, flood

@snd("rocket")
def _(): return env(hp(rec("140723", 0, .95), 500), .01, .25)  # whistles up for as long as a rocket climbs


def burst(number, speed_=1.0):  # the bang, then crackling sparks
    return mix((unit(env(speed(trim(rec(number)), speed_), .001, .6)), 0, 0), (unit(env(hp(rec("349828", .45, 2.6), 1500), .15, .8)), -9, .2))


@snd("burst_1")
def _(): return burst("212678")
@snd("burst_2")
def _(): return burst("422079")
@snd("burst_3")
def _(): return burst("394174", .9)


@snd("gas_hiss", True)
def _(): return eq(loop(even(hp(rec("411691", 4.0, 7.2), 400), .5), .5, .7), 7000, -4, 2)


@snd("gas_boom")
def _(): return mix((unit(env(rec("388329", 0, 3.6), .001, 1.4)), 0, 0), (unit(env(rec("367622", .3, 4.6), .05, 1.5)), -9, .35))


@snd("gush", True)
def _(): return loop(even(speed(rec("276279", .3, 8.8), .75), 1.5), .8, 1.2)


@snd("flood_pump", True)
def _():  # a small motor, water gurgling through
    x = loop(even(lp(rec("426818", 2.6, 7.6), 2500, 1), .8), .4, .8); g = loop(even(rec("411761", 8, 12), .6), .3, .5)
    return loop(mix((unit(x), 0, 0), (unit(tile(speed(g, .8), len(x) / SR)), -11, 0)), .3, .3)


@snd("wind", True)
def _(): return loop(even(speed(hp(rec("407013", .4, 12.4), 90), .85), 5, .6), 1.5, 2)


@snd("ladder", True)
def _(): return loop(even(hp(rec("340708", .4, 6.5), 70), 1), .5, 1.2)


# ---------------------------------------------------------------- people, the dog, around the station

def person(x, lo=120): return env(trim(hp(x, lo), .03), .01, .12)
@snd("cough_1")
def _(): return person(rec("240373", 0, 1.3))
@snd("cough_2")
def _(): return person(rec("426271", .6, 2.2))
@snd("cough_3")
def _(): return person(rec("142603", .6, 1.9))


def hallo(k, speed_):
    """"Hallo! Huhu!", friendly: a computer voice (voice/, made with Chatterbox), at three heights."""
    x, sr = sf.read(f"{HERE}/voice/hallo_{k}.wav")
    return street(env(trim(hp(speed(soxr.resample(x, sr, SR), speed_), 160), .03, .01, .1), .01, .08), .22, .6)


@snd("help_call_1")
def _(): return hallo(1, 1.0)
@snd("help_call_2")
def _(): return hallo(2, .9)
@snd("help_call_3")
def _(): return hallo(3, 1.1)


def bark(number, a, b): return street(env(trim(hp(rec(number, a, b), 180), .05), .003, .1), .12, .4)
@snd("bark_1")
def _(): return bark("413544", 0, 1.2)
@snd("bark_2")
def _(): return bark("398724", 0, 1.2)
@snd("bark_3")
def _(): return bark("398724", 1.4, 2.6)


def kids(number, a, b): return street(env(hp(rec(number, a, b), 220), .04, .2), .2, .5)
@snd("kids_1")
def _(): return kids("184616", 0, 1.6)
@snd("kids_2")
def _(): return kids("184618", 0, 1.0)
@snd("kids_3")
def _(): return kids("416703", .8, 2.8)


@snd("fountain", True)
def _(): return loop(even(hp(rec("156969", 1, 15), 200), 2), 1, 2)


@snd("grill", True)
def _(): return loop(even(hp(rec("188234", 1, 13), 250), 2), 1, 1.5)


# ---------------------------------------------------------------- rewards, in D major like the music

def mallet(hz, secs=.8):  # a warm marimba bar
    t = T(secs)
    return env(np.sin(2 * np.pi * hz * t) * np.exp(-t / .22) + .28 * np.sin(2 * np.pi * hz * 3.93 * t) * np.exp(-t / .05) + .1 * np.sin(2 * np.pi * hz * 9.2 * t) * np.exp(-t / .015), .001, .1)


@snd("star")
def _(): return street(mix((unit(mallet(587.3)), 0, 0), (unit(mallet(880)), 0, .07)), .2, .5)
