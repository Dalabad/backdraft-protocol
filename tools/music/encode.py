"""Encodes the finished tracks for the game: python encode.py <target folder>"""
import os, sys
from concurrent.futures import ThreadPoolExecutor
import numpy as np, soundfile as sf
SR = 44100; OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"); DEST = sys.argv[1]
NAMES = {"main_theme": "menu_first_light", "call_a": "call_rolling_out", "call_b": "call_hoses_and_horsepower", "done_a": "done_everyone_safe",
         "done_b": "done_back_to_the_station", "quiet_a": "quiet_coffee_in_the_yard", "quiet_b": "quiet_lights_over_town", "shift_done": "shift_end_of_shift"}
def one(item):
    src, name = item; x = sf.read(f"{OUT}/{src}.wav")[0]
    if src.startswith("done"):  # played once: cut the silent end
        x = x[:np.nonzero(np.abs(x).max(1) > 10 ** (-56 / 20))[0][-1] + 1].copy(); k = SR // 2; x[-k:] *= np.linspace(1, 0, k)[:, None]
    p = f"{DEST}/{name}.ogg"
    with sf.SoundFile(p, "w", SR, 2, format="OGG", subtype="VORBIS", compression_level=0.55) as f:
        for i in range(0, len(x), SR): f.write(x[i:i + SR])
    y = sf.read(p)[0]
    return f"{name:28s} {len(x)/SR:8.4f}s {os.path.getsize(p)/1e6:.2f} MB {os.path.getsize(p)*8/len(x)*SR/1000:.0f} kbps, same length {len(y)==len(x)}, peak {np.abs(y).max():.2f}, error {20*np.log10(np.sqrt(((y-x)**2).mean())/np.sqrt((x**2).mean())):.0f} dB"
with ThreadPoolExecutor(8) as ex: print("\n".join(ex.map(one, NAMES.items())))
