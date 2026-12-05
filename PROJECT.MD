# Backdraft Protocol: Design Document

**Engine:** Godot
**Status:** Playable prototype
**Origin:** Pivot from the original first-person 3D firefighting tactics concept to an isometric real-time firefighting command game, to reduce asset needs and overall effort while keeping the core idea: *different fires need different solutions.*

---

## 1. Vision

A real-time isometric firefighting command game. The player runs a fire station: its vehicles and crews answer alarms across a living city district. Each fire type has its own rules, and picking the wrong agent makes things worse (for example, water on an oil fire spreads it). The player has to identify what they are facing, then send the right vehicles and set their crews to the right agent, while saving victims and buildings.

**Goals**
- A fun game to learn with and to play with friends who love the theme
- Reading the situation and choosing the right solution is the core skill
- Much cheaper in assets and effort than the original first-person 3D concept

---

## 2. Core Loop

1. A level starts with an **initial fire** already burning on a city block.
2. The player **scouts** to learn what kind of fire it is (fire types are hidden until scouted).
3. The player **dispatches the station's vehicles** (fire engines, troop carriers) from their bays and sends them home again when the job is done.
4. **New outbreaks and flare-ups** keep happening, forcing re-scouting and re-prioritizing.
5. The player **rescues victims** and **protects buildings** until the fires are out.
6. The mission **ends with a score**. The **money earned** carries over and grows the **fire station** (new bays, new vehicles).

---

## 3. Fire Types

Fire type is **hidden until scouted**. The first playable version has **3 types**; more are added later as unlockable content.

| Fire type | Wrong answer | Right answer (working draft) |
|---|---|---|
| Normal (wood, paper) | none, forgiving | Water cannon |
| Oil / grease | Water makes it worse and spreads it | Foam |
| Electrical | Water makes it worse | CO₂ / dry powder |

**Possible later types** (not committed): gas leak, smoke/flashover, structural weakening.

---

## 4. Player Tools

### The fire station
The station starts with **2 bays** (a fire engine and a troop carrier) and grows to 5. New bays and vehicles are bought with money earned on missions: between missions in the station screen (instant), or during a mission (a bay takes time to build and grows out of its construction site). Every vehicle has its **own bay**: it waits there behind a roller door, drives out forwards, and backs in when it comes home.

### Vehicles and crews
- **Fire engine:** deck gun and onboard tank. Crews belong to the vehicle: a hose crew that lays the supply line and an attack crew on a hand line (planned). The player picks the agent: water, foam or CO₂ (planned; for now it matches the fire on its own).
- **Troop carrier:** one crew that does what the job needs: rescue or extinguishing (rescue today).
- **Ambulances** belong to the hospital and come on their own once a victim is out.

### Scouting
A thermal camera or inspector reveals the fire type of a tile or building. Scouting costs time and/or money, so it is a real decision.

### Economy
- Money is earned by putting out fires and getting victims out. It carries over between missions and pays for the station's growth.

### Pacing and control
- **Real-time**, with **slow-motion and pause for planning**.

---

## 5. Map and Fire Simulation

- **Map:** one level is a **square 50 x 50 tile district of city blocks** (22 apartment blocks, 63 houses). It has a **fire station** (2 bays plus 3 plots to grow into; every vehicle starts there) and a **hospital** (where the ambulances start); neither burns, and only ambulances use the hospital lot.
- **Fire simulation:** a **coarse tile grid**, where **each tile holds one fire state**.
- **Spread:** depends **only on materials and fire type**. No wind.
- **Water supply:** before they can spray, hose crews and engines go to a water source within 8 tiles of hose from their spot, couple up, and lay the line back to their spot as they return (walked around buildings and burning tiles). Sources: hydrants on roads, ponds in yards, a parked and hooked-up engine, or a tap on another crew's charged line. Each source feeds a limited number of lines. Moving or losing a source cuts the crews behind it until they reconnect.
- **Streams:** crews and engines pour a continuous stream on one burning tile until it is out, instead of firing bursts.
- **Fire look:** burning building tiles show flames on the roof and, once well alight, out of their exterior walls.
- **Look:** low-poly 3D models with a **fixed isometric camera**.

---

## 6. Victims

- Some victims are **mobile**: they move on their own toward exits, and fire can cut them off.
- Some victims are **trapped**: they need a rescue crew to get them out.
- Rescue crews carry victims out on a stretcher to a safe kerbside road tile. The **hospital** then sends an **ambulance** (EMS) from one of its two bays, which picks the victim up; only then do they count as saved. The ambulance then drives back to the hospital.

---

## 7. Win, Lose and Progression

- **Fail condition:** the mission fails if **too many victims are lost** or **too many buildings are destroyed**.
- **Progression:** a **score** per mission, and the **fire station** grows with the money earned (bays, vehicles).
- Gear unlocks and other progression ideas from the original concept are dropped for now.

---

## 8. Co-op

- **Solo first.**
- **2-player co-op added later.**

---

## 9. Carried Over From the Original Concept (to confirm)

These came from the first design and were not explicitly changed in the pivot. They are assumed to still apply unless revised.

- Built in **Godot**, Windows only, mid-range PC and up
- **Keyboard and mouse** only
- Built solo, using **AI** (Claude Code or similar) working directly in the project files
- 3D art from AI generation or asset packs; audio (sounds and music) AI-generated
- Short missions of about 5 to 10 minutes
- Tone: cinematic and action-oriented, serious with room for light humor
- Accessibility from the start: remappable keys, subtitles for callouts and radio
- Selectable difficulty levels

---

## 10. First Deliverable: Prototype

**Scope:** one small city block, 3 fire types, core loop only.

**Suggested build order**
1. Isometric camera, tile grid and a placeholder block of buildings
2. Fire states per tile and spread rules by material and fire type
3. Agents and their effects on each fire type (including the "wrong agent makes it worse" behavior)
4. Vehicles, crews and dispatching from the fire station
5. Scouting and hidden fire types
6. Victims (mobile and trapped) and rescue
7. Economy, win/fail conditions and score

**Out of scope for the prototype:** co-op, campaign and unlock structure, additional fire types, polished art and audio.

---

## 11. Open Questions

- Exact vehicle roster, stats and costs
- Economy balance: how money is earned and how fast
- Scouting cost: time, money, or both
- How handcrafted versus procedurally generated city blocks work (the original concept planned a mix)
- Whether the original audio, accessibility and difficulty ideas carry over unchanged