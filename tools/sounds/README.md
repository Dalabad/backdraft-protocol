# Sound effects

Builds the sound effects of the game (`assets/audio/sfx/`) from recordings and synthesis.

The recordings are clips of FSD50K, all under CC0: free to use, no credit needed. `recordings.csv` lists each with its Freesound number, title, author and the sounds it is used in.

1. `pip install numpy scipy soundfile soxr pyloudnorm`
2. Get the recordings: `python fetch.py`
3. Render the three jingles: `python jingles.py` (needs the instruments of `tools/music`, see its README)
4. Build the sounds: `python build.py`, or only some: `python build.py siren door`

| File | Holds |
|---|---|
| `sounds.py` | one function per sound |
| `jingles.py` | `saved`, `lost` and `unlock`, played by the orchestra |
| `dsp.py` | cutting, filtering, seamless loops, echo, loudness |
| `voice/` | "Hallo! Huhu!" for `help_call`, spoken by the default voice of Chatterbox (a computer voice, no real person) |
| `levels.py` | how loud the game is against the music |

Every file is built at -20 LUFS. How loud a sound is in the game is set by `GAIN` in `scripts/audio/sounds.gd`. A sound with several takes has numbered files (`bird_1`, `bird_2`, ...); their count is in `VARIANTS`.

## Checking the balance

`tools/sound_levels.gd` plays a scene of the test map with every slider at 100 % and records music and game sounds apart; `levels.py` compares the recordings:

    godot --headless --audio-driver Dummy --path . -s res://tools/sound_levels.gd -- <folder> flood 12
    python levels.py <folder>

Scenes: `start`, `near`, `far`, `drive`, `drive_far`, `fight`, `flood`, `gas`, `storm`. Aim: the music 2 to 6 dB above the game sounds; a storm may be a little louder than the music, and sirens (`drive`, `drive_far`) stand clearly above it.
