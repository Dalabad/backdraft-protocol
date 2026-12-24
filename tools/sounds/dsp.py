"""Editing tools for the game sounds: mono, 44.1 kHz, float arrays."""
import os
import numpy as np, soundfile as sf, soxr, pyloudnorm as pyln
from scipy.signal import butter, sosfiltfilt, fftconvolve, stft, istft
from scipy.ndimage import uniform_filter1d, minimum_filter1d
SR = 44100
HERE = os.path.dirname(os.path.abspath(__file__))
db = lambda g: 10 ** (g / 20)
def rec(i, a=0.0, b=None):
    x, sr = sf.read(f"{HERE}/raw/{i}.wav")
    x = x.mean(1) if x.ndim > 1 else x
    x = x[int(a * sr):None if b is None else int(b * sr)]
    return x if sr == SR else soxr.resample(x, sr, SR)
def _f(x, f, kind, o): return sosfiltfilt(butter(o, f, kind, fs=SR, output="sos"), x)
hp = lambda x, f, o=2: _f(x, f, "high", o)
lp = lambda x, f, o=2: _f(x, f, "low", o)
def eq(x, f, g, w=1.0):
    """Bell of g dB at f, w octaves wide, no phase shift."""
    X = np.fft.rfft(x); fr = np.maximum(np.fft.rfftfreq(len(x), 1 / SR), 1)
    return np.fft.irfft(X * db(g * np.exp(-.5 * (np.log2(fr / f) / (w / 2)) ** 2)), len(x))
def speed(x, r): return soxr.resample(x, SR, SR / r)      # r > 1: faster and higher
def denoise(x, quiet, amount=.9, over=2.0):
    """Take the steady noise measured in quiet=(a, b) seconds, or an array, out of x."""
    q = x[int(quiet[0] * SR):int(quiet[1] * SR)] if isinstance(quiet, tuple) else quiet
    n = np.median(np.abs(stft(q, SR, nperseg=1024)[2]), 1)[:, None] * over
    Z = stft(x, SR, nperseg=1024)[2]; m = np.abs(Z)
    g = np.clip(1 - n / np.maximum(m, 1e-9), 1 - amount, 1); g = uniform_filter1d(uniform_filter1d(g, 3, axis=1), 3, axis=0)
    return istft(Z * g, SR, nperseg=1024)[1][:len(x)]
def even(x, win=1.0, strength=1.0):
    """Level out slow changes of loudness."""
    e = np.sqrt(uniform_filter1d(x ** 2, int(win * SR), mode="nearest") + 1e-9); return x * (np.sqrt((x ** 2).mean()) / e) ** strength
def env(x, a=.005, r=.05):
    x = x.copy(); a, r = (min(len(x), max(1, int(s * SR))) for s in (a, r))
    x[:a] *= np.sin(np.linspace(0, np.pi / 2, a)) ** 2; x[-r:] *= np.cos(np.linspace(0, np.pi / 2, r)) ** 2; return x
def loop(x, fade=.4, search=1.0):
    """Seamless loop: ends where the sound best matches its own start, then crossfades."""
    F, S = int(fade * SR), int(search * SR); head = x[:F]; p0 = max(F, len(x) - F - S); area = x[p0:]
    c = fftconvolve(area, head[::-1], "valid"); e = np.sqrt(np.maximum(np.convolve(area ** 2, np.ones(F), "valid") if F < 3000 else fftconvolve(area ** 2, np.ones(F), "valid"), 1e-9))
    r = c / (e * np.sqrt((head ** 2).sum()) + 1e-9); k = int(r.argmax()); rho = max(0, float(r[k])); p = p0 + k
    w = np.linspace(0, 1, F); out = x[:p].copy()
    out[:F] = (x[p:p + F] * (1 - w) + head * w) / np.sqrt(w ** 2 + (1 - w) ** 2 + 2 * w * (1 - w) * rho); return out
def mix(*parts):
    """(array, dB, start second) ... added up."""
    n = max(int(s * SR) + len(x) for x, g, s in parts); o = np.zeros(n)
    for x, g, s in parts: k = int(s * SR); o[k:k + len(x)] += x * db(g)
    return o
def unit(x): return x / max(1e-9, np.sqrt((x ** 2).mean()))
def tile(x, secs): return np.tile(x, int(np.ceil(secs * SR / len(x))))[:int(secs * SR)]
def limit(x, ceil=.89):
    p = np.abs(x); n = int(.004 * SR); g = np.minimum(1, ceil / np.maximum(p, 1e-9)); g = uniform_filter1d(minimum_filter1d(g, 2 * n + 1), n); return x * g
def street(x, wet=.25, tail=.5, seed=3, wrap=False):
    """Outdoor echo: house fronts nearby, then a short diffuse tail. wrap: for loops."""
    r = np.random.default_rng(seed); n = int(tail * 2 * SR); t = np.arange(n) / SR
    h = r.normal(0, 1, n) * np.exp(-6.9 * t / tail) * (t > .02) * .02
    for d, g in ((.023, .5), (.041, .4), (.067, .3), (.098, .2), (.143, .12)): h[int(d * SR)] += g * r.choice((-1, 1))
    h = lp(h, 4500, 1); y = fftconvolve(x, h)
    if wrap: o = y[:len(x)].copy(); o[:len(y) - len(x)] += y[len(x):] if len(y) - len(x) <= len(x) else 0; return x + wet * o
    return np.concatenate([x, np.zeros(len(y) - len(x))]) + wet * y
def loudness(x):
    y = tile(x, 1.0) if len(x) < SR else x
    return pyln.Meter(SR).integrated_loudness(y)
def level(x, lufs=-20.0):
    """To the comparison loudness; peaks limited."""
    for _ in range(2): x = limit(x * db(np.clip(lufs - loudness(x), -60, 60)))
    return x
