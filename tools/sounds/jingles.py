"""The jingles, played by the soundtrack's orchestra (tools/music) in D major / B minor like the tracks."""
import os
import sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "music"))
from orch import Score, render


def saved(s):  # brass: a rising call
    t, t2, k, h = s.track("t", "tpt_st", 0), s.track("t2", "tpt", 0), s.track("k", "timp", -4), s.track("h", "horn", -3)
    for b, p in ((0, "A4"), (.5, "D5"), (1, "F#5")): t.note(b, p, .4, 100)
    t2.note(1.5, "A5", 1.6, 100); h.chord(1.5, ("D4", "F#4", "A4"), 1.6, 90); s.track("b", "tbn", -4).note(1.5, "D3", 1.6, 85); k.note(1.5, "D3", 1, 95)


def lost(s):  # horns sinking
    h, b, k = s.track("h", "horn", 0), s.track("b", "tbn", -5), s.track("k", "timp", -5)
    h.line(0, [("F#4", 1), ("E4", 1), ("D4", 2)], 80); b.line(0, [("D3", 1), ("C#3", 1), ("B2", 2)], 70); k.note(2, "B2", 1, 80)


def unlock(s):  # something new: a quick run up, then the brass lands on D
    t, t2, h, k = s.track("t", "tpt_st", 0), s.track("t2", "tpt", 0), s.track("h", "horn", -3), s.track("k", "timp", -4)
    for b, p in ((0, "D5"), (.25, "D5"), (.5, "F#5"), (.75, "A5")): t.note(b, p, .22, 100)
    t2.note(1.25, "D6", 1.7, 100); h.chord(1.25, ("F#4", "A4", "D5"), 1.7, 92); s.track("b", "tbn", -4).note(1.25, "D3", 1.7, 85); k.note(1.25, "D3", 1, 95)


if __name__ == "__main__":
    os.makedirs(HERE + "/out/jingles", exist_ok=True)
    for name, play, bpm in (("saved", saved, 150), ("lost", lost, 100), ("unlock", unlock, 132)):
        s = Score(bpm=bpm, beats=4, seed=5 if name == "unlock" else 3); play(s)
        render(s, f"{HERE}/out/jingles/{name}", lufs=-18, wet=.3, rt=1.4, workers=4, loop=False)
