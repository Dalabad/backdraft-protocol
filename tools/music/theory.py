"""Chord spelling and smooth voice leading."""
import re
from itertools import combinations
from orch import NAMES

QUALITY = {"": (0, 4, 7), "m": (0, 3, 7), "7": (0, 4, 7, 10), "m7": (0, 3, 7, 10),
           "maj7": (0, 4, 7, 11), "maj9": (0, 4, 7, 11, 14), "m9": (0, 3, 7, 10, 14),
           "add9": (0, 4, 7, 14), "sus4": (0, 5, 7), "7sus4": (0, 5, 7, 10), "6": (0, 4, 7, 9),
           "sus2": (0, 2, 7), "dim": (0, 3, 6)}


def pc(name):
    return (NAMES[name[0]] + name.count("#") - name.count("b")) % 12


def chord(sym):
    """'F#m7/A' to (bass pitch class, [chord pitch classes])."""
    top, _, bass = sym.partition("/")
    m = re.fullmatch(r"([A-G][#b]?)(.*)", top)
    root = pc(m[1])
    return (pc(bass) if bass else root), [(root + i) % 12 for i in QUALITY[m[2]]]


def bass_note(sym, lo):
    b, _ = chord(sym)
    return lo + (b - lo) % 12


def voice(sym, count, lo, hi, prev=None):
    """Pick `count` chord notes in lo..hi that move least from `prev`."""
    _, pcs = chord(sym)
    pool = [p for p in range(lo, hi + 1) if p % 12 in pcs]
    best, cost = None, 1e9
    for c in combinations(pool, count):
        gaps = [b - a for a, b in zip(c, c[1:])]
        have = {p % 12 for p in c}
        k = 6 * (min(count, len(pcs)) - len(have)) + sum(4 for g in gaps if g < 3 or g > 9)
        k += (3 if pcs[1] not in have else 0)
        k += sum(abs(a - b) for a, b in zip(c, prev)) if prev else abs(sum(c) / count - (lo + hi) / 2)
        if k < cost:
            best, cost = c, k
    return list(best)


def arp(sym, lo, hi):
    _, pcs = chord(sym)
    return [p for p in range(lo, hi + 1) if p % 12 in pcs]
