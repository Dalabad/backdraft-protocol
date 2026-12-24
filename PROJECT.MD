# Backdraft Protocol: Design Document

**Engine:** Godot 4.8 (Forward+)
**Status:** Playable, in active development
**Origin:** Pivot from a first-person 3D firefighting concept to an isometric real-time command game, to reduce asset needs while keeping the core idea: *different fires need different solutions.*

---

## 1. Vision

The player runs a fire station. Its vehicles and crews answer alarms across a living town. Each kind of fire has its own rules, and the wrong agent can make things worse (water on an oil fire spreads it). The player reads the situation, sends the right vehicles and picks the right agent, while saving people and buildings.

**Goals**
- A fun game to learn with and to play with friends who love the theme
- Reading the situation and choosing the right solution is the core skill
- Playable by children who cannot read yet: every choice has a picture as well as text

---

## 2. Core Loop

1. A shift starts with a first fire. More alarms follow, with a pause after each call.
2. The player sends vehicles from their bays, picks the agent and gives the crews their jobs.
3. Crews put fires out, rescue people and clear the scene. The vehicles drive home.
4. The shift ends when every alarm is dealt with, or fails after too many losses.
5. Money and stars carry over: money buys bays and vehicles, stars open new content.

**Endless mode** keeps the alarms coming until the player ends the shift or loses too much.

---

## 3. Fires and Agents

| Fire | Water | Foam | CO2 |
|---|---|---|---|
| Normal (wood, paper) | best | works | weak |
| Oil | makes it worse, splashes | best | weak |
| Electrical | makes it worse | makes it worse | best |

- Electrical fires and CO2 are unlocked in the Incidents tree. They cut the power to the lamps and windows around them.
- The type shows in the look of the fire and in icons. There is no scouting step.

---

## 4. Incidents

House fires and flare-ups happen from the start. So does a fire at the farm: the barn is full of hay, burns fast and throws embers to the stable, and there are ponds instead of hydrants. The Incidents tree adds the rest, in this order:

1. **Cat in a tree:** a crew's ladder or the ladder truck gets it down.
2. **Bin fire:** small and quick; left alone it lights the house behind it.
3. **Fallen tree:** blocks the road until a crew saws it up and clears it.
4. **Grass fire:** spreads fast; crews beat it out before it reaches the houses. Fields of ripe crops burn too, even faster.
5. **Gas leak:** evacuate, shut the valve and keep vehicles away, or it explodes.
6. **Electric fire:** needs CO2.
7. **Car fire:** a parked car burns in a lot.
8. **Car crash:** cut people free, foam the fuel; tow trucks clear the road.
9. **Flooding:** shut the water off, then an engine's crew pumps it away.
10. **Storm night:** lightning, fallen trees and skidding cars all over town; the rain slows the fires.

---

## 5. Station, Vehicles and Crews

### Station
Starts with **2 bays** and grows to 5. Bays and vehicles are bought between shifts, where a bay is ready at once, or during a shift, where it takes time to build. Every vehicle has its own bay and backs in when it comes home.

### Vehicles
- **Fire engine:** deck gun, water tank and an attack crew on a hand line. Its crew lays the supply line. Later models are a big city engine (large tank), a 1990s engine and an oldtimer (two hand lines each).
- **Troop carrier:** one crew that rescues or fights fires. Later models differ in price, speed and looks.
- **Ladder truck:** reaches people on the upper floors of tall buildings, and can fight fires from the basket.
- **Horse carriage (1898):** pumped by hand, drives across parks and meadows.
- **Ambulances and tow trucks** come by themselves when they are needed.

### Water
Engines start on their tank, except the oldtimer and the carriage, which have none. For a steady supply a crew lays a line to a hydrant, a pond or another engine, within reach of the hose.

---

## 6. Town and Fire Simulation

- **Towns:** Elm Park (made by hand), Maple Hill (two large and five small villages, always the same) and a random map with new streets every shift: a city, villages or a small city with villages.
- **Life in town:** cars with working junctions and parking lots, pedestrians, a 24-hour clock, clouds and rain.
- **Time of day:** day, sunset, night, or a shift that runs from day into night.
- **Fire:** simulated on a coarse grid with one fire state per tile. Spread depends on material and fire type; rain slows it. There is no wind.
- **Look:** low-poly 3D with a fixed camera angle; the view can be moved, zoomed and turned.

---

## 7. People

- Some people walk out by themselves; others are trapped and need a crew.
- Crews carry them to a safe kerb. The hospital sends an ambulance, and only then do they count as saved.
- People high up in tall buildings can only be reached with the ladder truck.

---

## 8. Winning, Losing and Progression

- **Difficulty:** Easy, Normal and Hard set how fast fire spreads, how many incidents run at once and how many losses fail the shift.
- **Losing:** too many people lost or too many buildings destroyed.
- **Stars:** up to 4 per shift: nobody lost, no building lost, finished in time, shift ended. Endless mode pays stars for every 5 minutes really played (fast forward does not speed them up).
- **Big bar:** the lifetime total opens bays, vehicle models and towns.
- **Skill trees:** the same stars are also spent in three trees: **Incidents** (new calls), **Crew** (training) and **Decoration** (station styles, uniforms, flowers, dog, fireworks and more).
- **Saves:** three slots, each with its own station and career.

---

## 9. Platforms, Controls and Languages

- PC with mouse and keyboard, and tablets with touch. Every action has an on-screen button and nothing depends on hovering.
- Pause, slow motion and fast forward for planning and quiet times.
- German and English.
- A tutorial told as interviews with the crew, short how-to lessons and a practice shift.

---

## 10. How It Is Made

- Solo project, built with AI (Claude Code) working directly in the project files.
- Vehicles, buildings, plants and decoration come from Blender scripts in the repository.
- Fire, smoke, water and spray are own shaders and particles; the sound effects are recordings (CC0) and synthesis, built by `tools/sounds`.
- Headless test suites cover the simulation, station, traffic, incidents, touch controls, texts and tutorial.

---

## 11. Open Questions

- Balance of money, stars and difficulty; the balance bot is out of the default test run until this settles
- 2-player co-op: an idea from the first design, not started
- Remappable keys: not started
