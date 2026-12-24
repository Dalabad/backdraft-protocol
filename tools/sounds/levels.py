"""How loud the game sounds are against the music: python levels.py <folder>

Reads the recordings of tools/sound_levels.gd. Game means the game sounds with the sirens.
"""
import glob
import os
import sys
import numpy as np, soundfile as sf, pyloudnorm as pyln


def loud(path):
    """(loudness of it all, of its loudest 3 seconds) in LUFS; -99 when silent or missing."""
    if not os.path.exists(path): return -99.0, -99.0
    x, sr = sf.read(path)
    siren = path.replace("_game", "_siren")
    if siren != path and os.path.exists(siren):
        y = sf.read(siren)[0]; n = min(len(x), len(y)); x = x[:n] + y[:n]
    m = pyln.Meter(sr); n = 3 * sr
    if len(x) < n or np.abs(x).max() < 1e-5: return -99.0, -99.0
    l = lambda y: max(-99.0, m.integrated_loudness(y))
    return l(x), max(l(x[a:a + n]) for a in range(0, len(x) - n + 1, sr // 2))


if __name__ == "__main__":
    print(f"{'scene':10s} {'music':>7s} {'game':>7s} {'loudest 3 s':>12s} {'music over game':>16s}")
    for p in sorted(glob.glob(f"{sys.argv[1]}/*_music.wav")):
        m, g = loud(p), loud(p.replace("_music", "_game"))
        print(f"{os.path.basename(p)[:-10]:10s} {m[0]:7.1f} {g[0]:7.1f} {g[1]:12.1f} {m[0] - g[0]:+16.1f}")
