# Landfall / Development backlog

**Refit · 21 December 2026** | 78 delivered · 2 in progress

Reupload this tracker with the latest project. Keep the task numbers stable. Check a box when the change ships, record any remaining verification, and update this file in the project with each release.

**Design goals** — Keep every campaign route playable solo. Preserve forgiving oxygen in clear air and progression from damaged pod printer to player-built fabricator. Favor discovery, physical interactions and optional guidance. Measure frame times before and after costly changes.

**Next pass** — Continue 11 and 16 on physical hardware. Append each release to Landfall-Fieldbook.html with matching captures whenever possible. Continue through Industry, Homestead, Expedition, Living Planet, Meridian and Final Polish.

## 01–10 • Reliability and solo play

- [x] 01 Report save failures accurately. Keep the pause menu open after a failed save or exit attempt.
- [x] 02 Find worlds with a missing primary save and surviving backups.
- [x] 03 Verify temporary writes, check backup rotation errors and replace the primary without explicitly deleting it first.
- [x] 04 Offer dated backup recovery in world selection. Restore to a separate world.
- [x] 05 Allow a brief break in aim during a scan without losing progress.
- [x] 06 Explain why a craft is waiting at 100% when the backpack is full.
- [x] 07 Cancel individual queued crafts and refund materials safely.
- [x] 08 Check every first-person item for clipping while sprinting, jumping, consuming, mining and looking down. The audit covers 89 items across 15,219 poses, including the glove mesh; gloves, wrists and grips were rebuilt and reviewed in contact sheets at FOV 60 and 110.
- [x] 09 Prevent direct placement across the pod hatch, recorders and story scan props. Keep testing indirect paths around large bases.
- [x] 10 Make death backpack recovery easier before navigation unlocks.

## 11–20 • Frame time and scale

- [ ] 11 Profile first-use equipment stalls on a real GPU, including shader compilation. **In progress** — Cold selection now requests the asset without blocking on scene load. Run the equip benchmark with --cold on a real GPU and include frames after the swap. Dec 23: measured on the owner's Iris Plus (OpenGL). The first water pouch took 1.39 s; `ShaderWarmup` now draws sample held items and `stall_bench` finds nothing over 100 ms. Vulkan is still unmeasured, it loses the device there.
- [x] 12 Index minerals by location so each Ore Relay checks nearby deposits.
- [x] 13 Redraw paused solo maps on changes and limit live marker updates.
- [x] 14 Use nearby foundations for placement height and snapping.
- [x] 15 Limit power network pair checks to neighboring areas. Retain exact distance and link rules.
- [ ] 16 Spread expensive world generation over more frames and track the longest loading stall. **In progress** — Reused 12 baked rock collision hulls, indexed terrain paths and simplified biome lookups. Check actual rendered loading stalls next. Dec 23: a world loads in 13.2 s on the owner's laptop. The longest hang (3.9 s) was the grass mask, which now reports progress.
- [x] 17 Lower animation and simulation cost for distant creatures.
- [x] 18 Reduce processing on distant machines and animated decorations without losing production. Machine effects use a separate cosmetic clock with distance bands at 26 and 55 m. Profile on a physical GPU.
- [x] 19 Investigate and resolve the two texture warnings on Compatibility shutdown. The scene template now survives the first render. Three consecutive solo loads finished at 20,269,313 texture bytes each. Repeat with tools/world_reload_audit.tscn on hardware.
- [x] 20 Build a repeatable stress test with a large factory, wildlife and severe weather.

## 21–30 • Crafting and progression

- [x] 21 Show a visual technology tree linking scans, machines and discoveries.
- [x] 22 Pin a recipe for the session and track missing backpack materials on the HUD.
- [x] 23 Search known recipes and save favorites across sessions.
- [x] 24 Offer automatic intermediate crafting with a total cost preview using known recipes available at the current station.
- [x] 25 Expand the crafting queue with individual controls. The Queue menu lists remaining times and lets you cancel or promote a waiting job.
- [x] 26 Animate internal machine mechanisms as each output is produced.
- [x] 27 Let players salvage, repair or dismantle damaged equipment.
- [x] 28 Give rare resources several worthwhile uses.
- [x] 29 Add equipment variants with meaningful tradeoffs. Delivered: eight side-grades with gains and costs on the item card. Feel needs a playtest.
- [x] 30 Rebalance the first expedition around discovery and reduce repeated material gathering. Delivered: raw units 68 to about 46 and nodes 29 to 13 up to the first powered base, pinned by a test. Confirm by playing.

## 31–40 • Homestead

- [x] 31 Add a short full-refund undo window for construction.
- [x] 32 Move machines while preserving contents and configuration.
- [x] 33 Extend foundation legs to uneven terrain.
- [x] 34 Highlight snap points and show clearer placement guides.
- [x] 35 Add triangular foundations, angled walls, rails and interior partitions. Delivered: 11 pieces that snap by quarter cell. The game has no load-bearing system; a piece stays when its support is removed.
- [x] 36 Add panoramic windows and glass ceilings.
- [x] 37 Expand doors with sliding variants, airlocks and proximity sensors.
- [x] 38 Support custom base colors and finishes.
- [x] 39 Add furniture, shelves, beds, posters, plants and display cases.
- [x] 40 Build a central terminal for base power, atmosphere, production and storage.

## 41–50 • Industry and expeditions

- [x] 41 Salvage Recycler — recover iron ore from scrap and dismantle spare equipment with a powered press.
- [x] 42 Research Terminal — analyze samples and browse technology. Three optional studies unlock alternate recipes.
- [x] 43 Recon Drone — remotely survey hazardous terrain. Delivered: the Petrel, flown from its own view; charts and tags, never gathers, fights or scans. Remaining: real-GPU and two-PC play, listen to the sounds, balance.
- [x] 44 Weather Station — forecast storms and local atmospheric hazards.
- [x] 45 Survey Rover — carry cargo and travel long distances. Two vehicles: the Pika scout (one seat, fast) and the Mule crawler (mobile base, walk-in cabin while parked). Remaining: real-GPU and two-PC play, listen to the sounds.
- [x] 46 Logistics Terminal — search and retrieve connected storage. Delivered: search, take, store and locate across connected crates. Verify with a long-running large base.
- [x] 47 Equipment Modification Bench — customize suits, tools and scanners.
- [x] 48 Atmospheric Processor — collect gases for advanced materials. Delivered: argon, methane and vent vapour in reusable canisters, five optional recipes. Rates need a play balance pass.
- [x] 49 Genetics Lab — study plants and breed improved crops. Delivered: four seed traits, crossing with visible odds, growbeds honour them. Odds need a play balance pass.
- [x] 50 Portable Expedition Kit — temporary shelter, storage and emergency power. Delivered: a ten-minute field shelter with air, light, locker and 10 W that packs up.

## 51–60 • Art and environment

- [x] 51 Rebuild the aft condenser, thruster, drill, lab, furnace, geothermal probe, assembler and alien artifact.
- [x] 52 Add torn hull plating, exposed interiors, insulation, wiring and scorch marks to the main crash.
- [x] 53 Dress the escape pod with damage, personal items and emergency equipment.
- [x] 54 Give minerals distinctive surfaces, crystal formations and fractures.
- [x] 55 Blend sand, soil, moss, stone and volcanic terrain more naturally.
- [x] 56 Vary vegetation growth, wind response and distant detail.
- [x] 57 Add drifting spores, dust devils, steam and ash where appropriate.
- [x] 58 Improve nighttime lighting from machines, windows, flora and fauna.
- [x] 59 Give each biome distinct weather and visual identity. Delivered: drizzle, spore fog, dust gale, static haze and cave air, with effects on power, water and hunters. Check the cost on a real GPU.
- [x] 60 Unify human technology around worn ceramic, dark metal, orange safety markings and recessed displays. Define separate alien materials. Delivered: one shared palette each for human and alien things (`docs/design/ART_LANGUAGE.md`). Remaining: unpowered machines facing away from the moon are still dark at night.

## 61–70 • Living planet

- [x] 61 Layer species-specific markings, scales, membranes and regional skins.
- [x] 62 Animate grazing, sleeping, drinking, grooming and social behavior.
- [x] 63 Improve predator stalking, hunting, distraction and retreat.
- [x] 64 Add small ambient wildlife.
- [x] 65 Introduce nests, migration and territories.
- [x] 66 Make wildlife react to storms, machines, light and movement.
- [x] 67 Create juvenile and adult variants.
- [x] 68 Turn biological scans into an illustrated field guide.
- [x] 69 Introduce a rare giant creature first seen on the horizon. Delivered: the Cradleback walks past beyond the rim from day 2, can be scanned, and never enters the map.
- [x] 70 Make species interact independently of the player.

## 71–80 • Animation, sound and story

- [x] 71 Animate gathering, opening containers and operating terminals.
- [x] 72 Improve hand weight, momentum, finger positions and transitions.
- [x] 73 Vary footsteps by metal, sand, stone, vegetation and interiors.
- [x] 74 Give machines recognizable startup, running, shutdown and fault sounds.
- [x] 75 Add adaptive music for exploration, danger and story discoveries. Delivered: layered score with silences and three stingers. Nobody has listened to it yet: judge levels and mood by ear.
- [x] 76 Replace explanatory text with environmental clues. Delivered: Seven notes shortened; the places show it instead. Remaining: a hand playthrough.
- [x] 77 Build connected spacecraft interiors and crew quarters. Delivered: airlock, corridor, galley, crew quarters and sealed suit stores with two ways to open them. Check the look and cost on a real GPU.
- [x] 78 Add optional mysteries and side stories with worthwhile rewards. Delivered: Two optional side stories with no markers. Remaining: a hand playthrough.
- [x] 79 Let discoveries change the environment and wildlife over time. Delivered: Two places and the herds change for good. Remaining: a hand playthrough.
- [x] 80 Give each of the three endings distinct playable consequences. Delivered: Each ending leaves its own lasting place and routine. Remaining: a hand playthrough.

## Progression reference

| Stage | Main unlocks |
|---|---|
| Stranded | Damaged printer, scanner, basic tools |
| Salvager | Wreck scanning, navigation, full fabricator |
| Settler | Electricity, storage, farming |
| Engineer | Processing, transport, automation |
| Explorer | Vehicles, specialized suits, drones |
| Researcher | Alien technology, advanced fabrication |
| The Crossing | Endgame machinery and permanent decisions |

## Refit playtest

Find a Damaged Relay in hull debris, or use the bench to rebuild one with two metal plates and resin. Scan the broken solar array to unlock Power Systems. Build a Modification Bench from two metal plates, two scrap and a copper wire. Supply 8 W and compare Salvage, Upgrade and Reset. Check a power outage and try stripping a relay with one free slot and no existing material stacks.

Restore the relay with a copper wire. Equip Reserve to add 25 oxygen alongside your tank. Move it back into your backpack before upgrading. Prism shortens scans by 35%. Torque lets a mining drill finish a six-point titanium seam in two hits. Gill cancels 85% of the extra drain in thin air. Keep spares to swap without losing materials. Reset recovers the Reserve module and consumes the specialty parts.

Load a copy of an older world and check existing equipment. The fourth slot should start empty. Save with a module equipped and load again. Balance and visual review on Windows are still pending. The project keeps its 4.7.2 pin. Final automated checks used a disposable copy with Godot 4.8.

## Touch playtest

Select an empty slot and harvest a fiber plant. Try again holding the scanner. Open a storage crate, then approach a fabricator with a two-handed drill. Check the index finger at full extension and watch the support hand return. Switch slots during a reach and check for a stray left hand. Look straight down and repeat. The reach is a camera-space gesture, so its fingertips can miss the world prop. An open UI can cover some of the animation.

Stand near a powered, empty smelter. Add a recipe, fill the output and clear it. Disconnect its power mid-batch, then restore it. Compare the smelter to the oxygenator, biomass generator and weather station. A fault sounds once on transition. Approach an already-running factory and check that its motors fade into hearing without replaying a row of startup sounds.

## Echo playtest

Use the same pace in the grove, badlands and barrens. Compare an open foundation with a sealed room. Listen for the ring disappearing indoors. Terrain samples follow the local biome. Remote players use biome and shelter for their audible steps.

At night, watch a grazer or drifter near a stalker. Stay still with your light off about 15 m from the hunter. Nearby prey can pull its attention away. Watch for a second animal startling beyond its own detection range. Step into shelter after a charge starts. After two misses the stalker should pull back, pause and then resume hunting. Verify that the high calls remain comfortable in a large herd with headphones.

## Hearth playtest

Find a newly spawned family of lantern grazers in the meadow. Leave the flashlight off and stay about 10 m away. Watch the smaller amber animal and its adults at sunrise. Look for the empty nest at midday and follow the family back at dusk. Listen for the higher answering trill and look for dimmer lures at night. A storm warning should bring the herd back early. Test a running machine and a flashlight beam as separate disturbances. Compare these short reactions with the flight response to sprinting or predators.

Save while the family is away, reload and verify the same nest. Join a host after a herd spawns and compare the juvenile and nest location. Earlier saves keep old animals on their original behavior until a new group spawns. Test routes near new structures on steep terrain. A blocked herd pauses before retrying.

## Wildlight playtest

Craft a scanner and approach a grazer. Hold primary use with the animal under the crosshair. In the PDA, open Field guide and look for the first portrait. Try a second member of the same species, a drifter at 10 m, and a moving animal briefly lost behind cover. Reload and check the guide. Each player keeps a separate collection.

Compare grazer coats across meadow and grove. At night check the illuminated wings and the light from powered equipment through a panorama wall. Disconnect the grid. The console still lights up while the oxygenator goes dark. Watch the grass for ribbonwings during a clear spell. These small flyers are decorative and have no guide slot.

## Relay playtest

Scan the broken solar array and build a Base Console. Check an idle grid, add generation and connect a machine. Store items in two crates near the console and a third beyond 24 m. Compare the totals with the first two crates. Apply a custom finish, move a wall, reload, then restore the factory finish. A second player should see the paint but can only paint their own pieces.

After scanning two extractor fragments, put a Weather Station on the same grid. It needs 3 W. Check the forecast at the mast, disconnect power and check the console again. Walk through a grove, the badlands and a vent field. Check for drifting spores, ash, rotating dust and steam. Test the particle settings and inspect a sheltered room.

## Haven playtest

Unlock Automation by scanning two extractor fragments. Approach a sensor door and step away. Test manual closure from outside the threshold. Place two airlock gates on opposite edges of a single floor tile. Walk inside and use the far gate. The other panel should close first. Try the five Decor pieces in daylight and the cot at night. Check grass movement at close range and at the transition to sparse ground cover.

## Homeward playtest

Move a loaded crate with Shift+X, rotate it, cancel once, then confirm. Reload and check its cargo. Move a working smelter out of power range and back. An automatic extractor restarts if its ore type changes. Build a glass ceiling over a growbed and compare daylight, night and opaque cover. Check the cabin photo, spare bottles, hatch markers and the panel above the printer. Compare a hillside and a biome edge with Afterglow.

## Afterglow playtest

Build across a slope and try a wall on either edge. Check the corner brackets, socket diamonds, invalid X and downhill feet. With the builder held, press Ctrl+Z within 12 seconds of placing a piece. Check the full refund and ordinary dismantle cost separately. Interrupt a batch, watch the mechanism hold and restore power. Inspect the main bow interior, late fragments and mineral seams in daylight and after dark.

## Verification still needed

Play through an existing world and a fresh world on Windows. Exercise recovery using a duplicate save. Compare cold and warm equipment switches and large-base performance using Forward+. In the stress test, check the first map opening separately from redraws. Traverse shades revealed terrain in short slices and computes chart coverage immediately. Check near-complete charts, first open and rapid pan on Windows. Headless tests cannot establish GPU speed or durability through a real power cut.
