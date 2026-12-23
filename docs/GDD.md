# Landfall — Game Design Document

## Pitch
First-person co-op survival on an alien planet. Two survivors of the colony ship *Meridian* wake in an
escape pod next to the wreck. The planet pulled the ship down. Scavenge, survive the toxic atmosphere and
the things that hunt at night, scan wreckage and alien life to learn how to build, set up power and
automation, and find out what is calling from beneath the surface.

## Pillars
1. **Co-op first.** Everything is better with two: one mines while the other guards; shared base; you
   can recover your friend's backpack. Nothing requires a second player.
2. **Curiosity is progression.** Blueprints come from scanning things in the world (Subnautica/Grounded),
   not from XP. Exploring is how you get stronger.
3. **Tactile production.** Gather → process → print, with machines you can see working (Astroneer).
   Automation chains keep running while you explore.
4. **Beautiful, uneasy alien world.** Bold palette, glowing flora at night, fog and light do the work.
   Day is for building, night is for surviving.

## Core loop
Explore → gather → craft tools/consumables → scan to unlock → build base → power + automate → survive
(O2, hunger, thirst, health, night predator) → save → continue together next session.

## Systems
| System | Summary |
|---|---|
| Survival stats | Health 100, Oxygen (60 s base, + tank capacity), Hunger and Thirst (100, drain over ~20/15 min). O2 refills inside the escape pod, inside an enclosed base, or near a powered Oxygenator, or near an **oxygen tether** chained back to the pod or a base (Astroneer-style). 0 O2/hunger/thirst → health damage. A **Relaxed** world option halves O2/hunger/thirst drain and creature damage. Death drops a **backpack** with your inventory at the death spot; respawn at the pod, or beside the sleeping cot you last used (E on a cot sets it). |
| Gathering | Resource nodes: flora (hands/knife), rocks/ore (pickaxe), crash debris (hands). Hits to break, drops, respawn timers. |
| Inventory | 32 slots (8 hotbar), stacks, equipment (O2 tank slot), containers. |
| Crafting | Hand crafting (basics) and the Fabricator (parts, tanks), which also pulls materials from storage crates within 8 m. Smelter (machine) refines ore. |
| Scanning | Scanner tool: hold on a Scannable to analyze. Fragments need N distinct scans. Unlocks blueprints and can grant story logs. |
| Building | Snap grid (4 m) foundations, floors, walls, door walls, ramps, roofs; free-placed machines/crates. Ghost preview, rotate, deconstruct for full refund. An enclosed space (floor below + roof above) is a pressurized shelter. |
| Power | Generators (solar by day, biomass burning fiber/resin) and consumers auto-link within range; power poles extend range. Network satisfied if production ≥ consumption. |
| Automation | Auto-Extractor (near an ore vein) → Smelter → Storage Crate, auto-transfer to linked neighbours. Runs server-side while the world is running. |
| Creatures | Passive grazer (day, flees, drops fiber/resin and meat; roast 2 meat in a Field Cooker for a filling, healing Drifter Roast), night predator (hunts players at night, avoids lit/enclosed bases, can be fought off with knife/pickaxe). |
| Day/night | 20 min day. Night: darker, fog, bioluminescence, predator spawns. |
| Story | Data logs at the crash site; scan the artifact for the next hook. All story content is data. |

## Progression / unlock tree (vertical slice)

```mermaid
flowchart LR
    Start([Water and rations]) --> Gather[Salvage scrap and plant fiber]
    Gather --> SB[Damaged fabricator<br/>Scanner, pickaxe and builder<br/>All hand recipes]
    SB --> F{{Scan crashed fabricator}} --> FAB[Full fabricator<br/>Basics and precision parts]
    SB --> T{{Scan 2 tank fragments}} --> O2[Oxygen Storage<br/>O2 tank, canister]
    SB --> M{{Scan Mender Frond}} --> MED[Field Medicine<br/>medkit]
    FAB --> P{{Scan solar array wreck}} --> PWR[Power Systems<br/>solar, biomass gen, pole, oxygenator, battery]
    FAB --> X{{Scan 2 extractor fragments}} --> AUT[Automation<br/>auto-extractor, smelter, wire, circuits]
    AUT --> A{{Scan alien artifact}} --> ALLOY[Alien Alloy<br/>alloy, high-capacity tank, Signal Array] --> SIG([Power the Signal Array 90 s: Act 1 ending])
    PWR --> LS{{Aft wreck: scan 2 condensers}} --> LIFE[Life Support<br/>water condenser, hydroponic bed, field cooker]
    AUT --> D{{Aft wreck: scan survey drill}} --> DRILL[Mining Drill<br/>2x mining speed]
    O2 --> TH{{Aft wreck: scan engine thruster}} --> THR[Thrusters<br/>thruster pack]
```

## Tiers
- **Tier 1 — Crash site:** hand tools, scrap, plant materials, basic base, fabricator, O2 tank.
- **Tier 2 — Settlement:** power, oxygenator, extractor → smelter → storage chain, copper/iron.
- **Tier 3 — Signal:** alien alloy, crystal tech, the Signal Array (Act 1 ending: 60 W for 90 s, then
  every player gets the *Signal Sent* log), the aft section expedition (~200 m:
  plan tethers/tanks) for life support (powered water + food) and the mining drill; future: second biome, vehicles, deeper logistics.

## Content (slice)
33 items, 21 recipes, 10 blueprints, 9 scannables, 24 build pieces (13 machines), 10 resource node types,
3 creatures, 10 data logs. All in `data/`.

## Multiplayer
Host-authoritative listen server, 2 players (designed for up to 4). Join via Steam invite or lobby code;
Direct IP for LAN/dev. Each player's inventory, position, stats and unlocks persist in the host's save,
keyed by Steam ID.
