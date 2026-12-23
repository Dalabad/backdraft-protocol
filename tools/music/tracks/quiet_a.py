"""Coffee in the Yard: quiet time between calls. D major, lightly swung 4/4, 72 bars, loops seamlessly."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from orch import Score, render, ROOT, n
from theory import voice, bass_note, arp

BARS = 72
s = Score(bpm=92, beats=BARS * 4, seed=23)

HARMONY = (
    "D|G6|D|G6|Bm7|Em7|G6|A7sus4|"                  # 0  groove
    "D|G6|Em7|A7sus4|D|Bm7|G6|A7sus4|"              # 8  clarinet tune
    "D|F#m7|G6|A|Bm7|G6|Em7|A7sus4|"                # 16 oboe answer
    "G6|D/F#|Em7|D|C|G/B|Em7|A7sus4|"               # 24 piano alone
    "G6|A/G|F#m7|Bm7|Em7|A7sus4|D|D|"               # 32 horn
    "G6|D/F#|Em7|Bm7|C|G|A7sus4|A|"                 # 40 oboe and clarinet together
    "Bm7|F#m7|G6|D|Bm7|F#m7|G6|A|"                  # 48 plucked strings
    "D|G6|Em7|A7sus4|D|Bm7|G6|A7sus4|"              # 56 tune handed round
    "D|G6|D|G6|Bm7|Em7|G6|A7sus4"                   # 64 back to the groove
).split("|")
assert len(HARMONY) == BARS
SECTIONS = [("groove", 0, 8), ("clarinet", 8, 16), ("oboe", 16, 24), ("piano", 24, 32), ("horn", 32, 40),
            ("duet", 40, 48), ("plucked", 48, 56), ("round", 56, 64), ("back", 64, 72)]


def bars(*spans):
    return [(b, HARMONY[b]) for a, z in spans for b in range(a, z)]


# ---------------------------------------------------------------- short phrases with rests between them
clar = s.track("clar", "clar", 1)
oboe = s.track("oboe", "oboe", -1)
bsn = s.track("bsn", "bsn", 2)
horn = s.track("horn", "horn", 1, dist=.8)

TUNE = [(None, .5), ("A4", .5, -3), ("B4", .5), ("A4", 1, 3), ("F#4", .5), ("E4", 1, -2),
        ("D4", 1.5, 2), ("E4", .5, -3), ("B3", 1.5, -2)]
TUNE2 = [(None, .5), ("A4", .5, -3), ("B4", .5), ("D5", 1, 5), ("B4", .5), ("A4", 1),
         ("F#4", 1.5, 2), ("E4", .5, -3), ("D4", 1.5, -2)]
ANSWER = [(None, 1), ("G3", .5), ("B3", .5), ("A3", 1, 2), ("G3", 1, -2), ("E3", 2, -2)]
CLOSE = [(None, 1), ("E4", .5), ("G4", .5), ("B4", 1, 4), ("A4", 1), ("E4", 2.5, -3)]

clar.line(32, TUNE, 62)
bsn.line(40, ANSWER, 60)
clar.line(48, TUNE2, 64)
clar.line(56, CLOSE, 60)

oboe.line(64, [(None, .5), ("D5", .5), ("C#5", .5, -3), ("A4", 1.5, 3), ("F#4", 1, -2), ("A4", 2.5)], 58)
clar.line(76, [(None, 1), ("E4", .5, -3), ("A4", .5), ("C#5", 1.5, 2)], 54)
oboe.line(80, [(None, .5), ("D5", .5), ("C#5", .5, -3), ("B4", 1.5, 3), ("F#4", 1, -2),
               ("B4", 1.5, 3), ("A4", .5, -3), ("G4", 1.5, -2)], 60)

horn.line(128, [("D4", 2), ("B3", 1, -3), ("D4", 1), ("E4", 3, 3)], 56)
oboe.line(136, [(None, 1), ("A4", 1), ("F#4", 1, -3), ("A4", 1), ("B4", 2.5, 2)], 52)
horn.line(144, [("G4", 1.5, 3), ("F#4", .5, -3), ("E4", 1), ("D4", 1, -2), ("E4", 2), ("A3", 1.5, -4)], 58)

oboe.line(160, [("B4", 1.5, 3), ("A4", .5, -3), ("G4", 1), ("D5", 1, 3), ("A4", 2.5)], 58)
clar.line(160, [("D4", 1.5, 3), ("E4", .5, -3), ("B3", 1), ("G4", 1, 3), ("F#4", 2.5)], 58)
oboe.line(176, [("G4", 1), ("C5", 1.5, 4), ("B4", .5, -3), ("G4", 1), ("D5", 1.5, 3), ("B4", .5, -3), ("G4", 1.5, -2)], 58)
clar.line(176, [("E4", 1), ("G4", 1.5, 4), ("D4", .5, -3), ("E4", 1), ("G4", 1.5, 3), ("D4", .5, -3), ("B3", 1.5, -2)], 58)

bsn.line(200, [(None, .5), ("D3", .5), ("G3", .5), ("B3", 1, 4), ("A3", .5, -2), ("G3", 1),
               ("F#3", 1.5, 2), ("E3", .5, -3), ("D3", 1.5)], 62)
clar.line(216, [(None, .5), ("D4", .5), ("G4", .5), ("B4", 1, 4), ("A4", .5, -2), ("G4", 1),
                ("E4", 1.5, 2), ("D4", .5, -3), ("C#4", 1.5)], 58)

bsn.line(224, TUNE, 64, transpose=-12)
clar.line(232, ANSWER, 58, transpose=12)
horn.line(240, TUNE2, 56, transpose=-12)
oboe.line(248, CLOSE, 56)

# a glance at the main theme before the loop closes
horn.line(264, [("D4", 1.5, 3), ("E4", .5, -4), ("F#4", 1), ("A4", 1, 2), ("B4", 2.5, 2)], 50)

# ---------------------------------------------------------------- groove
cbp = s.track("cb_pz", "cb_pz", 1)
vcp = s.track("vc_pz", "vc_pz", 2)
vlap = s.track("vla_pz", "vla_pz", 5)
vlnp = s.track("vln_pz", "vln_pz", 4)
marimba = s.track("marimba", "marimba", 1.5)
piano = s.track("piano", "piano", 1)
hand = s.track("hand", "perc", 3, pan=.2, dist=.4)

for b, sym in bars((0, BARS)):
    t, r = b * 4, bass_note(sym, n("E1"))
    fifth = arp(sym, r + 5, r + 9)[0]
    cbp.note(t, r, 1.4, 62)
    cbp.note(t + 2, fifth, 1.2, 54)
    if b % 2:
        following = bass_note(HARMONY[(b + 1) % BARS], n("E1"))
        cbp.note(t + 3.5, following if abs(following - r) > 1 else fifth, .5, 44)

prev = None
for b, sym in bars((0, 16), (32, 40), (48, 72)):
    prev = voice(sym, 3, n("F#3"), n("F#4"), prev)
    lo, mid, top = prev
    pattern = ((0, lo, 60), (1.5, mid, 54), (2, top, 50), (3.5, mid, 46)) if b % 2 == 0 else \
        ((.5, mid, 50), (1.5, top, 54), (2.5, mid, 46), (3, lo, 52))
    for k, p, v in pattern:
        marimba.note(b * 4 + k, p, .5, v)

# plucked inner strings: light off-beats, then the main colour of the middle section
prev = None
for b, sym in bars((8, 16), (40, 48), (56, 64)):
    prev = voice(sym, 2, n("D4"), n("C5"), prev)
    for p in prev:
        vlap.note(b * 4 + 1, p, .5, 46)
        if b % 2:
            vlap.note(b * 4 + 3, p, .5, 42)
prev = None
for b, sym in bars((48, 56)):
    prev = voice(sym, 3, n("D4"), n("D5"), prev)
    t, low = b * 4, bass_note(sym, n("E2"))
    order = ((0, low), (1, prev[0]), (1.5, prev[1]), (2.5, prev[2]), (3, prev[1])) if b % 2 == 0 else \
        ((0, low), (.5, prev[0]), (1.5, prev[2]), (2, prev[1]), (3, prev[0]), (3.5, prev[1]))
    for i, (k, p) in enumerate(order):
        (vcp if i == 0 else vlnp if p == prev[2] else vlap).note(t + k, p, .5, 60 - (0 if i == 0 else 4))

for b, _ in bars((2, 24), (32, 48), (56, 72)):
    for k, p, v in ((1, 61, 26), (3, 65, 32), (3.5, 65, 25)) if b % 2 == 0 else ((1, 61, 26), (2.5, 63, 24), (3, 65, 30)):
        hand.note(b * 4 + k, p, .5, v)

# brushed taps give the groove some air
brush = s.track("brush", "perc", -10, pan=-.25, dist=.75)
for b, _ in bars((4, 24), (32, 48), (56, 72)):
    for k, v in ((1, 32), (2.5, 22), (3, 34)) if b % 2 == 0 else ((1, 32), (1.5, 20), (3, 34), (3.5, 22)):
        brush.note(b * 4 + k, 37, .3, v)

# ---------------------------------------------------------------- piano in the middle register
prev = None
for b, sym in bars((4, 8), (16, 24), (40, 48), (56, 72)):
    prev = voice(sym, 3, n("A3"), n("A4"), prev)
    hits = ((1.5, 1.2, 50), (3, .8, 44)) if b % 2 == 0 else ((0, 1.4, 48), (2.5, 1.3, 46))
    for k, d, v in hits:
        piano.chord(b * 4 + k, prev, d, v, strum=.02)

prev = None
for b, sym in bars((24, 32)):
    prev = voice(sym, 3, n("A3"), n("B4"), prev)
    low = bass_note(sym, n("D3"))
    figure = (low, prev[0], prev[1], prev[2], None, prev[1], prev[0], None) if b % 2 == 0 else \
        (low, None, prev[1], prev[0], prev[2], None, None, None)
    for k, p in enumerate(figure):
        if p is not None:
            piano.note(b * 4 + k / 2, p, 2.2, 56 + (4 if k == 0 else 0))
piano.line(107, [("A4", .5), ("B4", .5, 2)], 54)
piano.line(109.5, [("D5", .5, 3), ("B4", .5), ("A4", 1.5)], 54)
piano.line(125.5, [("G4", .5), ("A4", .5), ("D4", 1.5)], 52)
for b0 in (72, 88, 152, 184, 276):
    b = b0 // 4
    a = voice(HARMONY[b], 3, n("D4"), n("C5"))
    piano.line(b0 + 1, [(a[2], .5, 2), (a[1], .5), (a[0], 1.5)], 50)

# ---------------------------------------------------------------- soft strings
vla = s.track("vla", "vla", -7)
vc = s.track("vc", "vc", -5)
v2 = s.track("v2", "vln", -7, pan=-.28)
pa = pv = pc_ = None
for b, sym in bars((16, 48), (56, 68)):
    t = b * 4
    pc_ = voice(sym, 1, n("G2"), n("F#3"), pc_)
    pa = voice(sym, 2, n("F#3"), n("E4"), pa)
    vc.note(t, bass_note(sym, n("G2")), 4, 52, True)
    for p in pa:
        vla.note(t, p, 4, 50, True)
    if 32 <= b < 48 or 60 <= b < 68:
        pv = voice(sym, 2, n("D4"), n("C5"), pv)
        for p in pv:
            v2.note(t, p, 4, 46, True)
for tr in (vla, vc, v2):
    tr.swell((60, -10), (72, -2), (94, 0), (128, 1), (150, 0), (180, 0), (191, -8),
             (222, -10), (236, -1), (252, 0), (262, -3), (272, -14))

for tr in (cbp, piano):
    tr.swell((0, 1.5), (28, 1.5), (34, 0), (260, 0), (287, 1.5))
marimba.swell((0, 1), (28, 1), (33, -1), (60, -1), (128, -3), (160, -2.5), (192, -.5), (220, -.5), (226, -3),
              (254, -3), (262, 0), (287, 1))

# ---------------------------------------------------------------- light swing on every off-beat eighth
SWING = .09


def swung(beat):
    return beat + SWING if abs(beat % 1 - .5) < .03 else beat


for tr in s.tracks:
    tr.notes = [(swung(b), p, max(.1, swung(b + d) - swung(b)), v, leg) for b, p, d, v, leg in tr.notes]

if __name__ == "__main__":
    from orch import report
    y, stems = render(s, os.path.join(ROOT, "out", "quiet_a"), lufs=-20)
    print("seconds", round(len(y) / 44100, 1))
    report(s, y, stems, SECTIONS)
