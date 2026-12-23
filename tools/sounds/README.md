# Sound effects

Builds the sound effects of the game (`assets/audio/sfx/`) from recordings and synthesis.

The recordings are clips of FSD50K, all under CC0: free to use, no credit needed. `recordings.csv` lists each with its Freesound number, title, author and the sounds it is used in.

1. `pip install numpy scipy soundfile soxr pyloudnorm`
2. Get the recordings: `python fetch.py`
3. Render the two jingles: `python jingles.py` (needs the instruments of `tools/music`, see its README)
4. Build the sounds: `python build.py`, or only some: `python build.py siren door`

| File | Holds |
|---|---|
| `sounds.py` | one function per sound |
| `jingles.py` | `saved` and `lost`, played by the orchestra |
| `dsp.py` | cutting, filtering, seamless loops, echo, loudness |

Every file is built at -20 LUFS. How loud a sound is in the game is set by `GAIN` in `scripts/audio/sounds.gd`. A sound with several takes has numbered files (`bird_1`, `bird_2`, ...); their count is in `VARIANTS`.
