# Backdraft Protocol

A real-time isometric firefighting command game. Run a fire station: send its engines and troop carriers out of their bays to put out fires across a city, connect to water sources and get victims to safety. Car crashes block the roads: cut the occupants free, foam the spilt fuel and let the tow trucks clear it. Each fire type follows its own rules, and the wrong agent makes it worse. Money earned grows the station with new bays and vehicles.

See [PROJECT.MD](PROJECT.MD) for the full design document.

## Requirements

- [Godot 4.7](https://godotengine.org/) (Forward+ renderer)
- **Vefects Free Fire VFX** (free, not included in this repo, see below)

## Setup

1. Clone the repo.
2. Download the free **Free Fire VFX** pack from [Vefects](https://vefects.com/).
3. Copy it into the project so this path exists: `Vefects/Free Fire VFX/`
   (for example `Vefects/Free Fire VFX/Particles/`).
4. Open `project.godot` in Godot and press **F5**.

> **Why is Vefects missing?** Its license does not allow uploading the assets to public repositories, so the folder is in `.gitignore`. Without it, the fire particle effects and noise textures will not load.

## Tests

```bash
./run_tests.sh                 # fast suites: grid, station, city, mission (~35 s)
./run_tests.sh all             # + the balance bot (~2.5 min)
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
| `scripts/fx/`, `shaders/` | Spray, hoses, beacons, headlights, materials |
| `assets/` | Building, unit and vegetation kits (`.glb`) |
| `tools/blender/` | Blender scripts that generate the `.glb` kits |
| `tests/` | Headless test runner |
