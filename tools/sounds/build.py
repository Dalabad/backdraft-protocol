"""Renders the sound effects into the game: python build.py [names]

Every file ends up at -20 LUFS; how loud a sound is in the game is set by GAIN in scripts/audio/sounds.gd.
"""
import os
import sys
import warnings
from concurrent.futures import ProcessPoolExecutor
import numpy as np, soundfile as sf
warnings.filterwarnings("ignore")
import sounds as K
from dsp import *

OUT = os.path.join(HERE, "..", "..", "assets", "audio", "sfx")
JINGLES = {"saved": 2.8, "lost": 3.6, "unlock": 2.4}  # seconds kept


def jingle(name):
    x = sf.read(f"{HERE}/out/jingles/{name}.wav")[0].mean(1); a = np.abs(x); x = x[max(0, np.flatnonzero(a > a.max() * .02)[0] - 200):]
    return env(x[:int(JINGLES[name] * SR)], .001, .8)


def write(name, x):
    p = f"{OUT}/{name}.ogg"; sf.write(p, x, SR, format="OGG", subtype="VORBIS", compression_level=.55); y = sf.read(p)[0]
    return f"{name:14s} {len(x)/SR:6.2f}s {loudness(x):6.1f} LUFS peak {np.abs(y).max():.2f} {os.path.getsize(p)/1000:4.0f}k same length {len(x) == len(y)}"


def one(name):
    if name.startswith("hoof"):  # six strikes share one level, measured on a gallop
        hs = K.hoofs(name == "hoof_paved"); g = min(db(-20 - loudness(K.ride(hs))), .85 / max(np.abs(h).max() for h in hs))
        return "\n".join([write(f"{name}_{i + 1}", h * g) for i, h in enumerate(hs)] + [f"{name}: gallop at {loudness(K.ride(hs) * g):.1f} LUFS"])
    x = jingle(name) if name in JINGLES else K.S[name][0]()
    return write(name, level(x - x.mean()))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    with ProcessPoolExecutor(12) as ex: print("\n".join(ex.map(one, sys.argv[1:] or list(K.S) + list(JINGLES) + ["hoof_paved", "hoof_soft"])))
