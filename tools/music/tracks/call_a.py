"""Rolling Out: call music A, B minor opening into D major, 76 bars of 4/4 at 132 BPM, loops seamlessly."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from orch import Score, render, ROOT, n
from theory import voice, bass_note, arp

HARMONY = (
    "Bm|Bm|G|A|"                                  # 0  engines start
    "Bm|G|D|A|Bm|G|Em7|A|"                        # 4  theme, horns
    "Bm|G|D|A|Bm|G|Em7 A|Bm|"                     # 12 theme, violins with trumpet answers
    "G|A|Bm|D/F#|G|A|Bb|C|"                       # 20 calls between horns and trumpets
    "G|D/F#|Em7|D|G|D/F#|Em7|Asus4 A|"            # 28 open road, light
    "Bm|Bm|Em|Em|G|G|Asus4|A|"                    # 36 build
    "D|A/C#|Bm7|G|D/F#|G|Em7|A|"                  # 44 hopeful statement, brass
    "D|A/C#|Bm7|G|Em7|D/F#|G|A|"                  # 52 hopeful statement, everyone
    "Bm|G|D|A|Bm|G|Em7|A|"                        # 60 theme, full orchestra
    "Bm|G|D|A|G|A|Bm|Bm"                          # 68 low brass takes the theme, then back to the engines
).split("|")
BARS = len(HARMONY)
assert BARS == 76
SECTIONS = [("engines", 0, 4), ("theme1", 4, 12), ("theme2", 12, 20), ("calls", 20, 28), ("light", 28, 36),
            ("build", 36, 44), ("hope1", 44, 52), ("hope2", 52, 60), ("full", 60, 68), ("turn", 68, 76)]

s = Score(bpm=132, beats=BARS * 4, seed=23)
s.set_tempo((0, 132), (110, 132), (112, 130), (142, 130), (146, 132), (174, 132), (176, 129), (238, 129),
            (241, 132), (304, 132))

CH = []
for i, bar in enumerate(HARMONY):
    parts = bar.split()
    for k, sym in enumerate(parts):
        CH.append((i * 4 + k * 4 / len(parts), 4 / len(parts), sym))


def chords(a, b):
    return [c for c in CH if a * 4 <= c[0] < b * 4]


# ---------------------------------------------------------------- melodies
# The theme moves in groups of 3+3+2 eighths, the pulse of the whole track.
HEAD = [("B3", 1.5, 6), ("F#4", 1.5, 4), ("E4", 1),
        ("D4", 1.5, 2), ("G4", 1.5, 4), ("B4", 1, 2),
        ("A4", 2.5, 6), ("F#4", .5, -3), ("E4", .5, -3), ("D4", .5, -3),
        ("E4", 3, 3), ("C#4", 1, -3)]
THEME = HEAD + [("D4", 1.5, 4), ("F#4", 1.5, 4), ("A4", 1, 3),
                ("B4", 2, 6), ("D5", 1, 6), ("B4", 1),
                ("A4", 1.5, 3), ("G4", 1.5), ("E4", 1),
                ("E4", 1), ("F#4", .5), ("G4", .5, 2), ("A4", 2, 5)]
THEME_B = HEAD + [("D4", 1.5, 4), ("F#4", 1.5, 4), ("A4", 1, 3),
                  ("B4", 2, 6), ("D5", 1, 6), ("B4", 1),
                  ("G4", 1.5, 3), ("A4", .5), ("E4", 1), ("C#4", 1),
                  ("B3", 1.5, 6), ("C#4", .5), ("D4", 1, 2), ("F#4", 1, 5)]
HOPE1 = [("D5", 3, 6), ("A4", 1, -2),
         ("C#5", 1.5, 2), ("D5", .5), ("E5", 2, 6),
         ("D5", 2, 3), ("B4", 1), ("A4", 1),
         ("B4", 3, 4), ("A4", 1, -2),
         ("A4", 1.5, 3), ("B4", .5), ("A4", 1), ("F#4", 1),
         ("G4", 2, 2), ("B4", 2, 4),
         ("B4", 1.5, 4), ("A4", .5), ("G4", 1), ("B4", 1, 2),
         ("A4", 3, 5), ("A4", 1, -2)]
HOPE2 = [("D5", 3, 6), ("A4", 1, -2),
         ("C#5", 1.5, 2), ("D5", .5), ("E5", 2, 6),
         ("F#5", 2, 8), ("D5", 1), ("B4", 1),
         ("D5", 3, 4), ("B4", 1, -2),
         ("G4", 1.5, 4), ("A4", .5), ("B4", 1, 2), ("D5", 1, 5),
         ("F#5", 2, 8), ("D5", 2, 2),
         ("E5", 1.5, 6), ("D5", .5), ("B4", 1), ("G4", 1),
         ("A4", 2, 3), ("C#5", 2, 6)]

horn = s.track("horn", "horn", 2.5)
horn2 = s.track("horn2", "horn", 0, pan=-.38)
tpt = s.track("tpt", "tpt", 0)
tpt2 = s.track("tpt2", "tpt", -3, pan=.30)
flute = s.track("flute", "flute", 0)
oboe = s.track("oboe", "oboe", 1)
clar = s.track("clar", "clar", 1)
bsn = s.track("bsn", "bsn", 1)
v1 = s.track("v1", "vln", 1)
v1hi = s.track("v1hi", "vln", 0, pan=-.52)
v2 = s.track("v2", "vln", -4, pan=-.28)
vla = s.track("vla", "vla", -3)
vc = s.track("vc", "vc", -1)
cb = s.track("cb", "cb", 0)
celli = s.track("celli", "vc", 1, pan=.30)
tbn = s.track("tbn", "tbn", -3)
tbn2 = s.track("tbn2", "tbn", -5, pan=.42)
tuba = s.track("tuba", "tuba", -3)

# 0: engines start
horn.line(8, [("D4", 4), ("E4", 3)], 78)
horn2.line(8, [("B3", 4), ("C#4", 3)], 74)

# 4: theme on horns, bassoon and cellos underline it an octave lower
horn.line(16, THEME, 92)
bsn.line(16, THEME, 74, transpose=-12)
celli.line(16, THEME, 70, transpose=-12)
v1.line(36, [("D5", 2), ("G4", 2), ("G4", 2), ("B4", 2), ("C#5", 1), ("D5", .5), ("E5", .5), ("E5", 2)], 72)

# 12: violins, trumpets answer in the gaps
v1.line(48, THEME_B, 90, transpose=12)
v1hi.line(48, THEME_B, 82)
flute.line(48, THEME_B, 76, transpose=12)
horn.line(48, [("F#3", 3), ("A3", 1), ("B3", 3), ("G3", 1), ("A3", 4), ("C#4", 4), ("D4", 3), ("C#4", 1),
               ("B3", 4), ("B3", 2), ("C#4", 2), ("D4", 4)], 78)
for b, line in ((58, [("D4", .75), ("E4", .25), ("F#4", .5), ("A4", .5)]),
                (62, [("A4", .75), ("A4", .25), ("A4", 1)]),
                (70, [("G4", .75), ("A4", .25), ("B4", .5), ("D5", .5)]),
                (76, [("B3", 1.5), ("C#4", .5), ("D4", 1), ("F#4", 1)])):
    tpt.line(b, line, 86)

# 20: horns call, trumpets reply
horn.line(80, [("G3", 1.5, 4), ("A3", .5), ("B3", 1), ("D4", 1, 4), ("E4", 3, 4)], 96)
horn2.line(80, [("G3", 1.5, 4), ("A3", .5), ("B3", 1), ("B3", 1, 2), ("C#4", 3, 4)], 84)
tpt.line(88, [("B3", 1.5, 4), ("C#4", .5), ("D4", 1), ("F#4", 1, 4), ("A4", 3, 4)], 92)
tpt2.line(88, [("B3", 1.5, 4), ("C#4", .5), ("D4", 1), ("D4", 1, 4), ("F#4", 3, 4)], 82)
horn.line(96, [("G4", 1.5, 4), ("A4", .5), ("B4", 1), ("D5", 1, 4), ("C#5", 1.5, 2), ("B4", .5), ("A4", 1), ("E4", 1)], 96)
tpt.line(98, [(None, 1), ("B4", 1), ("A4", 3)], 86)
for b, r in ((104, "Bb3"), (108, "C4")):
    r = n(r)
    for tr, at, up, v in ((horn, 0, 0, 98), (tpt, 2, 12, 92), (horn2, 0, -5, 84), (tpt2, 2, 7, 80)):
        if up in (0, 12):
            tr.line(b + at, [(r + up, .75, 4), (r + up + 2, .25), (r + up + 4, .5), (r + up + 7, .5 if at else 2.5, 4)], v)
        else:
            tr.line(b + at, [(r + up, 1), (r + up + (4 if up < 0 else 0) + (1 if up < 0 else 0), 1 if at else 3)], v)
v1.line(80, [("B4", 2), ("D5", 2), ("C#5", 3), ("E5", 1), ("D5", 2), ("F#5", 2), ("F#5", 2), ("D5", 2), ("G5", 2), ("D5", 2),
             ("E5", 2), ("A5", 2), ("F5", 2), ("Bb5", 2), ("E5", 2), ("G5", 2)], 84)

# 28: open road
LIGHT = [("D5", 2.5, 4), ("B4", .5, -3), ("G4", 1),
         ("A4", 3, 3), ("F#4", 1, -3),
         ("G4", 1.5), ("A4", .5), ("B4", 2, 4),
         ("A4", 3, 2), (None, 1),
         ("D5", 2.5, 4), ("E5", .5), ("D5", 1),
         ("F#5", 2, 7), ("D5", 2),
         ("E5", 1.5, 5), ("D5", .5), ("B4", 1), ("G4", 1),
         ("A4", 2, 2), ("C#5", 2, 5)]
oboe.line(112, LIGHT, 78)
flute.line(128, LIGHT[10:], 76)
v1.line(128, LIGHT[10:], 64)
celli.line(114, [("B3", 2), ("D4", 2), ("A3", 2), ("B3", 2), ("G3", 2), ("F#3", 2), ("A3", 2),
                 ("B3", 2), ("G3", 2), ("A3", 2), ("D4", 2), ("B3", 2), ("G3", 2), ("D4", 2), ("C#4", 2)], 68)
horn.line(136, [("B3", 4), ("D4", 2), ("C#4", 2)], 62)

# 36: build
horn.line(144, [("B3", 1.5, 4), ("C#4", .5), ("D4", 2, 2), ("F#4", 4, 4)], 82)
tpt.line(152, [("E4", 1.5, 4), ("F#4", .5), ("G4", 2, 2), ("B4", 4, 4)], 82)
horn.line(152, [("B3", 4), ("G4", 4)], 80)
for tr, v in ((horn, 94), (tpt, 88)):
    tr.line(160, [("G4", 1.5, 4), ("A4", .5), ("B4", 2, 2), ("D5", 4, 4)], v)
tpt2.line(160, [("D4", 1.5, 4), ("D4", .5), ("G4", 2, 2), ("B4", 4, 4), ("A4", 4), ("A4", 4)], 80)
tpt.line(168, [("D5", 4), ("C#5", 1), ("D5", .5), ("C#5", .5), ("E5", 2, 6)], 92)
horn.line(168, [("D4", 4), ("E4", 2), ("G4", 2)], 92)
v1.line(152, [("G5", 4), ("E5", 4), ("D5", 2), ("G5", 2), ("B5", 4), ("A5", 4), ("A5", 2), ("C#6", 2)], 82)

# 44: hopeful statement
tpt.line(176, HOPE1, 98)
horn.line(176, HOPE1, 100, transpose=-12)
v1.line(176, [("F#5", 4), ("E5", 2), ("A5", 2), ("F#5", 4), ("D5", 2), ("G5", 2), ("F#5", 2), ("A5", 2), ("B5", 2), ("G5", 2),
              ("G5", 4), ("E5", 1), ("F#5", .5), ("G5", .5), ("A5", 2)], 86)
v1.line(208, HOPE2, 100)
v1hi.line(208, HOPE2[:8] + [("B4", 3), ("G4", 1), ("E4", 2), ("G4", 2), ("D5", 2), ("A4", 2), ("B4", 2), ("G4", 2),
                              ("E4", 2), ("A4", 2)], 86)
flute.line(208, HOPE2, 88, transpose=12)
tpt.line(208, [("F#4", 3), ("F#4", 1), ("E4", 2), ("A4", 2), ("F#4", 2), ("B4", 2), ("B4", 3), ("G4", 1), ("G4", 2), ("G4", 2),
               ("A4", 4), ("B4", 2), ("D5", 2), ("C#5", 2), ("E5", 2)], 88)
# horn countermelody carries the main theme's motif under the long notes
horn.line(208, [("D4", 1.5, 4), ("E4", .5), ("F#4", 1), ("A4", 1, 4), ("E4", 4), ("D4", 2), ("F#4", 2),
                ("G3", 1.5, 4), ("A3", .5), ("B3", 1), ("D4", 1, 4), ("E4", 4), ("D4", 1.5, 4), ("E4", .5), ("F#4", 1),
                ("A4", 1, 4), ("B4", 2), ("G4", 2), ("E4", 2), ("A4", 2)], 98)

# 60: theme, full orchestra
horn.line(240, THEME, 106)
tpt.line(240, THEME, 98)
v1.line(240, [("D5", 3), ("F#5", 1), ("G5", 3), ("D5", 1), ("F#5", 2), ("A5", 2), ("E5", 4), ("F#5", 3), ("A5", 1),
              ("G5", 2), ("B5", 2), ("G5", 3), ("B5", 1), ("A5", 2), ("C#5", 2)], 92)
v1hi.line(240, THEME, 88, transpose=12)
flute.line(240, [("D6", 3), ("F#6", 1), ("D6", 4), ("F#5", 2), ("A5", 2), ("E6", 4), ("D6", 4), ("D6", 4), ("B5", 4),
                 ("C#6", 4)], 80)
tpt2.line(256, [("B3", 1.5), ("D4", 1.5), ("F#4", 1), ("G4", 2), ("B4", 1), ("G4", 1), ("E4", 3), ("B3", 1),
                ("C#4", 2), ("E4", 2)], 84)

# 68: low brass takes the head of the theme, trumpets lift out of it
LOW = HEAD[:-1] + [("C#4", 1, -4)]
tbn.line(272, LOW, 104, transpose=-12)
tbn2.line(272, LOW, 96, transpose=-12)
tuba.line(272, LOW, 92, transpose=-24)
celli.line(272, LOW, 96, transpose=-12)
bsn.line(272, LOW, 84, transpose=-12)
horn.line(280, [("F#4", 4), ("E4", 4)], 68)
for b, r in ((288, "G4"), (292, "A4")):
    r = n(r)
    tpt.line(b, [(r, .75, 4), (r + 2, .25), (r + 4, .5), (r + 7, 2, 4)], 88)
    horn.line(b, [(r - 12, .75, 4), (r - 10, .25), (r - 8, .5), (r - 5, 2.5, 4)], 92)
horn.line(296, [("F#4", 6)], 88)
horn2.line(296, [("D4", 6)], 84)
tpt.line(296, [("B4", 3.5)], 80)

# ---------------------------------------------------------------- sustained strings and brass harmony


def bed(a, b, vel, high=True):
    pa = pv = None
    for t, d, sym in chords(a, b):
        pa = voice(sym, 2, n("E3"), n("G4"), pa)
        pv = voice(sym, 2, n("D4"), n("D5"), pv)
        for p in pa:
            vla.note(t, p, d, vel, True)
        if high:
            for p in pv:
                v2.note(t, p, d, vel - 4, True)
        r = bass_note(sym, n("D2"))
        vc.note(t, r + (12 if r < n("G2") else 0), d, vel, True)
        cb.note(t, bass_note(sym, n("E1")), d, vel, True)


bed(2, 12, 66, high=False)
bed(12, 28, 76)
bed(28, 36, 60)
bed(36, 44, 80)
bed(44, 68, 90)
bed(68, 74, 80)
for tr in (v2, vla, vc):
    tr.swell((8, -8), (16, -3), (48, -2), (108, 0), (112, -3), (142, -1), (144, -5), (174, 1), (176, 0), (270, 0),
             (290, 0), (298, -9))
cb.swell((8, -5), (16, 0), (112, 0), (115, -4), (142, -3), (174, 1), (290, 0), (298, -8))


def brass(a, b, vel, short=False):
    prev = None
    for t, d, sym in chords(a, b):
        prev = voice(sym, 2, n("A2"), n("F4"), prev)
        low = bass_note(sym, n("F1"))
        hits = [(0, 1.0), (1.5, 1.0), (3, .8)] if short and d == 4 else [(0, d * .95)]
        for k, q in hits:
            tbn.note(t + k, prev[1], q, vel)
            tbn2.note(t + k, prev[0], q, vel)
            tuba.note(t + k, low, q, vel - 4)


brass(12, 20, 74, short=True)
brass(20, 28, 84)
brass(40, 44, 84)
brass(44, 60, 92)
brass(60, 68, 94, short=True)
brass(72, 74, 90)

# ---------------------------------------------------------------- driving strings
vs = s.track("vln_sp", "vln_sp", 2)
vas = s.track("vla_sp", "vla_sp", 1)
vcs = s.track("vc_sp", "vc_sp", 2)
cbp = s.track("cb_pz", "cb_pz", 6)
vlap = s.track("vla_pz", "vla_pz", 4)
vlnp = s.track("vln_pz", "vln_pz", 3)
piano = s.track("piano", "piano", 0)
ACC = (0, 3, 6)
for t, d, sym in chords(0, 76):
    bar = int(t // 4)
    light = 28 <= bar < 36
    r = bass_note(sym, n("C3"))
    lo = [r] + [p for p in arp(sym, n("C3"), n("C5")) if p > r]
    hi = arp(sym, n("A4"), n("A5"))
    grow = {0: 0, 1: 3, 2: 6, 3: 9}.get(bar, 8)
    if 36 <= bar < 44:
        grow = (bar - 36) * 2
    if bar >= 74:
        grow = 4 - (bar - 74) * 3
    if light:
        grow = -4
    for k in range(int(d * 2)):
        a = 14 if k % 8 in ACC else 0
        if not light:
            vcs.note(t + k / 2, r if r <= n("G3") else r - 12, .4, 62 + a + grow)
            vas.note(t + k / 2, lo[(0, 2, 1, 2, 3, 2, 1, 2)[k % 8] % len(lo)], .4, 58 + a + grow)
        else:
            vas.note(t + k / 2, lo[(0, 2, 3, 2, 1, 2, 3, 2)[k % 8] % len(lo)], .4, 56 + a * .6 + grow)
    # sixteenths enter with the third bar and rest during the light section
    if bar >= 2 and not light and not 36 <= bar < 38 and bar < 75:
        for k in range(int(d * 4)):
            i = (0, 1, 2, 1, 0, 1, 3, 2)[k % 8]
            a = 10 if k % 16 in (0, 6, 12) else 0
            vs.note(t + k / 4, hi[min(i, len(hi) - 1)], .2, 50 + a + grow)
    if light:
        for k in (0, 1.5, 3):
            if k < d:
                cbp.note(t + k, bass_note(sym, n("E1")), .8, 72 if k == 0 else 60)
        v = voice(sym, 3, n("A3"), n("B4"))
        for k in range(1, int(d), 2):
            vlap.note(t + k, v[0], .5, 62)
            vlap.note(t + k, v[1], .5, 60)
            vlnp.note(t + k, v[2], .5, 60)
            vlnp.note(t + k + .5, v[2], .5, 48)
        m = arp(sym, n("D4"), n("D5"))
        for k in range(int(d * 2)):
            clar.note(t + k / 2, m[(0, 1, 2, 1, 0, 1, 2, 1)[k % 8] % len(m)], .42, 56 + (6 if k % 8 in ACC else 0), k > 0)
    # low piano doubles the bass accents for bite, never the high register
    if not light and bar >= 1:
        low = bass_note(sym, n("D2"))
        for k, v in ((0, 78), (1.5, 66), (3, 72)):
            if k < d:
                piano.note(t + k, low, .6, v + grow / 2)
                piano.note(t + k, low + 12, .6, v - 6 + grow / 2)

# ---------------------------------------------------------------- dynamics
for tr in (horn, tpt, tpt2, v1, v1hi, flute):
    tr.swell((0, 0), (174, 0), (176, -2.5), (268, -2.5), (272, -1), (304, 0))
for tr in (vs, vas):
    tr.swell((0, 1), (16, 0), (48, -1), (110, 0), (144, 0), (176, -2), (268, -2), (276, 1), (304, 1))

# ---------------------------------------------------------------- percussion
timp = s.track("timp", "timp", 7)
roll = s.track("roll", "timp_r", 2)
perc = s.track("perc", "perc", 5)
snare = s.track("snare", "perc", 3, pan=.05)
drum = s.track("drum", "perc", 4, pan=-.2, dist=.45)
tamb = s.track("tamb", "perc", -6, pan=-.3)
BD, TAP, SN, SNR, CRASH, SUSC, TAMB = 36, 37, 38, 39, 49, 48, 54

for bar in range(76):
    b, sym = bar * 4, chords(bar, bar + 1)[0][2]
    r = bass_note(sym, n("F2"))
    light, big = 28 <= bar < 36, 44 <= bar < 68
    lift = 8 if big else (bar * 2 if bar < 4 else 4)
    if 36 <= bar < 44:
        lift = (bar - 36) * 1.4 - 2
    if bar >= 74:
        lift = 2 - (bar - 74) * 4
    if light:
        # hand drums and tambourine only
        for k, p, v in ((0, 65, 50), (1.5, 63, 44), (2.5, 63, 36), (3, 65, 46), (3.5, 61, 38)):
            drum.note(b + k, p, .5, v)
        for k in (1, 3):
            tamb.note(b + k, TAMB, .4, 50)
        continue
    for k, v in ((0, 82), (1.5, 62), (3, 70)):
        timp.note(b + k, r, .5, v + lift)
    perc.note(b, BD, 1, 74 + lift)
    perc.note(b + 1.5, BD, 1, 56 + lift)
    if big:
        perc.note(b + 2.5, BD, 1, 58)
    for k, p, v in ((0, 65, 66), (.5, 63, 44), (1.5, 65, 60), (2, 63, 48), (2.5, 61, 44), (3, 65, 62), (3.5, 63, 50)):
        drum.note(b + k, p, .4, v + lift)
    if bar >= 2 and not 36 <= bar < 38:
        for k in range(16):
            v = (56, 28, 36, 30, 76, 30, 50, 34, 42, 30, 40, 34, 78, 32, 46, 42)[k]
            if bar % 8 == 3 and k >= 12:
                v = (72, 60, 66, 74)[k - 12]
            snare.note(b + k / 4, SN if v > 58 else TAP, .2, v + lift * .7)
    if big or 20 <= bar < 28:
        for k in range(8):
            tamb.note(b + k / 2, TAMB, .4, 60 if k % 4 == 2 else 42)

for b, v in ((0, 74), (16, 82), (48, 78), (80, 86), (176, 98), (208, 94), (240, 98), (272, 86)):
    perc.note(b, CRASH, 4, v)
for b, v in ((16, 60), (80, 62), (112, 50), (176, 82), (208, 64), (240, 70)):
    perc.note(b, SUSC, 4, v)
for b, p in ((108, "C3"), (172, "A2"), (236, "A2")):
    roll.note(b, p, 3.8, 80)
    roll.swell((b, -9), (b + 3.8, 2))
snare.note(172, SNR, 4, 72)

if __name__ == "__main__":
    from orch import report
    y, stems = render(s, os.path.join(ROOT, "out", "call_a"), lufs=-15.0)
    report(s, y, stems, SECTIONS)
    print("seconds", round(len(y) / 44100, 1))
