# Soundtrack

The scores of the game's music, written in Python and rendered with recorded instruments.

1. Get the instruments: `git clone --depth 1 --branch SFZ https://github.com/sgossner/VSCO-2-CE.git lib/vsco` (2.3 GB, licence CC0: free to use, no credit needed).
2. `pip install numpy scipy soundfile soxr pedalboard pyloudnorm matplotlib`
3. Render a track: `python tracks/call_a.py` writes `out/call_a.wav` and `.ogg` and prints the balance of each section.
4. Check it: `python check_audio.py call_a`, `python check_harmony.py call_a`, `python check_melody.py call_a`.
5. Encode all tracks for the game: `python encode.py ../../assets/audio/music`

| Score | Game file | Plays |
|---|---|---|
| `main_theme` | `menu_first_light` | behind the main menu |
| `quiet_a`, `quiet_b` | `quiet_*` | between calls |
| `call_a`, `call_b` | `call_*` | while a call is open |
| `done_a`, `done_b` | `done_*` | once after the last open call |
| `shift_done` | `shift_end_of_shift` | under the result card: a fanfare once, then a loop |

`tracks/shift_done.py` prints where its loop starts. That number belongs in `LOOP_FROM` in `scripts/audio/music.gd`.
All tracks use the notes of D major / B minor, so any two can overlap in a crossfade.
