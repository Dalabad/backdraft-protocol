"""Everyone Safe: a call is completed. D major, 19 bars of 4/4 at 88 BPM, plays once and rings out."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from orch import Score, render, ROOT, n
from theory import voice, bass_note, arp

BARS = 19
s = Score(bpm=88, beats=BARS * 4, seed=31)
s.set_tempo((0, 88), (36, 90), (39, 84), (40, 88), (52, 88), (56, 84), (68, 80), (72, 70), (76, 66))

HARMONY = ("Dadd9|G/D|"                       # 0  open bed, safe to fade in over anything
           "D|G|Bm7|Asus4 A|"                 # 2  horn
           "G|D/F#|Em7|Asus4 A|"              # 6  strings bloom
           "D|G|D/F#|Em7 A|"                  # 10 the one peak
           "Bm7|G|D/F#|Asus4 A|D").split("|")  # 14 tender ending
assert len(HARMONY) == BARS
SECTIONS = [("bed", 0, 2), ("horn", 2, 6), ("bloom", 6, 10), ("peak", 10, 14), ("tender", 14, 19)]

CH = []
for i, bar in enumerate(HARMONY):
    parts = bar.split()
    for k, sym in enumerate(parts):
        CH.append((i * 4 + k * 4 / len(parts), 4 / len(parts), sym))


def chords(a, b):
    return [c for c in CH if a * 4 <= c[0] < b * 4]


horn = s.track("horn", "horn", 3)
horn2 = s.track("horn2", "horn", 0, pan=-.38)
tpt = s.track("tpt", "tpt", -2)
flute = s.track("flute", "flute", -2)
oboe = s.track("oboe", "oboe", 1)
clar = s.track("clar", "clar", -1)
bsn = s.track("bsn", "bsn", -2)
v1 = s.track("v1", "vln", 2)
v1lo = s.track("v1lo", "vln", -2, pan=-.35)
v2 = s.track("v2", "vln", -4, pan=-.28)
vla = s.track("vla", "vla", -3)
celloline = s.track("celloline", "vc", 2, pan=.30)
vc = s.track("vc", "vc", -2)
cb = s.track("cb", "cb", -2)
tbn = s.track("tbn", "tbn", -5)
tbn2 = s.track("tbn2", "tbn", -6, pan=.42)
tuba = s.track("tuba", "tuba", -6)
piano = s.track("piano", "piano", 1)
harp = s.track("harp", "harp", 1)
timp = s.track("timp", "timp", 7)
roll = s.track("roll", "timp_r", -2)
perc = s.track("perc", "perc", 4)

# ---------------------------------------------------------------- the song
SONG = [("D4", 1.5, 4), ("E4", .5, -3), ("F#4", 1), ("A4", 1, 3),
        ("B4", 2, 6), ("G4", 1, -2), ("B4", 1, 2),
        ("A4", 3, 3), ("F#4", 1, -3),
        ("E4", 1.5, 2), ("F#4", .5, -2), ("E4", 2)]
BLOOM = [("G4", 1.5, 2), ("A4", .5, -2), ("B4", 1, 2), ("D5", 1, 5),
         ("F#5", 2.5, 8), ("E5", .5), ("D5", 1),
         ("E5", 2, 5), ("D5", 1), ("B4", 1, -2),
         ("D5", 2, 4), ("C#5", 1, 2), ("A4", 1)]
PEAK = [("D5", 1.5, 6), ("E5", .5), ("F#5", 1, 4), ("A5", 1, 8),
        ("B5", 2.5, 10), ("A5", .5, 2), ("G5", 1, 2),
        ("A5", 2, 6), ("F#5", 1, 2), ("D5", 1),
        ("G5", 1.5, 4), ("F#5", .5), ("E5", 1), ("C#5", 1, -2),
        ("D5", 3, -8)]

horn.line(8, SONG, 72)
celloline.line(16, [("D3", 2), ("F#3", 1), ("A3", 1), ("G3", 2), ("E3", 2)], 58)
clar.line(20, [(None, 2), ("C#4", 1), ("E4", 1)], 56)

v1.line(24, BLOOM, 80)
clar.line(24, BLOOM[:11], 60)
horn.line(24, [("D4", 2), ("B3", 2), ("A3", 2), ("D4", 2), ("G4", 3, 4), ("E4", 1), ("D4", 2), ("C#4", 2)], 70)
celloline.line(24, [("B3", 2), ("G3", 2), ("D4", 3, 4), ("A3", 1), ("B3", 2), ("G3", 2), ("A3", 4)], 66)

v1.line(40, PEAK, 96)
v1lo.line(40, PEAK, 88, transpose=-12)
flute.line(40, PEAK, 84)
tpt.line(40, [("D4", 1.5, 4), ("E4", .5), ("F#4", 1), ("A4", 1, 4), ("G4", 4, 2), ("F#4", 2), ("A4", 2, 2),
              ("G4", 2), ("E4", 2), ("D4", 2, -14)], 80)
horn.line(40, [("A3", 1), ("D4", 2, 4), ("F#4", 1), ("D4", 1), ("G4", 2, 6), ("D4", 1), ("A4", 3, 6), ("F#4", 1),
               ("E4", 2, 2), ("C#4", 2), ("F#4", 3, -12)], 92)
horn2.line(40, [("F#3", 4), ("B3", 4), ("D4", 4), ("B3", 2), ("A3", 2), ("B3", 3, -12)], 82)

oboe.line(59, [("F#4", 1, -4), ("G4", 1.5, 2), ("A4", .5, -2), ("B4", 2, 5),
               ("A4", 3, 2), ("F#4", 1, -4), ("E4", 3, -2)], 66)
celloline.line(56, [("B2", 2, -4), ("D3", 2), ("G3", 2), ("D3", 2), ("F#3", 1), ("A3", 1), ("D4", 2, 5),
                    ("D4", 2), ("C#4", 2, -3), ("D4", 4, -8)], 62)
clar.line(72, [("F#4", 3.6)], 44)

# ---------------------------------------------------------------- string bed
pa = pv = None
for t, d, sym in CH:
    vel = 54 if t < 8 else 60 if t < 24 else 70 if t < 40 else 88 if t < 56 else 54
    pa = voice(sym, 2, n("D3"), n("E4"), pa)
    pv = voice(sym, 2, n("B3"), n("A4"), pv)
    hold = d if t < 72 else 4
    for p in pa:
        vla.note(t, p, hold, vel, True)
    for p in pv:
        v2.note(t, p, hold, vel - 3, True)
    r = bass_note(sym, n("D2"))
    vc.note(t, r, hold, vel, True)
    if t >= 8:
        cb.note(t, bass_note(sym, n("E1")), hold, vel - 4, True)
horn2.line(0, [("A3", 4), ("B3", 4)], 48)
horn2.note(4, "D4", 4, 44)
for tr in (v2, vla, vc, cb):
    tr.swell((0, -4), (4, -1), (8, -3), (22, -2), (36, 0), (40, 0), (44, 1), (54, 0), (57, -3), (68, -3), (73, -6),
             (76, -13))
celloline.swell((0, 0), (72, 0), (76, -9))
clar.swell((0, 0), (72, -1), (76, -9))

# ---------------------------------------------------------------- rolling warmth: piano low, harp only in the peak
for t, d, sym in chords(2, 18):
    tones = arp(sym, n("D3"), n("A4"))
    r = bass_note(sym, n("D2"))
    v = 50 if t < 24 else 56 if t < 40 else 66 if t < 56 else 44
    for k in range(int(d)):
        piano.note(t + k, r if k == 0 else tones[(k * 2) % len(tones)], d - k, v + (6 if k == 0 else 0))
        if t < 56:
            piano.note(t + k + .5, tones[(k * 2 + 1) % len(tones)], d - k - .5, v - 6)
for t, d, sym in chords(10, 14):
    up = arp(sym, n("D3"), n("D5"))
    for k in range(int(d * 4)):
        harp.note(t + k / 4, up[min((k % 8 if k % 16 < 8 else 8 - k % 8), len(up) - 1)], .5, 62 + (6 if k % 4 == 0 else 0))

# ---------------------------------------------------------------- low brass and drums, only where it swells
prev = None
for t, d, sym in chords(8, 14):
    vel = 66 if t < 40 else 84
    prev = voice(sym, 2, n("A2"), n("D4"), prev)
    tbn.note(t, prev[1], d * .97, vel)
    tbn2.note(t, prev[0], d * .97, vel)
    tuba.note(t, bass_note(sym, n("F1")), d * .95, vel - 2)
tbn.note(56, "D3", 3, 60)
tuba.note(56, "B1", 3, 56)
roll.note(36, "A2", 3.9, 74)
roll.swell((36, -12), (40, 1))
for bar in range(10, 14):
    r = bass_note(chords(bar, bar + 1)[0][2], n("F2"))
    timp.note(bar * 4, r, 1, 84)
    timp.note(bar * 4 + 2, r, 1, 62)
    timp.note(bar * 4 + 3.5, r, .5, 52)
    perc.note(bar * 4, 36, 1, 74)
timp.note(56, "B2", 1, 52)
perc.note(24, 48, 4, 40)
perc.note(40, 50, 4, 74)
perc.note(40, 49, 4, 82)
perc.note(44, 51, 4, 56)

if __name__ == "__main__":
    from orch import report
    y, stems = render(s, os.path.join(ROOT, "out", "done_a"), lufs=-17, loop=False)
    print("seconds", round(len(y) / 44100, 1))
    report(s, y, stems, SECTIONS)
