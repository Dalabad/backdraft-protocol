"""Lights Over Town: quiet time between calls, evening mood. D major, 3/4, 88 bars, loops seamlessly."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from orch import Score, render, ROOT, n
from theory import voice, bass_note, chord

BPB = 3
HARMONY = (
    "Dadd9|Dadd9|Gmaj7/D|Gmaj7/D|Bm7|Gmaj7|Em7|A7sus4|"                                      # 0  dusk
    "Dadd9|D/F#|Gmaj7|Gmaj7|Bm7|F#m7|Gmaj7|A7sus4|"                                          # 8  cello song
    "Dadd9|D/F#|Gmaj7|Em7|G/B|A7sus4|Dadd9|Dadd9|"
    "Bm7|Bm7/A|Gmaj7|D/F#|Em7|Em7|Asus4|A|Bm7|Bm7/A|Gmaj7|D/F#|Em7|A7sus4|Dadd9|Dadd9|"      # 24 clarinet, flute
    "Dadd9|Gm/D|Dadd9|D7|"                                                                   # 40 breath
    "Gmaj7|Gmaj7|D/F#|D/F#|Em7|Em7|Bm7|Bm7|Gmaj7|A/G|F#m7|Bm7|Em7|G/A|Dadd9|D/F#|"           # 44 horn, low violins
    "Gmaj7|A/G|D/F#|Bm7|Em7|A7sus4|Dadd9|D7|Gmaj7|Gm|D/F#|Bm7|Em7|A7sus4|Dadd9|Dadd9|"       # 60 piano
    "Gmaj7|D/F#|Em7|D|Gmaj7|D/F#|Em7|A7sus4|Bm7|Gmaj7|Em7|A7sus4"                            # 76 lights
).split("|")
BARS = len(HARMONY)
assert BARS == 88
SECTIONS = [("dusk", 0, 8), ("cello", 8, 24), ("clarinet", 24, 32), ("flute", 32, 40), ("breath", 40, 44),
            ("horn", 44, 52), ("violins", 52, 60), ("piano", 60, 76), ("lights", 76, 84), ("last", 84, 88)]

s = Score(bpm=88, beats=BARS * BPB, seed=42)


def at(bar, beat=0.0):
    return bar * BPB + beat


def upper(bar):
    """Chord for the voices above the bass. G major 7 is spelled without its root, which would rub against F#."""
    sym = HARMONY[bar]
    if sym.startswith("Gmaj7"):
        return "Gadd9" if bar == 52 else "Bm7"
    return sym


# The pulse breathes a little at the end of each paragraph.
s.set_tempo((0, 87), (at(7), 87), (at(7, 2), 83), (at(8), 88), (at(22), 88), (at(23, 2), 84), (at(24), 90),
            (at(38), 90), (at(40), 85), (at(43, 2), 83), (at(44), 87), (at(58), 87), (at(59, 2), 83), (at(60), 88),
            (at(74), 88), (at(75, 2), 84), (at(76), 88), (at(86), 87), (at(BARS), 85))

cello = s.track("cello", "vc", 1.5, pan=.22, dist=.28)
clar = s.track("clar", "clar", 2.5, dist=.40)
flute = s.track("flute", "flute", 0.5)
horn = s.track("horn", "horn", 0)
v1 = s.track("v1", "vln", 0)
piano = s.track("piano", "piano", 1)
pmel = s.track("pmel", "piano", 6.5)
v2 = s.track("v2", "vln", -7, pan=-.30, dist=.45)
vla = s.track("vla", "vla", -6)
vc = s.track("vc", "vc", -6, pan=.45)
cb = s.track("cb", "cb", -6)

# ---------------------------------------------------------------- melodies
cello.line(at(8), [("F#3", 1.5, 2), ("G3", .5, -3), ("A3", 1), ("D4", 2, 5), ("A3", 1), ("B3", 4, 3), ("A3", 1), ("G3", 1, -2),
                   ("F#3", 2, 2), ("D3", 1), ("E3", 2, 2), ("C#3", 1, -2), ("D3", 1), ("G3", 1), ("B3", 1, 3), ("A3", 2.7)], 66)
cello.line(at(16), [("F#3", 1.5, 2), ("G3", .5, -3), ("A3", 1), ("D4", 2, 4), ("E4", 1, 2), ("F#4", 2, 6), ("D4", 1), ("B3", 3, 2),
                    ("D4", 1.5, 3), ("B3", .5, -3), ("G3", 1), ("A3", 2, 2), ("E3", 1, -2), ("F#3", 2), ("E3", 1, -3),
                    ("D3", 2.8, -2)], 66)
clar.line(at(24), [("D4", 1), ("F#4", 2, 3), ("A4", 2, 4), ("F#4", 1), ("B4", 2, 5), ("A4", 1), ("F#4", 2.8),
                   (None, .2), ("G4", 1.5, 3), ("F#4", .5, -3), ("E4", 1), ("B3", 2), ("E4", 1), ("D4", 3, 2), ("C#4", 2, -3)], 64)
flute.line(at(32), [("D4", 1), ("F#4", 2, 3), ("A4", 2, 3), ("B4", 1, 2), ("D5", 2, 5), ("B4", 1), ("A4", 2.8),
                    (None, .2), ("G4", 1.5, 2), ("A4", .5, -3), ("B4", 1, 2), ("A4", 2), ("G4", 1, -2), ("F#4", 5, -1)], 64)
clar.line(at(34), [("D4", 3), ("D4", 3), ("B3", 3), ("D4", 3), ("A3", 5, -3)], 54)

horn.line(at(44), [("D4", 2, 2), ("B3", 1), ("D4", 2), ("E4", 1), ("F#4", 2, 4), ("E4", 1), ("D4", 2), ("A3", 1, -2),
                   ("B3", 3), ("B3", 1), ("D4", 1), ("G4", 1, 3), ("F#4", 5, 3)], 58)
v1.line(at(52), [("D4", 1), ("G4", 1), ("B4", 1, 3), ("C#5", 2, 4), ("A4", 1), ("E4", 1), ("F#4", 1), ("A4", 1, 2), ("D5", 3, 5),
                 ("B4", 1.5, 2), ("A4", .5, -3), ("G4", 1), ("A4", 1), ("G4", 1), ("D4", 1, -2), ("F#4", 4.5)], 62)
horn.line(at(56), [("B3", 3), ("D4", 3), ("A3", 5)], 46)

pmel.line(at(60), [("D5", 2, 4), ("B4", 1), ("A4", 2), ("E4", 1, -2), ("F#4", 1.5, 2), ("G4", .5, -3), ("A4", 1, 2), ("F#4", 3),
                   ("G4", 1), ("B4", 2, 4), ("A4", 2), ("E4", 1, -2), ("F#4", 3, 2), ("A4", 1), ("C5", 2, 3),
                   ("B4", 2, 2), ("D5", 1, 3), ("D5", 2, 3), ("Bb4", 1, -2), ("A4", 3), ("F#4", 1), ("A4", 1), ("D5", 1, 4),
                   ("B4", 1.5, 2), ("A4", .5, -3), ("G4", 1), ("E4", 2), ("G4", 1), ("F#4", 5, -2)], 62, legato=False)
cello.line(at(60), [("B3", 3), ("C#4", 3), ("D4", 3), ("D4", 3), ("B3", 3), ("A3", 3), ("A3", 3), ("C4", 3),
                    ("B3", 3), ("Bb3", 3), ("A3", 3), ("B3", 3), ("G3", 3), ("A3", 3), ("F#3", 5)], 54)

# one quiet memory of the main theme, answered by the cello
clar.line(at(76), [("D4", 1.5, 2), ("E4", .5, -3), ("F#4", 1), ("A4", 3, 3), ("G4", 2), ("E4", 1), ("F#4", 2.8, -2)], 60)
cello.line(at(80), [("D3", 1.5), ("E3", .5, -3), ("F#3", 1), ("A3", 3, 3), ("B3", 2, 2), ("G3", 1), ("A3", 2.8)], 62)
# the cello steps behind the piano melody
cello.swell((at(24), 0), (at(60), -5), (at(75), -5), (at(80), 0))
horn.line(at(84), [("D4", 3), ("D4", 3), ("B3", 3), ("A3", 2.6, -3)], 46)


# ---------------------------------------------------------------- string bed
def bed(a, b, vel, lo, hi, low=True):
    prev = None
    for bar in range(a, b):
        sym = HARMONY[bar]
        prev = voice(upper(bar), 4, n(lo), n(hi), prev)
        for p in prev[:2]:
            vla.note(at(bar), p, 3, vel, True)
        for p in prev[2:]:
            v2.note(at(bar), p, 3, vel - 2, True)
        if low:
            r = bass_note(sym, n("D2"))
            vc.note(at(bar), r, 3, vel, True)
            cb.note(at(bar), bass_note(sym, n("E1")), 3, vel - 2, True)


bed(2, 8, 56, "D3", "A4")
bed(8, 24, 54, "A3", "D5")     # above the cello song
bed(24, 40, 54, "C3", "F#4")   # below the woodwinds
bed(40, 44, 58, "D3", "B4")
bed(44, 60, 58, "C3", "F#4")
bed(60, 76, 52, "C3", "F#4")
bed(76, 88, 56, "D3", "A4")
for tr in (v2, vla, vc, cb):
    tr.swell((at(2), -5), (at(4), 1), (at(7), 1), (at(8), -1), (at(24), -1), (at(40), 0), (at(42), 1.5), (at(44), 1),
             (at(60), 0), (at(76), 0), (at(84), 1), (at(87), 0), (at(88), -2))


# ---------------------------------------------------------------- piano
def lilt(a, b, vel):
    """Low note, then two soft answers: the pulse of the slow waltz."""
    prev = None
    for bar in range(a, b):
        t, sym = at(bar), HARMONY[bar]
        r = bass_note(sym, n("D2"))
        prev = voice(upper(bar), 3, n("G3") - 2, n("F#4"), prev)
        piano.note(t, r, 3.2, vel + 7)
        piano.chord(t + 1, prev[:2], 2.1, vel - 3, strum=.02)
        piano.note(t + 2, prev[2], 1.2, vel)
        if bar % 2:
            piano.note(t + 2.5, prev[1], .8, vel - 9)


def roll(a, b, vel, top="E4"):
    """Flowing eighths in the tenor register."""
    prev = None
    for bar in range(a, b):
        t, sym = at(bar), HARMONY[bar]
        r = bass_note(sym, n("D2"))
        tones = [p for p in range(r + 6, n(top) + 1) if p % 12 in chord(sym)[1]]
        prev = voice(upper(bar), 3, n("D3"), n(top), prev)
        fifth = next(p for p in tones if p >= r + 7)
        for k, p in enumerate((r, fifth if fifth < prev[0] else prev[0], prev[1], prev[2], prev[1], prev[0])):
            if bar % 4 == 3 and k == 5:
                continue
            piano.note(t + k / 2, p, 3.2 - k / 2, vel + (8 if k == 0 else -3 if k % 2 else 0))


lilt(0, 8, 58)
lilt(8, 24, 53)
roll(24, 40, 48)
lilt(40, 44, 54)
lilt(44, 60, 48)
roll(60, 76, 46, "D4")
lilt(76, 88, 51)
pmel.line(at(3), [(None, 1), ("A4", 1), ("F#4", 4)], 48, legato=False)

if __name__ == "__main__":
    from orch import report
    y, stems = render(s, os.path.join(ROOT, "out", "quiet_b"), lufs=-20)
    print("seconds", round(len(y) / 44100, 1))
    report(s, y, stems, SECTIONS, bpb=BPB)
