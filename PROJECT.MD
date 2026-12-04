# Backdraft Protocol: Design Document (Tower Defense Edition)

**Engine:** Godot
**Status:** Design aligned, prototype not started
**Origin:** Pivot from the original first-person 3D firefighting tactics concept to an isometric tower defense game, to reduce asset needs and overall effort while keeping the core idea: *different fires need different solutions.*

---

## 1. Vision

A real-time isometric tower defense game where the "enemies" are fires. Each fire type has its own rules, and picking the wrong tool makes things worse (for example, water on an oil fire spreads it). The player has to identify what they are facing, then respond with the right combination of fixed towers and dispatched units, while saving victims and buildings across a city block.

**Goals**
- A fun game to learn with and to play with friends who love the theme
- Reading the situation and choosing the right solution is the core skill
- Much cheaper in assets and effort than the original first-person 3D concept

---

## 2. Core Loop

1. A level starts with an **initial fire** already burning on a city block.
2. The player **scouts** to learn what kind of fire it is (fire types are hidden until scouted).
3. The player spends **money earned during the mission** on **fixed towers** and **mobile units** (fire trucks, crews) matched to the fire type.
4. **New outbreaks and flare-ups** keep happening, forcing re-scouting and re-prioritizing.
5. The player **rescues victims** and **protects buildings** until the fires are out.
6. The mission **ends with a score**, which unlocks further missions.

---

## 3. Fire Types

Fire type is **hidden until scouted**. The first playable version has **3 types**; more are added later as unlockable content.

| Fire type | Wrong answer | Right answer (working draft) |
|---|---|---|
| Normal (wood, paper) | none, forgiving | Water cannon |
| Oil / grease | Water makes it worse and spreads it | Foam-type tower or unit |
| Electrical | Water makes it worse | CO₂ / dry powder tower or unit |

The specific tower and unit assignments are a working draft and will be tuned during prototyping.

**Possible later types** (not committed): gas leak, smoke/flashover, structural weakening.

---

## 4. Player Tools

### Fixed towers
Placed on the grid, each effective against specific fire types.

### Mobile units
Fire trucks and crews that the player dispatches to where they are needed. Everything the player buys (hose crews, engines, rescue crews) starts in the **fire station** near the centre of the map and drives or walks out to the spot it was placed on.

### Scouting
A thermal camera or inspector reveals the fire type of a tile or building. Scouting costs time and/or money, so it is a real decision.

### Economy
- **Money earned during the mission** limits what can be built and dispatched.

### Pacing and control
- **Real-time**, with **slow-motion for placing and planning**.

---

## 5. Map and Fire Simulation

- **Map:** one level is a **square 50 x 50 tile district of city blocks** (22 apartment blocks, 63 houses). It has a **fire station** (where every player unit starts) and a **hospital** (where the ambulances start); neither burns, and only ambulances use the hospital lot.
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
- **Progression:** a **score** per mission, plus **mission unlocks**.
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
3. Fixed towers and their effects on each fire type (including the "wrong tool makes it worse" behavior)
4. Mobile units and dispatching
5. Scouting and hidden fire types
6. Victims (mobile and trapped) and rescue
7. Economy, win/fail conditions and score

**Out of scope for the prototype:** co-op, campaign and unlock structure, additional fire types, polished art and audio.

---

## 11. Open Questions

- Exact tower and unit roster, stats and costs
- Economy balance: how money is earned and how fast
- Scouting cost: time, money, or both
- How handcrafted versus procedurally generated city blocks work (the original concept planned a mix)
- Whether the original audio, accessibility and difficulty ideas carry over unchanged