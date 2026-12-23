"""First Light at the Station: main theme, D major, 65 bars of 4/4, loops seamlessly."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from orch import Score, render, ROOT, n
from theory import voice, bass_note, arp

BARS = 65
s = Score(bpm=96, beats=BARS * 4, seed=11)
s.set_tempo((0, 98), (29, 98), (31, 93), (32, 98), (92, 99), (96, 94), (126, 92), (128, 102),
            (156, 105), (159, 98), (160, 103), (226, 103), (228, 96), (234, 92), (254, 88), (259, 80),
            (260, 88))

HARMONY = (
    "D|Cadd9|G|D|D|Cadd9|G|Asus4 A|"                    # 0  morning
    "D|G|Bm7|A|Bm7|G|Em7 A|D|"                         # 8  horn theme
    "D|G|D/F#|Asus4 A|Gmaj9|Em7|Asus4 A7|D D/F#|"       # 16 theme, strings and flute
    "G|A/G|F#m7|Bm7|Em7|D/F#|G|Asus4 A|"                # 24 bridge
    "Bm|G|D|A|Bm|G|Bb|C|"                               # 32 the call
    "D|G|Bm7|A|Bm7|G|Em7 A|D|"                         # 40 full orchestra
    "D|G|D/F#|Asus4 A|Gmaj9|Em7|Asus4 A7|Bb|C|"         # 48 second statement, lifted ending
    "D|G/D|Dadd9|G/D|Bm7|Gmaj9|Em9|Asus4 A"             # 57 home again
).split("|")
assert len(HARMONY) == BARS

# (start beat, length, symbol) for every chord
CH = []
for i, bar in enumerate(HARMONY):
    parts = bar.split()
    for k, sym in enumerate(parts):
        CH.append((i * 4 + k * 4 / len(parts), 4 / len(parts), sym))


def chords(a, b):
    return [c for c in CH if a * 4 <= c[0] < b * 4]


# ---------------------------------------------------------------- melody
THEME = [("D4", 1.5, 4), ("E4", .5, -4), ("F#4", 1), ("A4", 1, 3),
         ("B4", 2.5, 6), ("A4", .5, -4), ("G4", .5, -4), ("F#4", .5, -4),
         ("A4", 1.5, 3), ("F#4", .5, -4), ("D4", 1), ("F#4", 1),
         ("E4", 3, 2), ("A3", 1, -4),
         ("D4", 1.5, 4), ("E4", .5, -2), ("F#4", 1, 2), ("A4", 1, 5),
         ("D5", 2.5, 10), ("C#5", .5), ("B4", .5), ("A4", .5),
         ("G4", 1.5, 4), ("A4", .5, -2), ("F#4", 1), ("E4", 1, -2)]
THEME_END = THEME + [("D4", 3, 0)]
BRIDGE = [("B4", 2, 2), ("A4", 1), ("B4", 1),
          ("C#5", 2.5, 5), ("B4", .5), ("A4", 1),
          ("A4", 2, 3), ("F#4", 1), ("A4", 1),
          ("B4", 3, 4), ("F#4", 1, -4)]
BRIDGE2 = [("G4", 1.5, 2), ("A4", .5), ("B4", 1, 3), ("D5", 1, 5),
           ("A4", 3, 2), ("F#4", 1),
           ("G4", 1.5, 3), ("A4", .5), ("B4", 1, 4), ("E5", 1, 8),
           ("D5", 2, 8), ("C#5", 2, 4)]

horn = s.track("horn", "horn", 2.5)
horn2 = s.track("horn2", "horn", 0, pan=-.38)
tpt = s.track("tpt", "tpt", -1)
tpt2 = s.track("tpt2", "tpt", -4, pan=.30)
flute = s.track("flute", "flute", 0)
picc = s.track("picc", "picc", -4)
oboe = s.track("oboe", "oboe", 0)
clar = s.track("clar", "clar", 2)
bsn = s.track("bsn", "bsn", 0)
v1 = s.track("v1", "vln", 1)
v1hi = s.track("v1hi", "vln", 0, pan=-.52)
v2 = s.track("v2", "vln", -4, pan=-.28)
vla = s.track("vla", "vla", -3)
vc = s.track("vc", "vc", -1)
cb = s.track("cb", "cb", 0)
celloline = s.track("celloline", "vc", 1, pan=.30)

# ---------------------------------------------------------------- 0-8 morning at the station
clar.line(8, [(None, .5), ("D4", .5, -4), ("G4", .5), ("A4", .5), ("B4", 1, 5), ("A4", .5), ("G4", .5, -3),
              ("A4", 1.5, 3), ("F#4", .5, -3), ("D4", 2)], 66)
bsn.line(16, [(None, .5), ("D3", .5, -4), ("F#3", .5), ("A3", 1.5, 5), ("F#3", .5), ("A3", .5),
              ("G3", 1.5, 3), ("E3", .5, -3), ("C3", 2)], 72)
horn.line(16, [("A3", 1), ("D4", 3, 4), ("E4", 3, 4), ("D4", 1), ("B3", 1), ("D4", 2.5, 3)], 62)
v1.line(24, [("G4", 1), ("A4", 1), ("B4", 1, 4), ("D5", 1, 6), ("E5", 2.5, 6)], 66)
oboe.line(24, [("G4", 1), ("A4", 1), ("B4", 1, 4), ("D5", 1, 6), ("E5", 2.5, 4)], 58)

# ---------------------------------------------------------------- 8-24 theme
horn.note(31, "A3", 1, 62)
horn.line(32, THEME_END, 74)
bsn.line(48, [("B2", 2), ("D3", 2), ("G2", 2), ("B2", 2), ("E3", 2), ("C#3", 2), ("D3", 4)], 56)
clar.line(36 + 2, [("D4", 1), ("B3", 1)], 50)
clar.line(44 + 1, [("C#4", 1), ("E4", 1), ("C#4", 1)], 50)
clar.line(52, [("B3", 2), ("D4", 2), ("B3", 2), ("C#4", 2), ("F#4", 1), ("A4", 1), ("D5", 1)], 54)

v1.note(63, "A3", 1, 66)
v1.line(64, THEME_END, 78)
flute.note(63, "A4", 1, 62)
flute.line(64, THEME_END, 72, transpose=12)
v1hi.line(80, THEME[14:] + [("D4", 3)], 66, transpose=12)
horn2.line(64, [("A3", 4), ("D4", 2), ("B3", 2), ("A3", 4), ("D4", 2), ("C#4", 2),
                ("D4", 2), ("B3", 2), ("G3", 2), ("B3", 2), ("D4", 2), ("C#4", 2), ("A3", 4)], 58)
celloline.line(64, [("F#3", 4), ("G3", 2), ("D3", 2), ("F#3", 4), ("E3", 4),
                    ("B3", 3), ("A3", 1), ("G3", 2), ("B3", 2), ("A3", 2), ("G3", 2), ("F#3", 4)], 60)

# ---------------------------------------------------------------- 24-32 bridge
oboe.line(96, BRIDGE, 72)
celloline.line(98, [("D4", 1), ("E4", 1), ("E4", 2), ("C#4", 2), ("C#4", 2), ("A3", 2), ("D4", 2),
                    ("A3", 2)], 60)
v1.line(112, BRIDGE2, 76)
v1hi.line(120, BRIDGE2[6:], 72, transpose=12)
oboe.line(112, BRIDGE2, 58)
celloline.line(112, [("B3", 2), ("G3", 2), ("F#3", 2), ("A3", 2), ("B3", 2), ("D4", 2), ("D4", 2),
                     ("C#4", 2)], 70)
horn.line(120, [("D4", 2), ("G4", 2), ("E4", 2), ("E4", 2)], 60)

# ---------------------------------------------------------------- 32-40 the call
horn.line(128, [("B3", 1.5, 4), ("C#4", .5), ("D4", 1), ("F#4", 1, 4), ("G4", 3, 4)], 84)
tpt.line(136, [("D4", 1.5, 4), ("E4", .5), ("F#4", 1), ("A4", 1, 4), ("E4", 1.5), ("F#4", .5), ("A4", 2, 4)], 78)
horn.line(144, [("B3", 1.5, 4), ("C#4", .5), ("D4", 1), ("F#4", 1, 4), ("B4", 3, 6)], 92)
tpt2.line(144, [("D4", 1.5, 4), ("E4", .5), ("F#4", 1), ("A4", 1, 4), ("G4", 3, 6)], 82)
for tr, v in ((horn, 98), (tpt, 92)):
    tr.line(152, [("Bb3", 1.5, 4), ("C4", .5), ("D4", 1), ("F4", 1, 4),
                  ("C4", 1.5, 6), ("D4", .5), ("E4", 1, 4), ("G4", 1, 8)], v)
tpt2.line(152, [("D4", 1.5), ("F4", .5), ("F4", 1), ("Bb4", 1), ("E4", 1.5), ("G4", .5), ("G4", 1), ("C5", 1)], 86)
v1.line(152, [("Bb4", 1), ("D5", 1), ("F5", 1), ("Bb5", 1), ("C5", 1), ("E5", 1), ("G5", 1), ("C6", 1)], 88)
flute.line(152, [("Bb5", 2), ("D6", 2), ("C6", 2), ("E6", 2)], 86)

# ---------------------------------------------------------------- 40-57 full orchestra
horn.line(160, THEME_END, 104)
tpt.line(160, THEME_END, 98)
tpt2.line(160 + 12, [("C#4", 3), (None, 1), ("B3", 1.5), ("C#4", .5), ("D4", 1), ("F#4", 1), ("B4", 2.5), ("A4", .5),
                     ("G4", .5), ("F#4", .5), ("E4", 2), ("C#4", 2), ("F#4", 3)], 84)
v1.line(160, [("F#5", 2), ("A5", 2), ("G5", 2), ("D5", 1), ("E5", 1), ("F#5", 2), ("D5", 2), ("C#5", 2),
              ("E5", 2), ("F#5", 2), ("D5", 2), ("B5", 2), ("A5", 1), ("G5", 1), ("E5", 2), ("C#5", 1), ("E5", 1),
              ("F#5", 1), ("G5", 1), ("A5", 1), ("C#5", 1)], 88)
v1.line(192, THEME, 98, transpose=12)
v1hi.line(192, THEME, 90)
flute.line(192, THEME, 90, transpose=12)
picc.line(208, THEME[14:], 74, transpose=12)
tpt.line(192, [("D4", 1.5), ("E4", .5), ("F#4", 1), ("A4", 1), ("G4", 3), (None, 1), ("F#4", 2), ("A4", 2), ("A4", 3),
               (None, 1), ("B4", 3), ("A4", 1), ("G4", 4), ("D4", 2), ("C#4", 2)], 88)
horn.line(192, [("A3", 4), ("D4", 1), ("G4", 1, 4), ("F#4", 1), ("E4", 1), ("D4", 2), ("A3", 2),
                ("D4", 2), ("C#4", 2), ("D4", 2), ("B3", 2),
                ("E4", 1), ("G4", 1, 4), ("F#4", 1), ("E4", 1), ("D4", 2), ("C#4", 2)], 98)
for tr, v in ((horn, 106), (tpt, 100)):
    tr.line(220, [("Bb3", 1.5, 4), ("C4", .5), ("D4", 1), ("F4", 1, 4),
                  ("C4", 1.5, 6), ("D4", .5), ("E4", 1, 4), ("G4", 1, 8), ("A4", 5, 6)], v)
tpt2.line(220, [("D4", 2), ("F4", 1), ("Bb4", 1), ("E4", 2), ("G4", 1), ("C5", 1), ("D5", 5)], 90)
v1.line(220, [("D5", 2), ("F5", 2), ("E5", 2), ("G5", 2), ("F#5", 4), ("G5", 2, -14), ("F#5", 1, -20), ("E5", 1, -24),
              ("F#5", 6, -28)], 96)
v1hi.line(220, [("D5", 2), ("Bb5", 2), ("C5", 2), ("C6", 2), ("A5", 4)], 88)
flute.line(220, [("D6", 4), ("E6", 4), ("F#6", 3)], 88)

# ---------------------------------------------------------------- 57-65 home
horn.line(234, [("A3", 2), ("D4", 1.5), ("E4", .5), ("F#4", 1), ("A4", 1), ("B4", 3), ("A4", 1)], 62)
oboe.line(244, [("F#4", 1.5), ("A4", .5), ("D5", 2), ("C#5", 1.5), ("B4", .5), ("A4", 2)], 62)
flute.line(252, [("G5", 1.5), ("F#5", .5), ("E5", 1), ("D5", 1), ("E5", 3)], 56)

# ---------------------------------------------------------------- string bed
def bed(a, b, vel, low=True, trem=False):
    pa = pv = None
    vt = s_vla_tr if trem else vla
    for t, d, sym in chords(a, b):
        pa = voice(sym, 2, n("A3") - 5, n("G4"), pa)
        pv = voice(sym, 2, n("D4"), n("D5"), pv)
        for p in pa:
            vt.note(t, p, d, vel, True)
        for p in pv:
            v2.note(t, p, d, vel - 4, True)
        if low:
            r = bass_note(sym, n("D2"))
            vc.note(t, r + (12 if r < n("G2") else 0), d, vel, True)
            cb.note(t, bass_note(sym, n("E1")), d, vel - 4, True)


s_vla_tr = s.track("vla_tr", "vla_tr", -7)
bed(4, 8, 56)
bed(16, 24, 56)
bed(24, 32, 60)
bed(32, 40, 78, trem=True)
bed(40, 57, 88)
bed(57, 65, 54)
for tr in (v2, vla, vc, cb):
    tr.swell((16, -9), (24, -3), (29, 1), (32, -4), (64, -3), (80, 0), (92, -2), (96, -3), (110, -2),
             (126, 2), (128, -2), (150, 1), (160, 0), (218, 0), (228, 1), (234, -3), (250, -3), (260, -8))
s_vla_tr.swell((128, -6), (150, 0), (160, 3))

# ---------------------------------------------------------------- plucked accompaniment
harp = s.track("harp", "harp", 2)
piano = s.track("piano", "piano", 1)
glock = s.track("glock", "glock", -3)
marimba = s.track("marimba", "marimba", 0)
vcp = s.track("vc_pz", "vc_pz", 6)
cbp = s.track("cb_pz", "cb_pz", 8)
vlap = s.track("vla_pz", "vla_pz", 5)
vlnp = s.track("vln_pz", "vln_pz", 4)


def ripple(tr, a, b, lo, hi, vel, step=.5, up=(0, 2, 3, 4, 5, 4, 3, 2)):
    """Rolling broken chords, bass note first."""
    for t, d, sym in chords(a, b):
        tones = arp(sym, n(lo), n(hi))
        root = bass_note(sym, n(lo))
        tones = [root] + [p for p in tones if p > root + 4]
        for k in range(int(d / step)):
            i = up[k % len(up)]
            tr.note(t + k * step, tones[min(i, len(tones) - 1)], d - k * step + .3,
                    vel + (8 if k == 0 else 0) - (4 if k % 2 else 0))


ripple(harp, 16, 24, "D3", "D5", 50)
ripple(piano, 24, 32, "D2", "F#4", 54)
ripple(harp, 28, 32, "D3", "A5", 54, step=.5)
ripple(harp, 57, 65, "D2", "A4", 54)
ripple(piano, 40, 57, "D3", "D6", 62, step=.5)
for b, p, v in [(228, "D6", 66), (230, "A5", 54), (232, "B5", 50), (234, "D6", 46), (236, "F#5", 46),
                (238.5, "A5", 42), (240, "B5", 46), (242, "D6", 42), (256, "A5", 40), (258, "E6", 38)]:
    piano.note(b, p, 3, v)
    glock.note(b, n(p) + 12, 2, v - 4)

# the morning groove enters in layers: plucked bass and marimba, then violas
for t, d, sym in chords(0, 8):
    r, low = bass_note(sym, n("E2")), bass_note(sym, n("E1"))
    fifth = arp(sym, r + 5, r + 9)[0]
    grow = t / 4
    for k, p, v in ((0, r, 68), (1.5, fifth, 56), (2, r, 60), (3, fifth, 58), (3.5, r, 46)):
        if k < d:
            vcp.note(t + k, p, .5, v + grow)
    cbp.note(t, low, 1, 66 + grow)
    if d == 4:
        cbp.note(t + 2, low, 1, 56 + grow)
    m = voice(sym, 3, n("A3"), n("A4"))
    for k in range(int(d * 2)):
        marimba.note(t + k / 2, m[(0, 1, 2, 0, 1, 2, 0, 2)[k]], .5, 62 + (10 if k in (0, 3, 6) else 0) + grow)
    if t >= 8:
        for k in range(1, int(d), 2):
            for p in m[1:]:
                vlap.note(t + k, p, .5, 54 + grow)

for tr, start in ((vcp, -5), (cbp, -5), (vlap, -4), (marimba, -8)):
    tr.swell((0, start), (16, start + 1), (30, -1.5), (32, 0))

# light-footed pizzicato and marimba under the theme
for t, d, sym in chords(8, 24):
    r, up = bass_note(sym, n("E2")), bass_note(sym, n("E1"))
    fifth = [p for p in arp(sym, r + 5, r + 11)]
    a = 0 if t < 64 else 4
    vcp.note(t, r, 1, 66 + a)
    cbp.note(t, up, 1, 66 + a)
    if d == 4:
        vcp.note(t + 2, fifth[0] if fifth else r, 1, 58 + a)
        cbp.note(t + 2, up, 1, 54 + a)
        vcp.note(t + 3.5, r, .5, 48 + a)
    v = voice(sym, 3, n("A3"), n("B4"))
    for k in range(int(d)):
        if k % 2:
            for p in v[:2]:
                vlap.note(t + k, p, .5, 54 + a)
            vlnp.note(t + k, v[2], .5, 52 + a)
            vlnp.note(t + k + .5, v[2], .5, 40 + a)
    m = voice(sym, 3, n("D4"), n("D5"))
    for k in range(int(d * 2)):
        marimba.note(t + k / 2, m[(0, 1, 2, 1, 0, 2, 1, 2)[k % 8]], .5, 50 + (8 if k % 4 == 0 else 0))
for bar, p in [(8, "D6"), (9, "B5"), (12, "D6"), (13, "G6"), (15, "A6"), (16, "D6"), (17, "G6"), (18, "F#6"), (20, "D6"), (21, "G6")]:
    glock.note(bar * 4 + (2 if bar % 2 else 0), p, 2, 48)

# ---------------------------------------------------------------- driving strings
vs = s.track("vln_sp", "vln_sp", -1)
vas = s.track("vla_sp", "vla_sp", 0)
vcs = s.track("vc_sp", "vc_sp", 1)
for t, d, sym in chords(32, 57):
    call = t < 160
    lo = arp(sym, n("C3"), n("C5"))
    r = bass_note(sym, n("C3"))
    tones = [r] + [p for p in lo if p > r]
    grow = (t - 128) / 32 * 16 if call else 6
    for k in range(int(d * 2)):
        acc = 12 if k % 8 in (0, 3, 6) else 0
        vcs.note(t + k / 2, r if r <= n("G3") else r - 12, .4, 62 + acc + grow)
        vas.note(t + k / 2, tones[(0, 2, 1, 2, 3, 2, 1, 2)[k % 8] % len(tones)], .4, 58 + acc + grow)
    if call or t >= 160:
        hi = arp(sym, n("A4"), n("A5"))
        for k in range(int(d * 4)):
            if call and t < 144 and k % 4 == 0:
                continue
            i = (0, 1, 2, 1, 2, 3, 2, 1)[k % 8]
            vs.note(t + k / 4, hi[min(i, len(hi) - 1)], .2, 52 + (8 if k % 4 == 0 else 0) + grow)

# ---------------------------------------------------------------- low brass
tbn = s.track("tbn", "tbn", -4)
tbn2 = s.track("tbn2", "tbn", -6, pan=.42)
tuba = s.track("tuba", "tuba", -3)
prev = None
for t, d, sym in chords(36, 57):
    vel = 74 + (t - 144) if t < 160 else 90
    prev = voice(sym, 2, n("A2"), n("F4"), prev)
    tbn.note(t, prev[1], d * .96, vel)
    tbn2.note(t, prev[0], d * .96, vel)
    tuba.note(t, bass_note(sym, n("F1")), d * .94, vel - 4)
tbn.chord(228, ["F#3"], 3.9, 82)
tbn2.chord(228, ["A3"], 3.9, 80)
tuba.note(228, "D2", 5, 82)

# the tutti stays inside the dynamic range a game can use behind sound effects
for tr in (horn, tpt, tpt2, v1, v1hi, flute, picc):
    tr.swell((0, 0), (150, 0), (160, -3.5), (226, -3), (230, -4), (240, 0))
for tr in (tbn, tbn2, tuba):
    tr.swell((0, 0), (152, 0), (160, -2))

# ---------------------------------------------------------------- percussion
timp = s.track("timp", "timp", 7)
roll = s.track("roll", "timp_r", 2)
perc = s.track("perc", "perc", 5)
snare = s.track("snare", "perc", 2, pan=.05)
tri = s.track("tri", "perc", -7, pan=.35)
tamb = s.track("tamb", "perc", -6, pan=-.3)
bell = s.track("bell", "bells", -1)
BD, TAP, SN, SNR, CRASH, SUSC, TAMB, TRI, LONG = 36, 37, 38, 39, 49, 48, 54, 81, 50

for bar in list(range(8, 24)) + list(range(57, 61)):
    tri.note(bar * 4 + (0 if bar % 2 == 0 else 2), TRI, 1, 54)
hand = s.track("hand", "perc", -4, pan=.2, dist=.4)
for bar in range(0, 8):
    for k, p, v in ((0, 65, 40), (1.5, 63, 34), (2.5, 63, 28), (3, 65, 36), (3.5, 61, 30)):
        hand.note(bar * 4 + k, p, .5, v + bar)
hand.swell((0, -5), (30, 0))
for bar in range(16, 24):
    for k, v in ((1, 48), (3, 52), (3.5, 38)):
        tamb.note(bar * 4 + k, TAMB, .5, v)
    perc.note(bar * 4, BD, 1, 36)
for b, v in ((32, 40), (64, 58), (96, 46)):
    perc.note(b, SUSC, 4, v)
perc.note(128, LONG, 4, 60)
for bar in range(32, 40):
    g = (bar - 32) * 3
    r = bass_note(chords(bar, bar + 1)[0][2], n("F2"))
    for k, v in ((0, 74), (1.5, 58), (3, 66)):
        timp.note(bar * 4 + k, r, .5, v + g)
        perc.note(bar * 4 + k, BD, .5, v - 10 + g)
    for k in range(16):
        v = (62, 30, 40, 50, 34, 30, 58, 34, 46, 30, 40, 34, 62, 34, 46, 40)[k]
        snare.note(bar * 4 + k / 4, SN if v > 55 else TAP, .2, v + g * .9)
snare.note(156, SNR, 4, 74)
snare.swell((128, -8), (140, -2), (156, 0), (160, 3), (161, 0))
roll.note(156, "C3", 3.9, 80)
roll.note(224, "C3", 3.9, 84)
roll.swell((156, -10), (160, 2), (224, -8), (228, 2))
perc.note(160, LONG, 4, 84)
for bar in range(40, 57):
    r = bass_note(chords(bar, bar + 1)[0][2], n("F2"))
    for k, v in ((0, 92), (2, 74), (3.5, 64)):
        timp.note(bar * 4 + k, r, .5, v)
    perc.note(bar * 4, BD, 1, 86)
    perc.note(bar * 4 + 2.5, BD, 1, 60)
    for k, v in ((0, 52), (.75, 36), (1, 78), (1.75, 38), (2, 50), (2.5, 44), (2.75, 36), (3, 80), (3.5, 46), (3.75, 44)):
        snare.note(bar * 4 + k, SN if v > 70 else TAP, .2, v)
    for k in range(8):
        tamb.note(bar * 4 + k / 2, TAMB, .4, 62 if k % 4 == 2 else 42)
for b, v in ((160, 100), (176, 78), (192, 100), (208, 82), (220, 78), (228, 104)):
    perc.note(b, CRASH, 4, v)
for b in (192, 208, 228):
    perc.note(b, SUSC, 4, 76)
timp.note(228, "D3", 1, 98)
perc.note(228, BD, 1, 94)
for b, p, v in ((160, "D5", 80), (164, "D5", 66), (176, "D5", 72), (192, "D5", 80), (196, "D5", 66), (208, "D5", 74),
                (228, "D5", 82), (232, "D5", 52)):
    bell.note(b, p, 4, v)
for bar in range(40, 57):
    for t, d, sym in chords(bar, bar + 1)[:1]:
        glock.note(t, arp(sym, n("A5"), n("A6"))[-1], 1, 60)

SECTIONS = [("morning", 0, 8), ("theme", 8, 16), ("theme2", 16, 24), ("bridge", 24, 32), ("call", 32, 40),
            ("full1", 40, 48), ("full2", 48, 57), ("home", 57, 65)]

if __name__ == "__main__":
    from orch import report
    y, stems = render(s, os.path.join(ROOT, "out", "main_theme"))
    report(s, y, stems, SECTIONS)
