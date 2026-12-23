"""End of Shift: results screen. D major, a 7 bar fanfare played once, then a 24 bar loop.

The file holds fanfare + loop + loop. Playback jumps from the file end to the start of the
second loop pass, whose opening already contains the ring-out of the pass before it.
"""
import os
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import numpy as np
import soundfile as sf
from orch import Score, render, ROOT, SR, n
from theory import voice, bass_note, arp

INTRO, LOOP = 7, 24
BARS = INTRO + 2 * LOOP + 1  # one bar of a third pass, cut off after rendering
s = Score(bpm=92, beats=BARS * 4, seed=41)
s.set_tempo((0, 104), (12, 106), (18, 102), (20, 104), (24, 100), (28, 92), (BARS * 4, 92))

FANFARE = "D|G|D/F#|Bb|C|D|D Asus4".split("|")
REST = ("D|Bm7|G|A|D/F#|G|Em7 A|D|"              # 0  horn
        "G|A/G|F#m7|Bm7|Em7|D/F#|G|Asus4 A|"  # 8  violins
        "D|Bm7|G|D/F#|Em7|G|Asus4|A").split("|")  # 16 oboe, cello and horn in turn
assert len(FANFARE) == INTRO and len(REST) == LOOP
HARMONY = FANFARE + REST + REST + REST[:1]
SECTIONS = [("fanfare", 0, 7), ("horn1", 7, 15), ("violins1", 15, 23), ("winds1", 23, 31),
            ("horn2", 31, 39), ("violins2", 39, 47), ("winds2", 47, 55)]


def chords(bars, a=0, b=None):
    """(beat, length, symbol) for bars a..b of a harmony list."""
    out = []
    for i, bar in enumerate(bars[a:b]):
        parts = bar.split()
        for k, sym in enumerate(parts):
            out.append(((a + i) * 4 + k * 4 / len(parts), 4 / len(parts), sym))
    return out


T = {}
for name, patch, gain, over in (
        ("horn", "horn", 3, {}), ("horn2", "horn", 0, dict(pan=-.38)), ("tpt", "tpt", 1, {}),
        ("tpt2", "tpt", -2, dict(pan=.30)), ("tbn", "tbn", -2, {}), ("tbn2", "tbn", -3, dict(pan=.42)),
        ("tuba", "tuba", -3, {}), ("flute", "flute", 0, {}), ("oboe", "oboe", 0, {}), ("clar", "clar", 0, {}),
        ("bsn", "bsn", -1, {}), ("v1", "vln", 2, {}), ("v1lo", "vln", -1, dict(pan=-.35)),
        ("v2", "vln", -4, dict(pan=-.28)), ("vla", "vla", -3, {}), ("celloline", "vc", 1, dict(pan=.30)),
        ("vc", "vc", -2, {}), ("cb", "cb", -2, {}), ("vla_sp", "vla_sp", 1, {}), ("vc_sp", "vc_sp", 1, {}),
        ("piano", "piano", 1, {}), ("vc_pz", "vc_pz", 5, {}), ("cb_pz", "cb_pz", 6, {}), ("vla_pz", "vla_pz", 3, {}),
        ("vln_pz", "vln_pz", 4, {}), ("timp", "timp", 6, {}), ("roll", "timp_r", 1, {}), ("perc", "perc", 4, {}),
        ("snare", "perc", 0, dict(pan=.05)), ("hand", "perc", 2, dict(pan=.2, dist=.4)), ("bell", "bells", -3, {})):
    T[name] = s.track(name, patch, gain, **over)

# ================================================================ fanfare, bars 0-7
CALL = [("D4", 1.5, 5), ("E4", .5, -2), ("F#4", 1, 2), ("A4", 1, 5),
        ("B4", 2.5, 8), ("A4", .5), ("B4", .5, 2), ("C#5", .5, 4),
        ("D5", 2, 8), ("A4", 1), ("F#4", 1)]
LIFT = [("Bb3", 1.5, 4), ("C4", .5), ("D4", 1, 2), ("F4", 1, 4),
        ("C4", 1.5, 6), ("D4", .5), ("E4", 1, 4), ("G4", 1, 8)]
for name, v in (("horn", 102), ("tpt", 98)):
    T[name].line(0, CALL + LIFT, v)
T["horn"].line(20, [("A4", 4, 6), ("F#4", 1.9, -14)], 100)
T["tpt"].line(20, [("A4", 1.5, 4), ("F#4", .5), ("A4", 1, 2), ("D5", 2.6, 8)], 96)
T["horn2"].line(0, [("A3", 2), ("D4", 2), ("D4", 2.5), ("D4", .5), ("G4", 1), ("F#4", 2), ("D4", 2), ("F3", 2), ("Bb3", 2),
                    ("G3", 2), ("C4", 2), ("D4", 4), ("D4", 1.9, -14)], 92)
T["tpt2"].line(0, [("A3", 1.5), ("C#4", .5), ("D4", 1), ("F#4", 1), ("G4", 2.5), ("D4", .5), ("G4", 1),
                   ("F#4", 2), ("F#4", 1), ("D4", 1), ("D4", 2), ("F4", 1), ("Bb4", 1), ("E4", 2), ("G4", 1), ("C5", 1),
                   ("F#4", 3), ("F#4", 2.6)], 88)
T["v1"].line(0, CALL + [("D5", 2, 4), ("F5", 2, 6), ("E5", 2, 6), ("G5", 2, 8), ("F#5", 2, 8), ("A5", 3, 8),
                        ("F#5", 1, -14), ("E5", 1.8, -24)], 96, transpose=0)
T["v1lo"].line(12, [("Bb4", 2), ("D5", 2), ("C5", 2), ("E5", 2), ("D5", 2), ("F#5", 3), ("D5", 1, -14), ("D5", 1.8, -24)], 88)
T["flute"].line(0, CALL[:11], 90, transpose=12)
T["flute"].line(12, [("D6", 4), ("E6", 4), ("F#6", 4)], 86)
pa = pb = pt = None
for t, d, sym in chords(FANFARE):
    soft = 0 if t < 24 else -12 if t < 26 else -26
    pa = voice(sym, 2, n("D3"), n("E4"), pa)
    pb = voice(sym, 2, n("B3"), n("A4"), pb)
    pt = voice(sym, 2, n("A2"), n("D4"), pt)
    r = bass_note(sym, n("D2"))
    for p in pa:
        T["vla"].note(t, p, d, 88 + soft, True)
    for p in pb:
        T["v2"].note(t, p, d, 84 + soft, True)
    T["vc"].note(t, r, d, 88 + soft, True)
    T["cb"].note(t, bass_note(sym, n("E1")), d, 84 + soft, True)
    if t < 26:
        T["tbn"].note(t, pt[1], d * .96, 92 + soft)
        T["tbn2"].note(t, pt[0], d * .96, 90 + soft)
        T["tuba"].note(t, bass_note(sym, n("F1")), d * .95, 90 + soft)
    if t < 24:
        tones = [r + 12] + arp(sym, r + 13, r + 26)
        for k in range(int(d * 2)):
            acc = 12 if k in (0, 3, 6) else 0
            T["vc_sp"].note(t + k / 2, r + 12 if r < n("G2") else r, .4, 74 + acc)
            T["vla_sp"].note(t + k / 2, tones[(0, 2, 1, 2, 3, 2, 1, 2)[k] % len(tones)], .4, 72 + acc)
        low = bass_note(sym, n("F2"))
        for k, v in ((0, 96), (1.5, 72), (2, 82), (3.5, 68)):
            T["timp"].note(t + k, low, .5, v)
        T["perc"].note(t, 36, 1, 90)
        T["perc"].note(t + 2, 36, 1, 70)
for bar in range(1, 5):  # rolling drum figures, soft enough to stay festive
    for k, v in ((1, 50), (2, 36), (2.5, 42), (3, 56), (3.5, 46)):
        T["snare"].note(bar * 4 + k, 37, .2, v)
T["roll"].note(16, "C3", 3.9, 88)
T["roll"].swell((16, -12), (20, -0.5))
T["perc"].note(0, 49, 4, 98)
T["perc"].note(8, 51, 4, 66)
T["perc"].note(20, 50, 4, 86)
T["perc"].note(20, 49, 4, 102)
T["timp"].note(24, "D3", 1, 74)
for b, v in ((0, 74), (8, 62), (20, 80)):
    T["bell"].note(b, "D5", 4, v)
T["horn"].note(27, "A3", 1, 58)


# ================================================================ the restful loop
def rest(at, bars):
    """Write the first `bars` bars of the loop at beat `at`; every pass is identical."""
    end = at + bars * 4

    def line(name, beat, seq, vel):
        b = at + beat
        keep = []
        for item in seq:
            if b < end:
                keep.append(item)
            b += item[1]
        if keep:
            T[name].line(at + beat, keep, vel)

    line("horn", 0, [("D4", 1.5, 4), ("E4", .5, -3), ("F#4", 1), ("A4", 1, 3), ("A4", 2, 2), ("F#4", 2, -2),
                     ("G4", 1.5, 2), ("A4", .5, -2), ("B4", 2, 4), ("A4", 3, 1), (None, 1),
                     ("D4", 1.5, 3), ("E4", .5, -3), ("F#4", 1), ("A4", 1, 3), ("D5", 2, 6), ("B4", 2),
                     ("G4", 1.5, 2), ("F#4", .5, -2), ("E4", 1), ("C#4", 1, -2), ("D4", 3)], 64)
    line("celloline", 12, [("E3", 1), ("A3", 1), ("C#4", 1.5, 3), ("B3", .5, -3), ("A3", 2), ("D3", 2), ("G3", 2), ("B3", 2),
                           ("B3", 2), ("A3", 1), ("G3", 1), ("F#3", 1), ("A3", 1), ("D4", 2, 3)], 56)
    line("v1", 32, [("B4", 2), ("D5", 2, 4), ("C#5", 3, 3), ("A4", 1, -3), ("A4", 1.5), ("B4", .5), ("C#5", 2, 3),
                    ("B4", 3, 2), ("A4", 1, -3), ("G4", 2), ("B4", 2, 3), ("A4", 3, 1), ("F#4", 1, -3),
                    ("G4", 1), ("A4", 1), ("B4", 1, 2), ("D5", 1, 4), ("D5", 2, 3), ("C#5", 2)], 66)
    line("horn2", 32, [("D4", 4), ("E4", 4), ("C#4", 4), ("D4", 4), ("B3", 4), ("D4", 4), ("B3", 4), ("D4", 2), ("C#4", 2)], 52)
    line("oboe", 64, [("A4", 1.5, 3), ("F#4", .5, -3), ("D4", 2), (None, 4), ("B4", 1.5, 4), ("A4", .5, -3), ("G4", 2)], 60)
    line("celloline", 68, [("D3", 1), ("F#3", 1), ("A3", 2, 3), (None, 4), ("A3", 1.5, 3), ("G3", .5, -3), ("F#3", 2)], 62)
    line("horn", 80, [("G4", 1.5, 3), ("A4", .5, -2), ("B4", 1, 2), ("G4", 1), ("D5", 2, 5), ("B4", 2), ("A4", 5, 1)], 60)
    line("clar", 88, [(None, 1), ("D4", 1), ("E4", 2), (None, 1), ("C#4", 1, -2), ("E4", 2, -2)], 52)
    pa = pb = None
    for t, d, sym in chords(REST, 0, bars):
        b = at + t
        v = 50 if t < 32 else 56 if t < 64 else 48
        pa = voice(sym, 2, n("D3"), n("E4"), pa)
        pb = voice(sym, 2, n("B3"), n("A4"), pb)
        for p in pa:
            T["vla"].note(b, p, d, v, t > 0)
        for p in pb:
            T["v2"].note(b, p, d, v - 4, t > 0)
        r, low = bass_note(sym, n("D2")), bass_note(sym, n("E1"))
        T["vc"].note(b, r, d, v, t > 0)
        # light pulse: plucked bass, low piano, a little pizzicato and soft hands
        up = bass_note(sym, n("E2"))
        fifth = arp(sym, up + 5, up + 9)[0]
        T["cb_pz"].note(b, low, 1, 60)
        T["vc_pz"].note(b, up, 1, 60)
        if d == 4:
            T["cb_pz"].note(b + 2, low, 1, 50)
            T["vc_pz"].note(b + 2.5, fifth, .5, 50)
            T["vc_pz"].note(b + 3, up, 1, 46)
        tones = arp(sym, n("D3"), n("A4"))
        for k in range(int(d * 2)):
            T["piano"].note(b + k / 2, tones[(0, 2, 3, 4, 2, 3, 4, 3)[k] % len(tones)], 1.0, 50 + (6 if k % 4 == 0 else 0))
        for k in range(1, int(d), 2):
            for p in voice(sym, 2, n("A3"), n("G4")):
                T["vla_pz"].note(b + k, p, .5, 48)
            if 32 <= t < 64:
                T["vln_pz"].note(b + k + .5, voice(sym, 1, n("G4"), n("D5"))[0], .5, 44)
    for bar in range(bars):
        for k, p, v in ((0, 65, 36), (1.5, 63, 28), (2.5, 63, 24), (3, 65, 32)):
            T["hand"].note(at + bar * 4 + k, p, .5, v)


for i, bars in ((0, LOOP), (1, LOOP), (2, 1)):
    rest((INTRO + i * LOOP) * 4, bars)
for name in ("v2", "vla", "vc"):
    T[name].swell((0, -2.5), (24, -2.5), (28, -2), (BARS * 4, -2))
# the fanfare opens the screen at full size without jumping at the listener
for name in ("horn", "horn2", "tpt", "tpt2", "tbn", "tbn2", "tuba", "flute", "v1", "v1lo", "cb", "vla_sp", "vc_sp",
             "timp", "perc", "snare", "bell"):
    T[name].swell((0, -2.5), (26, -2.5), (27, 0), (BARS * 4, 0))


def finish(y):
    """Cut at the start of pass 3 and make the jump to pass 2 continuous."""
    grid, secs = s.clock()
    start, stop = (int(round((np.interp((INTRO + i * LOOP) * 4, grid, secs) + SR // 10 / SR) * SR)) for i in (1, 2))
    y = y[:stop].copy()
    w = int(0.045 * SR)
    a = np.linspace(0, np.pi / 2, w)[:, None]
    # Both sides play the same notes, so a constant-gain fade keeps the level.
    y[-w:] = y[-w:] * np.cos(a) ** 2 + y[start - w:start] * np.sin(a) ** 2
    out = os.path.join(ROOT, "out", "shift_done")
    sf.write(out + ".wav", y, SR, subtype="PCM_16")
    with sf.SoundFile(out + ".ogg", "w", SR, 2, format="OGG", subtype="VORBIS", compression_level=0.35) as f:
        for i in range(0, len(y), SR):
            f.write(y[i:i + SR])
    return y, start


if __name__ == "__main__":
    import pyloudnorm
    from orch import report
    y, stems = render(s, os.path.join(ROOT, "out", "shift_done"), lufs=-17, loop=False)
    report(s, y, stems, SECTIONS)
    y, start = finish(y)
    print(f"seconds {len(y) / SR:.4f}  loop_offset {start / SR:.4f}  loop length {(len(y) - start) / SR:.4f}  "
          f"LUFS {pyloudnorm.Meter(SR).integrated_loudness(y):.1f}")
