# Backdraft Protocol

A real-time isometric firefighting command game. Run a fire station: send its engines and troop carriers out of their bays to put out fires across a city, connect to water sources and get victims to safety. Car crashes block the roads: cut the occupants free, foam the spilt fuel and let the tow trucks clear it. Each fire type follows its own rules, and the wrong agent makes it worse. Money earned grows the station with new bays and vehicles.

See [PROJECT.MD](PROJECT.MD) for the full design document.

Plays on PC (mouse and keyboard) and tablets (touch): tap to select and to give orders, drag to pan, pinch to zoom; every key has an on-screen button.

## Requirements

- [Godot 4.7](https://godotengine.org/) (Forward+ renderer)

No other downloads: every model, effect and sound is made by the project itself
(Blender scripts for the kits, shaders and code for fire, smoke and audio).

## Setup

1. Clone the repo.
2. Open `project.godot` in Godot and press **F5**.

## Tests

```bash
./run_tests.sh                 # fast suites: grid, station, touch, city, accident, mission (~50 s)
./run_tests.sh all             # + the balance bot (~1.5 min)
./run_tests.sh grid,mission    # only some suites
./run_tests.sh --import        # re-import assets first
```

Set `GODOT` to your Godot executable if it is not at the default path in `run_tests.sh`.

## Project layout

| Path | Contents |
|---|---|
| `scripts/core/` | Fire grid simulation, main game loop, game data |
| `scripts/units/` | Fire engines, troop carriers, crews, ambulances, victims |
| `scripts/world/` | Fire station, buildings, vegetation, water points, daylight, outskirts |
| `scripts/audio/` | Synthesised sounds (`synth.gd`) and the sound manager (`audio.gd`, M mutes) |
| `scripts/fx/`, `shaders/` | Fire, smoke and steam, fire sound, spray, hoses, beacons, headlights, ambience (clouds, birds, chimneys), materials |
| `assets/` | Building, unit and vegetation kits (`.glb`) |
| `tools/blender/` | Blender scripts that generate the `.glb` kits |
| `tools/fx_lab.gd` | Screenshots of every fire effect, day and night, for tuning |
| `tests/` | Headless test runner |
