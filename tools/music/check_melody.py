"""Pitch, timing and evenness of the lead lines, measured on their rendered stems. Usage: check_melody.py main_theme"""
import sys, importlib, numpy as np
sys.path.insert(0, "tracks")
import orch
from orch import SR, PRE
from concurrent.futures import ProcessPoolExecutor
m = importlib.import_module(sys.argv[1]); s = m.s; grid, secs = s.clock()
def one(name):
    t = next(t for t in s.tracks if t.name == name)
    end = int(np.interp(s.beats, grid, secs) * SR); total = PRE + end + 7 * SR
    x = np.load(orch.render_track((t.name, t.patch, t.notes, grid, secs, total, s.seed))[1], mmap_mode="r")
    cents, early, lev = [], [], []
    for b, p, d, v, l in t.notes:
        a, e = (PRE + np.interp([b, b + d], grid, secs) * SR).astype(int)
        y = np.asarray(x[a:e]).mean(1); r = lambda q: 20 * np.log10(np.sqrt((q ** 2).mean()) + 1e-9)
        body = r(y[len(y)//3:]); early.append(r(y[int(.03*SR):int(.10*SR)]) - body); lev.append(body - .8 * v * 30 / 127)
        z = y[int(.06*SR):] * np.hanning(len(y) - int(.06*SR)); X = np.abs(np.fft.rfft(z, 1 << 18)); f0 = 440 * 2 ** ((p - 69) / 12)
        c = np.arange(-80, 81, 2); sc = sum(np.interp(f0 * h * 2 ** (c / 1200), np.arange(len(X)) * SR / (1 << 18), X) for h in (1, 2, 3)); cents.append(c[np.argmax(sc)])
    q = lambda v: " ".join(f"{k:+.0f}" for k in np.percentile(v, [0, 10, 50, 90, 100]))
    return f"{name:9s} notes {len(cents):3d} | cents {q(cents)} | level 30-100 ms after beat vs body dB {q(early)} | evenness dB {q(np.array(lev) - np.median(lev))}"
if __name__ == "__main__":
    with ProcessPoolExecutor(6) as ex:
        for l in ex.map(one, sys.argv[2:] or ["horn", "tpt", "v1", "v1hi", "flute", "oboe", "celloline", "clar"]): print(l)
