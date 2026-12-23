"""Lists semitone clashes held for at least a beat between sustained parts. Usage: check_harmony.py main_theme"""
import sys, importlib
sys.path.insert(0, "tracks")
m = importlib.import_module(sys.argv[1]); s = m.s; B = getattr(m, 'BPB', 4)
N = "C C# D D# E F F# G G# A A# B".split()
ev = [(b, b + d, p, t.name) for t in s.tracks if t.patch["mode"] == "sus" and not t.patch.get("unpitched") for b, p, d, v, l in t.notes]
seen = {}
for i, (a0, a1, p, x) in enumerate(ev):
    for b0, b1, q, y in ev[i + 1:]:
        o = min(a1, b1) - max(a0, b0)
        if o >= 1 and abs(p - q) in (1, 13):
            at = max(a0, b0); seen.setdefault((at, tuple(sorted((p, q)))), set()).update((x, y))
for (at, (p, q)), who in sorted(seen.items()):
    print(f"bar {int(at//B)} beat {at%B+1:.1f}: {N[p%12]}{p//12-1} vs {N[q%12]}{q//12-1}  {sorted(who)}  chord {m.HARMONY[min(int(at//B),len(m.HARMONY)-1)]}")
lo_hi = {}
for t in s.tracks:
    if t.notes and not t.patch.get("unpitched"): print(t.name, min(k[1] for k in t.notes), max(k[1] for k in t.notes), end="; ")
print()
