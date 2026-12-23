"""Loop seam, clicks, stereo and spectrum of a render, plus a picture. Usage: check_audio.py main_theme"""
import sys, numpy as np, soundfile as sf, matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
from scipy.signal import spectrogram, welch
x, sr = sf.read(f"out/{sys.argv[1]}.wav"); m = x.mean(1)
o, _ = sf.read(f"out/{sys.argv[1]}.ogg"); print("ogg same length:", len(o) == len(x), "peak", abs(o).max().round(3))
print("seam jump", np.abs(x[0] - x[-1]).max().round(4), "typical step", np.abs(np.diff(m)).mean().round(4))
r = lambda a: 20 * np.log10(np.sqrt((a ** 2).mean()) + 1e-9)
print("around seam dB (0.5 s blocks):", [round(r(np.roll(m, sr * 2)[int(k*sr/2):int((k+1)*sr/2)]), 1) for k in range(8)])
hp = np.abs(np.diff(m, 3)); w = hp[:len(hp)//256*256].reshape(-1, 256); pk = w.max(1); med = np.convolve(pk, np.ones(41)/41, "same")
bad = np.nonzero(pk > 12 * med)[0]; print("click suspects (s):", (bad * 256 / sr).round(2)[:20])
print("L/R corr", np.corrcoef(x.T)[0, 1].round(2))
f, p = welch(m, sr, nperseg=8192)
for a, b in ((30,80),(80,160),(160,320),(320,640),(640,1250),(1250,2500),(2500,5000),(5000,10000),(10000,16000)):
    k = (f >= a) & (f < b); print(f"{a}-{b}: {10*np.log10(p[k].sum()*f[1]):.1f}", end="  ")
print()
f, t, S = spectrogram(m, sr, nperseg=4096, noverlap=2048); fig, ax = plt.subplots(2, 1, figsize=(15, 8), height_ratios=[3, 1])
ax[0].pcolormesh(t[::3], f[:900], 10 * np.log10(S[:900, ::3] + 1e-12), vmin=-95, vmax=-35, cmap="magma"); ax[0].set_yscale("log"); ax[0].set_ylim(40, 9000)
ax[1].plot(np.arange(0, len(m), 400) / sr, m[::400], lw=.4); ax[1].set_xlim(0, len(m) / sr); plt.tight_layout(); plt.savefig(f"out/{sys.argv[1]}.png", dpi=70)
