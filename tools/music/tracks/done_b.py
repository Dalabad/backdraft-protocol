"""Back to the Station: a call is completed. D major, 22 bars of 4/4 at 104 BPM, plays once and rings out."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from orch import Score, render, ROOT, n
from theory import voice, bass_note, arp

BARS = 22
s = Score(bpm=104, beats=BARS * 4, seed=32)
s.set_tempo((0, 100), (8, 104), (72, 104), (78, 98), (84, 84), (88, 78))

HARMONY = ("Dadd9|G/D|"                 # 0  open bed, safe to fade in over anything
           "D|G|Em7 A|D|"               # 2  clarinet sings, bassoon answers
           "D|G|Em7 A|D|"               # 6  the roles are swapped
           "Bm7|G|D/F#|A7|"             # 10 strings, then the brass smile
           "D|G|Em7 A|D|"               # 14 everybody strolls
           "G|D/F#|Em7 A|D").split("|")  # 18 through the station door
assert len(HARMONY) == BARS
SECTIONS = [("bed", 0, 2), ("clarinet", 2, 6), ("bassoon", 6, 10), ("strings", 10, 14), ("stroll", 14, 18),
            ("home", 18, 22)]

CH = []
for i, bar in enumerate(HARMONY):
    parts = bar.split()
    for k, sym in enumerate(parts):
        CH.append((i * 4 + k * 4 / len(parts), 4 / len(parts), sym))


def chords(a, b):
    return [c for c in CH if a * 4 <= c[0] < b * 4]


clar = s.track("clar", "clar", 3)
bsn = s.track("bsn", "bsn", 3)
flute = s.track("flute", "flute", 1)
oboe = s.track("oboe", "oboe", 0)
v1 = s.track("v1", "vln", 0)
celloline = s.track("celloline", "vc", 0, pan=.30)
horn = s.track("horn", "horn", 0)
horn2 = s.track("horn2", "horn", -2, pan=-.38)
tpt = s.track("tpt", "tpt", -2)
tbn = s.track("tbn", "tbn", -5)
v2 = s.track("v2", "vln", -5, pan=-.28)
vla = s.track("vla", "vla", -4)
vc = s.track("vc", "vc", -3)
vcp = s.track("vc_pz", "vc_pz", 5)
cbp = s.track("cb_pz", "cb_pz", 6)
vlap = s.track("vla_pz", "vla_pz", 4)
vlnp = s.track("vln_pz", "vln_pz", 7)
marimba = s.track("marimba", "marimba", -2)
hand = s.track("hand", "perc", 4, pan=.2, dist=.4)
perc = s.track("perc", "perc", 5)
timp = s.track("timp", "timp", 4)

# ---------------------------------------------------------------- the tune
STROLL = [("D4", .75, 4), ("E4", .25, -6), ("F#4", 1, 2), ("A4", 1, 4), ("F#4", 1, -2),
          ("B4", 1, 6), ("A4", .5), ("G4", .5, -2), ("B4", 1, 3), (None, 1),
          ("G4", .75, 3), ("F#4", .25, -6), ("E4", 1), ("C#4", .5, -2), ("E4", .5), ("A4", 1, 4)]
clar.line(8, STROLL + [("F#4", 1.5, 3)], 72)
bsn.line(15, [("G3", .5), ("D3", .5, -3)], 70)
bsn.line(21.5, [("D3", .5, 2), ("F#3", .5), ("A3", .5, 4), ("F#3", .5), ("D3", .5, -3)], 72)

bsn.line(24, STROLL + [("D4", 1.5, 3)], 78, transpose=-12)
clar.line(31, [("D5", .5), ("B4", .5, -3)], 64)
clar.line(37.5, [("F#4", .5), ("A4", .5, 2), ("D5", .5, 5), ("A4", .5), ("F#4", .5, -3)], 66)

v1.line(40, [("F#4", 1.5, 3), ("E4", .5, -3), ("D4", 1), ("F#4", 1, 2), ("B4", 2, 6), ("A4", 1), ("G4", 1, -2),
             ("A4", 1.5, 4), ("B4", .5), ("A4", 1), ("F#4", 1), ("E4", 2, 2)], 76)
oboe.line(48, [("F#4", 2), ("D4", 2), ("C#4", 2)], 58)
celloline.line(40, [("B2", 2), ("D3", 2), ("G3", 2), ("D3", 2), ("F#3", 2), ("A3", 2), ("G3", 2), ("E3", 2)], 62)
# the brass smile: the station motif, small and dotted
for tr, tune in ((horn, ("A3", "B3", "C#4", "E4")), (horn2, ("E3", "G3", "A3", "C#4")), (tpt, ("C#4", "D4", "E4", "A4"))):
    tr.line(53, [(tune[0], .75, 3), (tune[1], .25, -5), (tune[2], 1, 2), (tune[3], .9, 6)], 78)

LAST = STROLL + [("D5", 2, 6)]
v1.line(56, LAST, 84)
clar.line(56, LAST, 74)
flute.line(56, LAST[:-1] + [("F#4", 2)], 74, transpose=12)
celloline.line(56, [("F#3", 2), ("A3", 2), ("G3", 2), ("B3", 1), ("G3", 1), ("G3", 2), ("E3", 2), ("F#3", 2)], 70)
bsn.line(63, [("G3", .5), ("D3", .5)], 74)
for tr, tune in ((horn, ("D4", "E4", "F#4", "A4")), (horn2, ("A3", "B3", "D4", "F#4")), (tpt, ("F#4", "G4", "A4", "D5")),
                 (tbn, ("D3", "D3", "A3", "D3"))):
    tr.line(69, [(tune[0], .75, 3), (tune[1], .25, -5), (tune[2], 1, 2), (tune[3], .9, 6)], 78)

clar.line(72, [("B4", .75, 2), ("A4", .25, -5), ("G4", 1), ("B4", 1.5, 3)], 64)
bsn.line(76, [("A3", .75, 2), ("F#3", .25, -5), ("D3", 1), ("F#3", 1.5, 2)], 66)
clar.line(80, [("G4", 1), ("F#4", .5, -2), ("E4", .5, -3), ("C#4", 1), ("E4", 1, -2), ("D4", 3.4, -4)], 58)
bsn.note(84, "A3", 3.4, 48)

flute.line(37.5, [("F#5", .5), ("A5", .5, 2), ("D6", .5, 5), ("A5", .5), ("F#5", .5, -3)], 58)
flute.line(72, [("D5", 1), ("B4", 1, -2), ("D5", 1.5)], 56)

# ---------------------------------------------------------------- soft bed
pa = pv = None
for t, d, sym in CH:
    vel = 54 if t < 8 else 48 if t < 40 else 62 if t < 72 else 48
    pa = voice(sym, 2, n("D3"), n("E4"), pa)
    if t < 8 or t >= 40:
        pv = voice(sym, 2, n("B3"), n("A4"), pv)
        for p in pv:
            v2.note(t, p, d, vel - 3, True)
    for p in pa:
        vla.note(t, p, d, vel, True)
    if t < 8 or t >= 72:
        vc.note(t, bass_note(sym, n("D2")), d, vel, True)
horn2.line(0, [("A3", 4), ("B3", 3.8)], 50)
horn.note(4, "D4", 3.8, 48)
for tr in (v2, vla, vc):
    tr.swell((0, -3), (4, 1), (8, -3), (40, -2), (56, 0), (70, 0), (76, -3), (84, -4), (88, -13))
for tr in (clar, bsn):
    tr.swell((0, 0), (84, 0), (88, -9))

# ---------------------------------------------------------------- strolling pizzicato with a skip in it
for t, d, sym in chords(2, 21):
    g = 0 if t < 24 else 2 if t < 40 else 5 if t < 72 else -4 - (t - 72) * .8
    r, low = bass_note(sym, n("E2")), bass_note(sym, n("E1"))
    fifth = arp(sym, r + 5, r + 9)[0]
    mid = voice(sym, 3, n("G3"), n("G4"))
    for k in range(int(d)):
        if k % 2 == 0:
            p = r if k == 0 else fifth
            vcp.note(t + k, p, .7, 68 + g - k * 2)
            cbp.note(t + k, low, .7, 66 + g - k * 3)
        else:
            for p in mid[:2]:
                vlap.note(t + k, p, .5, 58 + g)
            vlnp.note(t + k, mid[2], .5, 56 + g)
            vlap.note(t + k + .75, mid[1], .25, 42 + g)
        m = [p - 12 if p > n("E4") else p for p in mid]
        marimba.note(t + k, m[k % 3], .5, 60 + g + (6 if k == 0 else 0))
        marimba.note(t + k + .75, m[(k + 1) % 3], .25, 48 + g)
vcp.note(84, "D2", 1, 54)
cbp.note(84, "D2", 1, 52)
vcp.note(86, "D2", 1, 40)

# ---------------------------------------------------------------- soft hands
for bar in range(4, 20):
    g = 0 if bar < 14 else 5 if bar < 18 else -6
    for k, p, v in ((0, 65, 40), (1, 63, 34), (1.75, 63, 24), (2, 65, 34), (3, 61, 36), (3.75, 63, 26)):
        hand.note(bar * 4 + k, p, .5, v + g)
for bar in range(14, 18):
    perc.note(bar * 4, 36, 1, 52)
    timp.note(bar * 4, bass_note(chords(bar, bar + 1)[0][2], n("F2")), .5, 54)
tamb = s.track("tamb", "perc", -9, pan=-.3)
for bar in range(10, 18):
    for k, v in ((1, 46), (3, 52), (3.75, 34)):
        tamb.note(bar * 4 + k, 54, .5, v)
perc.note(56, 48, 4, 40)
timp.note(69, "A2", .5, 56)
timp.note(71, "D3", .5, 62)

if __name__ == "__main__":
    from orch import report
    y, stems = render(s, os.path.join(ROOT, "out", "done_b"), lufs=-17, loop=False)
    print("seconds", round(len(y) / 44100, 1))
    report(s, y, stems, SECTIONS)
