"""Hoses and Horsepower: playful call music, D mixolydian, 72 bars of 4/4 at 120 BPM, loops seamlessly."""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from orch import Score, render, ROOT, n
from theory import voice, bass_note, arp

HARMONY = (
    "D|D|C/D|D|"                        # 0  saddle up
    "D|D|C|G|D|D|C G|A|"                # 4  bassoon tune
    "D|D|C|G|D|D|C G|A|"                # 12 trumpets and woodwinds
    "G|D/F#|C|G|Em|Bm|C|A|"             # 20 call and answer
    "Bm|Bm|G|F#m|Bm|Bm|G|A|"            # 28 tiptoe
    "Bm|Bm/A|G|Em|Bm|G|Em|A|"           # 36 horns gather
    "D|D|C/D|A|"                        # 44 workshop break
    "D|Bm|G|D/F#|Em7|C|G/A|A|"          # 48 heroic turn
    "D|D|C|G|D|D|C G|A|"                # 56 everybody
    "G|D/F#|C|G|Em|G|C|Asus4 A"         # 64 gallop back
).split("|")
BARS = len(HARMONY)
assert BARS == 72
SECTIONS = [("intro", 0, 4), ("bassoon", 4, 12), ("trumpets", 12, 20), ("answers", 20, 28), ("tiptoe", 28, 36),
            ("gather", 36, 44), ("workshop", 44, 48), ("heroic", 48, 56), ("everybody", 56, 64), ("back", 64, 72)]

s = Score(bpm=120, beats=BARS * 4, seed=23)
CH = []
for i, bar in enumerate(HARMONY):
    parts = bar.split()
    for k, sym in enumerate(parts):
        CH.append((i * 4 + k * 4 / len(parts), 4 / len(parts), sym))


def chords(a, b):
    return [c for c in CH if a * 4 <= c[0] < b * 4]


# ---------------------------------------------------------------- instruments
def short(name, patch, sfz, gain, **over):
    """Staccato articulation of a wind instrument."""
    return s.track(name, patch, gain, sfz=sfz, mode="hit", damp=.4, **over)


bsn, bsn_s = s.track("bsn", "bsn", 5, dist=.35), short("bsn_s", "bsn", "BassoonStac", 5, dist=.35)
clar, clar_s = s.track("clar", "clar", 2, dist=.40), short("clar_s", "clar", "ClarinetStac", 3, dist=.40)
flute, flute_s = s.track("flute", "flute", 1), short("flute_s", "flute", "FluteStac", 3)
picc_s = short("picc_s", "picc", "PiccoloStac", -2)
oboe, oboe_s = s.track("oboe", "oboe", -1), short("oboe_s", "oboe", "OboeStac", 0)
horn, horn_s = s.track("horn", "horn", 0), short("horn_s", "horn", "FHornStac", 1)
horn2 = s.track("horn2", "horn", -3, pan=-.38)
tpt, tpt_s = s.track("tpt", "tpt", 1), s.track("tpt_s", "tpt_st", 2.5, damp=.5)
tpt2_s = s.track("tpt2_s", "tpt_st", -4, damp=.5, pan=.32)
tbn_s = short("tbn_s", "tbn", "TromboneStac", 2)
tuba_s = short("tuba_s", "tuba", "TubaStac", 3)
v1, v1_s = s.track("v1", "vln", 0), s.track("v1_s", "vln_sp", 3)
v2, vla, vc = s.track("v2", "vln", -5, pan=-.28), s.track("vla", "vla", -5), s.track("vc", "vc", -4)
vs, vas, vcs = s.track("vln_sp", "vln_sp", -3), s.track("vla_sp", "vla_sp", 0), s.track("vc_sp", "vc_sp", 0)
vlnp, vlap = s.track("vln_pz", "vln_pz", 2), s.track("vla_pz", "vla_pz", 0.5)
vcp, cbp = s.track("vc_pz", "vc_pz", 2.5), s.track("cb_pz", "cb_pz", 4.5)
marimba = s.track("marimba", "marimba", 1)
xylo = s.track("xylo", "marimba", -5, sfz="Xylophone", shift=-12, pan=.42, dist=.5)
timp = s.track("timp", "timp", 7)
drums = s.track("drums", "perc", 5, pan=.15, dist=.4)
wood = s.track("wood", "perc", 4, pan=-.25, dist=.4)
tools = s.track("tools", "perc", 2, pan=.4, dist=.55)
kick = s.track("kick", "perc", 9)
snare = s.track("snare", "perc", 0, pan=.05)
cym = s.track("cym", "perc", -2)
BD, TAP, SN, SNR, CRASH, SWELL, ANVIL, BRAKE = 36, 37, 38, 39, 49, 47, 67, 68
QUINTO, CONGA, TUMBA, LOGHI, LOGLO = 61, 63, 65, 76, 77


def play(short_tr, long_tr, beat, seq, vel, transpose=0):
    """Short notes go to the staccato samples, notes of a beat or more are held."""
    for item in seq:
        p, d = item[0], item[1]
        v = vel + (item[2] if len(item) > 2 else 0)
        if p is not None:
            on_beat = 4 if beat % 1 == 0 else 0
            if d < 1:
                short_tr.note(beat, n(p) + transpose, d, v + on_beat)
            else:
                long_tr.note(beat, n(p) + transpose, d * .82, v)
        beat += d
    return beat


# ---------------------------------------------------------------- tunes
# The first bar gallops through the steps 1 2 3 5 of the main theme.
TUNE = [("D3", .5, 4), ("D3", .25, -6), ("E3", .25, -4), ("F#3", .5), ("A3", .5, 4), ("B3", .5, 4), ("A3", .5), ("F#3", .5), (None, .5),
        ("A3", .5, 4), ("A3", .25, -6), ("G3", .25, -4), ("F#3", .5), ("D3", .5), ("E3", 1, 2), (None, 1),
        ("E3", .5, 4), ("E3", .25, -6), ("F#3", .25, -4), ("G3", .5), ("C4", .5, 6), ("B3", .5), ("G3", .5), ("E3", .5), (None, .5),
        ("D3", .5), ("G3", .5), ("B3", .5, 4), ("A3", .25, -4), ("F#3", .25, -4), ("G3", 1, 2), (None, 1),
        ("D3", .5, 4), ("D3", .25, -6), ("E3", .25, -4), ("F#3", .5), ("A3", .5, 4), ("B3", .5, 4), ("A3", .5), ("F#3", .5), (None, .5),
        ("D4", .5, 8), ("C4", .25), ("B3", .25), ("A3", .5), ("F#3", .5), ("A3", 1, 3), (None, 1),
        ("G3", .5), ("E3", .25, -4), ("G3", .25, -4), ("C4", .5, 4), ("G3", .5), ("D4", .5, 6), ("B3", .25), ("D4", .25), ("G3", .5), ("B3", .5),
        ("C#4", .5, 6), ("B3", .25), ("A3", .25), ("G3", .5), ("E3", .5), ("A3", 1, 6), (None, 1)]
CALLS = [("B4", .5, 4), ("B4", .25, -6), ("C5", .25, -4), ("D5", .5, 4), ("B4", .5), ("G4", 1), (None, 1),
         ("A4", .5, 4), ("A4", .25, -6), ("B4", .25, -4), ("A4", .5), ("F#4", .5), ("D4", 1), (None, 1),
         ("G4", .5, 4), ("G4", .25, -6), ("A4", .25, -4), ("C5", .5), ("E5", .5, 6), ("D5", .5), ("C5", .5), ("G4", 1),
         ("B4", .5), ("A4", .5), ("G4", 1), (None, 2)]
CALLS_END = [("E4", .5, 4), ("E4", .25, -6), ("F#4", .25, -4), ("G4", .5), ("B4", .5), ("E5", 1, 6), (None, 1),
             ("D5", .5, 4), ("D5", .25, -6), ("C#5", .25, -4), ("B4", .5), ("F#4", .5), ("D4", 1), (None, 1),
             ("E4", .5), ("G4", .5), ("C5", .5, 4), ("E5", .5, 8), ("D5", .5), ("C5", .5), ("G4", .5), ("E4", .5),
             ("E4", 1), ("A4", .5), ("A4", .5), ("A4", 1, 6), (None, 1)]
HERO = [("D4", 1.5, 4), ("E4", .5, -4), ("F#4", .5), ("A4", 1.5, 4), ("B4", 2, 5), ("A4", 1), ("F#4", 1),
        ("G4", 1.5, 3), ("A4", .5, -2), ("B4", 1), ("D5", 1, 6), ("A4", 3, 3), (None, 1),
        ("G4", 1.5, 3), ("F#4", .5), ("E4", 1), ("G4", 1), ("E4", 2, 2), ("G4", 1), ("C5", 1, 6),
        ("B4", 2, 5), ("A4", 1), ("G4", 1), ("A4", 3, 5), (None, 1)]


assert sum(q[1] for q in TUNE[:32]) == 16 and sum(q[1] for q in HERO[:13]) == 16
assert [sum(q[1] for q in t) for t in (TUNE, HERO, CALLS, CALLS_END)] == [32, 32, 16, 16]


def pip(tr, beat, notes, vel, step=.25):
    """Quick woodwind quip that fills a rest in the tune."""
    for i, p in enumerate(notes.split()):
        tr.note(beat + i * step, p, step, vel + i * 3)


# ---------------------------------------------------------------- 0-4 saddle up
play(bsn_s, bsn, 8, [("E3", .5), ("E3", .25), ("F#3", .25), ("G3", .5), ("E3", .5), ("D3", 1), (None, 1),
                     ("A3", .5), ("A3", .25), ("G3", .25), ("F#3", .5), ("E3", .5), ("D3", 1), (None, 1)], 76)
pip(clar_s, 11, "G4 A4 B4 C5", 62)
pip(flute_s, 15, "D5 E5 F#5 A5", 66)

# ---------------------------------------------------------------- 4-12 bassoon tune
play(bsn_s, bsn, 16, TUNE, 88)
play(clar_s, clar, 32, TUNE[32:], 66, 12)
for b, notes in ((23, "E5 F#5 G5 A5"), (31, "G5 A5 B5 D6"), (39, "A5 B5 C6 D6")):
    pip(flute_s, b, notes, 68)
pip(picc_s, 47, "A5 B5 C#6 E6", 66)

# ---------------------------------------------------------------- 12-20 trumpets and woodwinds
play(tpt_s, tpt, 48, TUNE, 86, 12)
play(clar_s, clar, 48, TUNE, 72, 12)
play(flute_s, flute, 64, TUNE[32:], 78, 24)
for b, notes in ((55, "E5 F#5 G5 A5"), (63, "G5 A5 B5 D6"), (71, "A5 B5 C6 D6"), (79, "A5 B5 C#6 E6")):
    pip(picc_s, b, notes, 72)
    pip(oboe_s, b, notes, 64)
bsn.line(48, [("D3", 2), ("F#3", 2), ("A3", 2), ("G3", 2), ("G3", 2), ("E3", 2), ("D3", 2), ("B2", 2),
              ("D3", 2), ("F#3", 2), ("F#3", 2), ("A3", 2), ("G3", 2), ("G3", 2), ("E3", 2), ("C#3", 1)], 64)

# ---------------------------------------------------------------- 20-28 call and answer
play(tpt_s, tpt, 80, CALLS + CALLS_END, 86)
play(horn_s, horn, 80, CALLS + CALLS_END, 78, -12)
for b, notes in ((83, "D6 C6 B5 G5"), (87, "D6 A5 F#5 A5"), (94, "D5 E5 F#5 G5 A5 B5 C6 D6"), (99, "G5 B5 E6 B5"),
                 (103, "F#5 B5 D6 B5"), (111, "A5 G5 E5 C#5")):
    pip(flute_s, b, notes, 74)
    pip(picc_s, b, notes, 68)
play(oboe_s, oboe, 96, CALLS_END, 70)

# ---------------------------------------------------------------- 28-36 tiptoe
play(clar_s, clar, 112, [
    ("B3", .5, 4), (None, .5), ("D4", .5), (None, .5), ("F#4", .5, 4), ("F#4", .25, -6), ("G4", .25, -4), ("F#4", .5), (None, .5),
    ("E4", .5, 2), (None, .5), ("D4", .5), (None, .5), ("C#4", 1), ("B3", .5), (None, .5),
    ("B3", .5, 4), (None, .5), ("D4", .5), (None, .5), ("G4", .5, 4), ("G4", .25, -6), ("A4", .25, -4), ("G4", .5), (None, .5),
    ("F#4", .5, 2), (None, .5), ("E4", .5), (None, .5), ("C#4", 1), ("A3", .5), (None, .5)], 80)
play(oboe_s, oboe, 128, [
    ("B4", .5, 4), (None, .5), ("D5", .5), (None, .5), ("F#5", .5, 4), ("F#5", .25, -6), ("G5", .25, -4), ("F#5", .5), (None, .5),
    ("E5", .5, 2), (None, .5), ("F#5", .5), (None, .5), ("D5", 1), ("B4", .5), (None, .5),
    ("D5", .5), ("D5", .25, -6), ("E5", .25, -4), ("G5", .5, 4), ("B5", .5, 6), ("A5", .5), ("G5", .5), ("F#5", .5), ("D5", .5),
    ("E5", 1, 3), ("C#5", .5), ("D5", .5), ("E5", 1, 4), (None, 1)], 78)
play(bsn_s, bsn, 112, [
    (None, 3), ("F#3", .5), ("F#2", .5), (None, 3), ("D3", .5), ("B2", .5), (None, 3), ("G3", .5), ("D3", .5),
    (None, 3), ("A2", .5), ("C#3", .5), (None, 3), ("F#3", .5), ("F#2", .5), (None, 3), ("D3", .5), ("B2", .5),
    (None, 3), ("B2", .5), ("G2", .5), (None, 2), ("A3", .5), ("G3", .5), ("E3", .5), ("C#3", .5)], 82)

# ---------------------------------------------------------------- 36-44 horns gather
GATHER = [("B3", 1.5, 4), ("C#4", .5, -4), ("D4", 1), ("F#4", 1, 4), ("F#4", 2, 3), ("E4", 1), ("D4", 1),
          ("D4", 1.5, 4), ("E4", .5, -4), ("G4", 1), ("B4", 1, 5), ("B4", 2, 4), ("G4", 1), ("E4", 1),
          ("D4", 1.5, 3), ("C#4", .5, -4), ("D4", 1), ("F#4", 1, 4), ("B4", 2, 5), ("A4", 1), ("G4", 1),
          ("E4", 1.5, 4), ("F#4", .5, -4), ("G4", 1), ("B4", 1, 6), ("A4", 3, 6)]
horn.line(144, GATHER, 78)
horn2.line(160, [("B3", 4), ("D4", 4), ("B3", 2), ("E4", 2), ("C#4", 3)], 74)
for b, notes in ((147, "F#5 G5 F#5 D5"), (151, "A5 G5 F#5 E5"), (155, "G5 A5 B5 G5"), (159, "B5 A5 G5 E5")):
    pip(clar_s, b, notes, 70)
    pip(flute_s, b, notes, 66)
play(tpt_s, tpt, 160, [(None, 2), ("F#4", .5), ("F#4", .25), ("G4", .25), ("F#4", .5), ("D4", .5),
                       (None, 2), ("G4", .5), ("G4", .25), ("A4", .25), ("B4", .5), ("G4", .5),
                       (None, 2), ("G4", .5), ("G4", .25), ("A4", .25), ("B4", .5), ("G4", .5),
                       ("C#5", .5, 6), ("C#5", .25), ("B4", .25), ("A4", .5), ("G4", .5), ("A4", 1, 8), (None, 1)], 82)

# ---------------------------------------------------------------- 44-48 workshop break
RUN = ("D4 F#4 A4 D5 C5 A4 F#4 A4 D4 E4 F#4 G4 A4 . D5 . "
       "F#5 D5 A4 F#4 E4 F#4 G4 A4 B4 C5 A4 B4 G4 A4 F#4 . "
       "E4 G4 C5 E5 D5 C5 G4 E4 C4 E4 G4 C5 B4 G4 E4 . "
       "A4 C#5 E5 G5 F#5 E5 C#5 A4 E4 . A4 . C#5 . E5 .").split()
assert len(RUN) == 64
for i, p in enumerate(RUN):
    if p != ".":
        marimba.note(176 + i / 4, p, .25, 90 + (10 if i % 4 == 0 else 0))
        if i % 32 >= 16:
            xylo.note(176 + i / 4, n(p) + 12, .25, 76)
play(bsn_s, bsn, 176, [("D3", .5), (None, 1), ("A2", .5), ("D3", .5), (None, 1.5), ("D3", .5), (None, 1), ("A2", .5), ("D2", .5), (None, 1.5),
                       ("C3", .5), (None, 1), ("G2", .5), ("C3", .5), (None, 1.5), ("A2", .5), (None, .5), ("C#3", .5), (None, .5),
                       ("E3", .5), ("E3", .25), ("G3", .25), ("A3", .5), (None, .5)], 86)

# ---------------------------------------------------------------- 48-56 heroic turn
horn.line(192, HERO, 102)
horn2.line(192, HERO, 84)
tpt.line(208, HERO[13:], 80)
bsn.line(192, [("D3", 4), ("F#3", 2), ("D3", 2), ("B2", 2), ("D3", 2), ("F#3", 4), ("E3", 4), ("G3", 4), ("D3", 4), ("C#3", 3)], 58)
for b, notes in ((207, "D5 F#5 A5 D6"), (215, "E5 G5 C6 E6"), (222, "A4 B4 C#5 D5 E5 F#5 G5 A5")):
    pip(flute_s, b, notes, 80)
    pip(picc_s, b, notes, 74) if n(notes.split()[0]) >= n("D5") else pip(oboe_s, b, notes, 74)

# ---------------------------------------------------------------- 56-64 everybody
play(tpt_s, tpt, 224, TUNE, 94, 12)
play(v1_s, v1, 224, TUNE, 94, 24)
play(clar_s, clar, 224, TUNE, 86, 12)
play(bsn_s, bsn, 224, TUNE, 78)
play(picc_s, flute, 224, TUNE, 78, 24)
horn.line(224, [("A3", 2), ("D4", 2), ("F#4", 3), ("E4", 1), ("E4", 2), ("G4", 2), ("D4", 3), (None, 1),
                ("F#4", 2), ("D4", 2), ("A4", 3), ("F#4", 1), ("E4", 2), ("D4", 2), ("C#4", 1), ("E4", 2)], 86)
for b, notes in ((231, "A4 G4 F#4 E4"), (239, "D5 B4 A4 G4"), (247, "A4 B4 C5 D5"), (255, "A4 G4 E4 C#4")):
    pip(tpt2_s, b, notes, 84)
    pip(xylo, b, " ".join(q[:-1] + str(int(q[-1]) + 1) for q in notes.split()), 80)

# ---------------------------------------------------------------- 64-72 gallop back
play(tpt_s, tpt, 256, CALLS, 92)
play(horn_s, horn, 256, CALLS, 88, -12)
play(v1_s, v1, 256, CALLS, 88)
BACK = [("E4", .5, 4), ("E4", .25, -6), ("F#4", .25, -4), ("G4", .5), ("B4", .5), ("E5", 1, 6), (None, 1),
        ("D5", .5, 4), ("D5", .25, -6), ("C5", .25, -4), ("B4", .5), ("D5", .5), ("G4", 1), (None, 1),
        ("G4", .5), ("E4", .25), ("G4", .25), ("C5", .5, 4), ("E5", .5, 6), ("D5", .5), ("C5", .5), ("G4", .5), ("E4", .5),
        ("D4", .5), ("E4", .25), ("D4", .25), ("A4", 1, 5), (None, 2)]
play(tpt_s, tpt, 272, BACK, 88)
play(clar_s, clar, 272, BACK, 82)
play(v1_s, v1, 272, BACK, 82)
for b, notes in ((259, "D6 C6 B5 G5"), (263, "D6 A5 F#5 A5"), (270, "D5 E5 F#5 G5 A5 B5 C6 D6"), (275, "G5 B5 E6 B5"),
                 (279, "B5 D6 B5 G5")):
    pip(flute_s, b, notes, 80)
    pip(picc_s, b, notes, 74)
play(bsn_s, bsn, 286, [("A3", .5, 6), ("G3", .25), ("F#3", .25), ("E3", .5), ("C#3", .5)], 88)

# ---------------------------------------------------------------- gallop bed
for bar in range(BARS):
    light = bar < 12 or 28 <= bar < 36
    calm = 44 <= bar < 48
    full = bar >= 48
    vel = 62 if light else 72 if not full else 78
    for t, d, sym in chords(bar, bar + 1):
        r, low = bass_note(sym, n("E2")), bass_note(sym, n("E1"))
        above = [p for p in arp(sym, r + 3, r + 9) if p % 12 != r % 12]
        fifth = next((p for p in above if (p - r) in (7, 8, 5)), above[0])
        mid = voice(sym, 3, n("A3"), n("B4"))
        for k in range(int(d)):
            on = k % 2 == 0
            p = r if on else fifth
            if calm:
                if (t + k) % 4 in (0, 2):
                    cbp.note(t + k, low, .5, 66)
                continue
            # Plucked bass walks root and fifth, with the horse's short-short before the beat.
            vcp.note(t + k, p, .5, vel + 6)
            cbp.note(t + k, low if on else (p - 12 if p - 12 >= n("E1") else p), .5, vel + 4 if on else vel - 4)
            if not on:
                vcp.note(t + k + .5, p, .25, vel - 12)
                vcp.note(t + k + .75, r, .25, vel - 8)
            # Off-beat chords
            for q in mid[:2]:
                vlap.note(t + k + .5, q, .4, vel - 4)
            if not light:
                vlnp.note(t + k + .5, mid[2], .4, vel - 6)
            if bar >= 12 and not light:
                for q, dt, dv in ((r if r <= n("G3") else r - 12, 0, 2), (r, .5, -10), (r, .75, -6)):
                    vcs.note(t + k + dt, q, .2, vel + dv)
                for q, dt, dv in ((mid[0], 0, 0), (mid[1], .5, -8), (mid[1], .75, -4)):
                    vas.note(t + k + dt, q, .2, vel + dv)
            if 36 <= bar < 44 or 48 <= bar < 56:
                hi = arp(sym, n("A4"), n("A5"))
                for j, dt in enumerate((0, .5, .75)):
                    vs.note(t + k + dt, hi[(k + j) % len(hi)], .2, vel + (4 if j == 0 else -8))
        # Marimba gallop, kept under the tune
        if not calm:
            m = voice(sym, 3, n("D4"), n("E5"))
            for k in range(int(d)):
                for dt, i, dv in ((0, (0, 1, 0, 2)[k % 4], 6), (.5, 1, -6), (.75, 2, -2)):
                    marimba.note(t + k + dt, m[i], .25, (66 if light else 70) + dv)

marimba.swell((0, 0), (16, 0), (17, -4), (110, -4), (112, -3), (143, -3), (145, -4), (175, -4), (175.5, 2), (191, 2), (193, -4), (286, -4), (288, 0))


def bed(a, b, vel):
    pa = pv = None
    for t, d, sym in chords(a, b):
        pa, pv = voice(sym, 2, n("E3"), n("F#4"), pa), voice(sym, 2, n("D4"), n("D5"), pv)
        for p in pa:
            vla.note(t, p, d, vel, True)
        for p in pv:
            v2.note(t, p, d, vel - 4, True)
        r = bass_note(sym, n("D2"))
        vc.note(t, r + (12 if r < n("G2") else 0), d, vel, True)


bed(36, 44, 70)
bed(48, 56, 84)
for tr in (v2, vla, vc):
    tr.swell((144, -8), (170, 0), (175, 1), (192, 0), (224, 0))

# oom-pah brass
for bar in list(range(20, 28)) + list(range(40, 44)) + list(range(48, 72)):
    prev = None
    for t, d, sym in chords(bar, bar + 1):
        prev = voice(sym, 2, n("A2"), n("F4"), prev)
        for k in range(int(d)):
            v = 74 if bar < 48 else 80
            if k % 2 == 0:
                tuba_s.note(t + k, bass_note(sym, n("F1")), .5, v)
            else:
                for p in prev:
                    tbn_s.note(t + k, p, .5, v - 8)

# ---------------------------------------------------------------- percussion
for bar in range(BARS):
    b = bar * 4
    quiet = 28 <= bar < 36
    calm = 44 <= bar < 48
    lift = 0 if bar < 12 else 6 if bar < 48 else 12
    # hoofbeats on log drums
    if bar < 12 or quiet or calm or bar >= 56:
        for k in range(4):
            for p, dt, v in ((LOGLO if k % 2 == 0 else LOGHI, 0, 62), (LOGHI, .5, 42), (LOGHI, .75, 50)):
                wood.note(b + k + dt, p, .2, v + (14 if calm else 0) - (6 if quiet else 0))
    # hand drums
    if bar >= 2 and not quiet:
        for k, p, v in ((0, TUMBA, 72), (.75, CONGA, 46), (1, QUINTO, 58), (1.5, CONGA, 54), (2, TUMBA, 66), (2.5, TUMBA, 50),
                        (2.75, CONGA, 46), (3, QUINTO, 62), (3.5, CONGA, 58), (3.75, CONGA, 50)):
            # The bright quinto waits until the trumpets are in.
            drums.note(b + k, CONGA if p == QUINTO and bar < 12 else p, .3, v + lift - 6)
    if bar >= 12 and not quiet and not calm:
        for k, v in ((0, 70), (2, 60)):
            kick.note(b + k, BD, .5, v + lift - 6)
        for k, v in ((.5, 40), (.75, 44), (1, 66), (1.5, 40), (1.75, 44), (2.5, 40), (2.75, 44), (3, 68), (3.5, 46), (3.75, 50)):
            snare.note(b + k, SN if v > 60 else TAP, .2, v + lift - 6)
    elif bar < 12 and bar % 2 == 0:
        kick.note(b, BD, .5, 50)
    # workshop tools answer in the gaps of the tune
    if not quiet and not calm and bar % 4 == 1:
        tools.note(b + 3, BRAKE, .3, 66 + lift)
        tools.note(b + 3.5, BRAKE, .3, 54 + lift)
    if not quiet and not calm and bar % 4 == 3:
        tools.note(b + 3, ANVIL, .3, 64 + lift)
drums.swell((0, -3), (44, -3), (48, 0))
for b in (115, 123, 131):
    tools.note(b + .5, BRAKE, .3, 48)
for bar in range(44, 48):
    for k, p, v in ((0, BRAKE, 84), (.75, BRAKE, 62), (1.5, ANVIL, 74), (2, BRAKE, 78), (2.5, BRAKE, 58), (3, ANVIL, 80), (3.5, BRAKE, 62)):
        tools.note(bar * 4 + k, p, .3, v)
    kick.note(bar * 4, BD, .5, 72)
    kick.note(bar * 4 + 2.5, BD, .5, 58)
snare.note(190, SNR, 2, 70)
for bar in list(range(20, 28)) + list(range(40, 44)) + list(range(48, 72)):
    r = bass_note(chords(bar, bar + 1)[0][2], n("F2"))
    timp.note(bar * 4, r, .5, 78 if bar >= 48 else 68)
    if bar % 4 == 3:
        for k, v in ((3, 66), (3.5, 60), (3.75, 72)):
            timp.note(bar * 4 + k, r, .3, v)
timp.note(176, "D3", .5, 84)
for b, v in ((48, 60), (80, 66), (176, 72), (192, 88), (224, 92), (256, 80)):
    cym.note(b, CRASH, 3, v)
for b, v in ((192, 64), (224, 66)):
    cym.note(b, SWELL, 2, v)

if __name__ == "__main__":
    from orch import report
    y, stems = render(s, os.path.join(ROOT, "out", "call_b"), lufs=-15.0, wet=.30, rt=1.7)
    print("seconds", round(len(y) / 44100, 1))
    report(s, y, stems, SECTIONS)
