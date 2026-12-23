# Changelog

All notable changes. Format: [Keep a Changelog](https://keepachangelog.com/). Versions follow
`application/config/version` in project.godot.

## [Unreleased]

### Playtest fixes (Dec 22)

- The escape pod is a real shelter: night predators neither attack you in the cabin nor walk in. Stalkers no
  longer leap through walls. Before, players were killed inside the pod and again as soon as they respawned.
- OpenGL no longer freezes for seconds at sunset, nightfall and dawn: one light plays both sun and moon, so
  materials aren't rebuilt. The first launch on OpenGL loads longer instead, and says so.
- A lost graphics device on a very old Vulkan driver switches straight to OpenGL. Safe graphics crashed there too.
- Glow lamps and beacons can stand on foundations.
- The build menu says "Needs builder" instead of "Ready" when you carry no builder tool.
- Plants hide under built floors and return when the floor is removed.
- Backpacks drop to the ground instead of hanging where you died, and storm dust stays out of sheltered rooms.
- The compass points at the wreck's fabricator while you are asked to scan it, F3 no longer covers the
  objective card, and long pause pages say "Scroll for more".
- The F6 cheat kit includes a builder tool, rope and plant fiber.
- Map names keep clear of markers and each other, with a line back to the place when they had to move.
- Holding a water pouch for the first time no longer freezes the game for over a second, and the loading
  screen keeps moving while the grass is prepared.
- Added `tools/stall_bench.tscn`, which finds freezes over a full day. `run_tests_parallel.sh` keeps each test's
  `user://` private on Windows too.

### Hands

- The last 14 items without a model have one: four suit modules and the damaged relay, the Blue Braid, the
  Heat-Shield Weave, the Tender Mantle, four kinds of seed, the Oxygen Candle and the Thermal Tonic. Every item
  in the game now has its own model in your hand.
- New first-person gloves: smooth fingers, an armoured back plate and a ribbed wrist that bends with the
  hand, replacing the ball joint that cut through the glove.
- Every item now sits in the hand properly. Tanks and bottles are gripped round the side, ore, food and
  boxes rest on the open palm, and each finger closes on the item's real shape. Before, 57 of 89 items sank
  into the glove.
- The flashlight no longer burns your gloves and tools white at night. They get a soft light of their own while it
  is on (`hands_sheet.tscn -- --night` shows it).
- Added `tools/fit_grips.tscn` (fits items to the hand), `tools/hands_sheet.tscn` (contact sheets of every
  item and motion), and the pose audit now checks the glove mesh itself.

### Stability update

- Tests that use a partly charged recon drone clean up its item, so later tests in the same run (as on CI) pass again.
- Direct-connection co-op no longer loses movement updates for seconds at a time when ping gets jittery (players, creatures and vehicles), and a driver is not yanked back after a short network stall.
- Landfall now notices when the graphics driver reset last time. The next launch turns on the new Safe
  graphics setting, a second reset switches to the OpenGL compatibility renderer, and the menu says so.
- Added adaptive resolution: the 3D resolution eases down while frames stay slow and returns after a
  quiet spell. Integrated graphics are capped at 60 fps, and every PC idles at 15 fps in the background.
- Integrated graphics are also recognised under the OpenGL renderer, which reports no adapter type.
- Fixed errors when a map ping replaced an earlier one, and a machine sound that could outlive its machine.
- Settings scroll instead of running off a 1280x720 screen, and menu messages have a readable strip.
- Creatures and lighting are prepared behind the loading screen, so the first stalker after dark no longer
  freezes the game while its shaders compile. Dev Mode now uses the loading screen too.
- Autosave runs every 90 seconds instead of every 3 minutes (a save takes a few milliseconds).
- Added `tools/soak_test.tscn`, a long-play leak and stall check.
- Added `tools/run_tests_parallel.sh`, the full suite split over several processes.

### Harvest update

- Added the Logistics Terminal (Automation blueprint, 6 W). It lists everything in crates on its power network or within 24 m, with search and a category filter. Take any amount, store one item, or file every matching backpack stack. It names the crates holding an item and outlines them in the world for 12 seconds.
- Added the Atmospheric Processor (Geothermal blueprint, 18 W) and reusable gas canisters. Argon is richest in the barrens, methane in the grove and vapour beside thermal vents. Dust storms double the intake. The build preview and the machine screen show the rate.
- Added five recipes that use the gases for more titanium, umbral alloy, polymer and battery acid, and a cheaper heat core. Each returns the empty canister.
- Added the Genetics Lab (Chemistry blueprint, 12 W). Study plant samples, then cross seeds for yield, growth, low thirst and hardiness, three levels each. The odds are on screen before you commit, and parents are never used up.
- Growbeds honour seed traits and return the same line at harvest. Bred seeds show a +N badge. Existing saves load unchanged.
### Bulkhead update

- Added triangular foundations, floors and ceilings, with angled walls, doorways, windows and railings that close the shapes they make. Two triangles fill one square tile, and rooms built from them hold air.
- Added deck railings and three interior partitions: a thin wall, a doorway and a half-height divider. They need a floor under them.
- Triangles and angled walls turn to fit their neighbours on their own. R still overrides the facing, and grid painting continues a row of half tiles.
- Added Angled and Interior tabs to the build menu, which now scrolls. Square ceilings have a lighter panelled underside, and doorways no longer have skirting across them.
- Opened up the crash wreck. A torn airlock leads to a corridor, a galley, crew quarters and suit stores sealed behind a dead hatch. Seat a power cell in the hatch or cut its latch with a mining drill.
- Added three wreck readouts to Discoveries and one-time finds in the wreck's lockers. The hatch, power cell and lockers are shared by everyone and saved.
### Outfitter update

- Added eight side-grades that trade one strength for another: Chipper Pick, Breaker Maul, Harvest Sickle, Wide-Band Scanner, Longsight Scanner, Rebreather Flask, Twin-Bottle Rig and Scute Harness. The host enforces yield, seam hardness, swing pace, scan reach and time, refill speed and bite damage.
- Item and recipe cards list what a side-grade gains in green and what it costs in red, computed from the item data.
- Added a tool locker beside the lost escape pod. Scanning it teaches the crew's tool patterns.
- Rebalanced the first expedition. Hull debris gives 4 scrap, Fiberleaf 4 fiber and loose stones 4 stone. Rope takes 2 fiber and the Builder 2 scrap and 1 rope. Reaching a powered room takes about 12 nodes instead of 30, and 6 pieces of debris instead of 16.
- Added four emergency supply cases, one each near the wreck, the signal, the grove and the lost pod. Each opens once and stays open for everyone. Existing worlds get them too.
- Added an expedition audit that walks the first hour on three seeds and fails when the gathering budget creeps up.
- Added the Expedition Kit, a carried case that unfolds into a field shelter with air, cover, a lamp, an eight-slot locker and a 10 W feed. One charge lasts about ten minutes, less when other machines draw on it.
- Packing the shelter returns the locker's contents and a spent kit, which recharges by hand from two oxygen canisters and a copper wire. It refuses when the backpack has no room and reopens if the packer leaves. Scanning the lost pod teaches the pattern.
- Field shelters appear on the compass and map, clear the grass beneath them, and keep their charge and locker through reload and late joins.
### Living sky update

- Every biome now has its own weather: drizzle and light shafts in the meadows, spore fog in the groves, dust
  gales in the badlands, static haze in the barrens, and heavy silty air in the crystal cave. Colour, fog,
  particles and sound ease in when the weather turns or you cross a border.
- Local weather has small effects: less sun for solar panels, more water for collectors in the rain, more wind
  for turbines in a gale, and hunters notice you from a shorter distance. The Weather Station forecasts it.
- Added an adaptive score with day, night, home, biome, danger and awe layers, and long stretches of silence.
  Scans, landmarks and data logs have short stingers. It follows the Music volume.
- Something enormous now walks past outside the rim every few days, at dusk, at dawn or in heavy weather. The
  ground shakes, animals stop to listen, and the scanner can read it from anywhere on the map.
- Weather changes no longer rebuild the sky's lighting map, which every dust storm step used to do.

### Motor Pool update

- Added the Pika, a one-seat scout and the first vehicle. Scan the wrecked runabout beside the lost aft section, then build it from the new Vehicles page. It cruises at 14 m/s and boosts to 19 (a sprint is 8.5 and tires you), climbs hills, slides back off cliffs and rolls about 1.5 km on a charge.
- Park within 8 m of powered machines to charge it, or swap in a power cell. It has six cargo slots, a headlight, first-person and chase views, and a readout with speed, range and hull. You still breathe from your own tank.
- Hunters hear it from further away. A bite knocks it about and hurts less, and after two knocks the hunter gives up for a while. Small animals are nudged aside.
- Added the Mule, a six-wheeled mobile base. Scan both survey crawler hulks (badlands ore field, barrens cave) and build it from late-game parts. It carries four, at 6.5 m/s.
- The Mule has a walk-in cabin with air and shelter, a bunk you can sleep and respawn in, 24 storage slots and a fabricator that uses them. Its roof makes solar power, and a parked Mule charges a Pika or runs a small camp.
- You can walk around in the Mule while it is parked. Everyone sits while it moves, and it waits for anyone still standing.
- Vehicles show on the compass and the survey chart. The chart can pin them or recall an empty one to its last dock, and the panel can lift a stuck one to clear ground.
- In co-op the driver steers without lag and the host checks every move, seat, joule and item. Vehicles, their cargo and charge are saved. Old saves load unchanged.

### Verdure update

- Crops in a growbed are real plants now: bulbstalk, fibre, lumen caps and spore shrooms each have their own
  sown, sprout, growing and ripe model that matches the wild plant, and lumen caps glow in the bed after dark.
- Remodelled the plants you harvest (fibre plant, water bulb, resin pod, mender frond, spore shroom, lumen caps).
- Remodelled the scattered flora: lantern trees, giant mushrooms, coral trees, tube colonies, lantern bushes, sea
  fans, wisp lilies, ribbon grass and barrens crystals, with gills, ribs and leaf veins. Flora costs fewer triangles.
- Ores read as seams in broken rock: iron, copper, titanium, magmatite, umbral, quartz, sulfur, lithium salt, cave
  crystals, Tender relics, stones and rocks. Distant ones switch to a simpler mesh.

### Foundry update

- Remodelled 28 machines and small base props that were still simple blocks: storage crate, fabricator, smelter,
  field cooker, solar panel, battery, growbeds, collectors, oxygenator, generators, pole, tether, beacon, lamps,
  signal array, extractor, sorter, assembler, labs, furnace, geothermal tap, bioreactor, charger and transfer link.
- Machine screens and lit strips dim when the machine has no power. The battery shows its charge as a filling column.
- Remodelled the pod locker, the pod workbench and the cargo crates at the crash site.
- Sizes, collision, controls, power links and saves are unchanged. New build menu pictures.
### Highlands update
- The planet now has mountains. The row of paper cones round the map is gone: beyond the edge stands an eroded
  range with ridgelines, gullies, saddles, foothills, a middle belt and high country fading into the haze. Each
  side takes after the biome that borders it: slate over the meadows, dark violet over the grove, banded rust
  over the badlands, pale jagged rock over the barrens. Every world turns the range its own way.
- New worlds (terrain version 5) have a natural foot of the mountains at the edge of the map: scree, a layered
  rock face with buttresses and gullies, and shoulders that lead into the range. It cannot be climbed.
- Worlds from before keep their exact ground. They get the same mountains and rock, and the needles at their
  edge are filled out to the eye where nobody can stand.
- Nobody can leave the map any more: the old edge could be climbed in places. An unseen barrier now stands on
  the very edge of every world, for thruster packs and stairs too.
- Daytime haze is a little deeper and thinner, so distant ground keeps its colour.

### Outrider update

- **Petrel recon drone**: launch it from your hand and look at a dangerous place before you walk there. It charts the ground
  and tags deposits, creatures and hazards for the whole crew on the map and compass. It cannot gather, fight, open or scan.
  Scan the downed survey drone at the badlands ore field for the blueprint.
- Your body stays where you left it. E brings you back at once and the drone follows on its own.
- Limited battery and link range, a lamp for the dark, and real dangers: vent heat, gales, static and low-flying encounters
  with the wildlife. A lost drone can always be recalled from the map.
- It charges in your pack beside a powered base, or takes a power cell (R).
### Undertow update

- Each of the three endings now leaves something to live with in the same world: new places on the map, new daily
  work or travel, and animals that behave differently. It is shared, saved, and there for anyone who joins later.
  Worlds that already chose an ending get theirs the next time they load.
- Two of the old places now answer once somebody has surveyed them: something small that night, more from the next
  morning on. Worlds where they were already surveyed catch up by themselves.
- Lantern grazers remember being hunted. After several kills every herd runs earlier and carries its light dark until a
  few quiet days have passed.
- Added two optional stories that nothing announces. Tracks and small signs lead to them, each can be finished alone, and
  each has a useful reward: a new suit module for every player, and materials with a stretch of map. Old worlds have
  them too.
- Seven notes and scan readouts say less, because the places they describe now show it: tracks, bedding, trenches, a strip
  of tape in a draught, and a line of lights in the ground. Objectives, hints and hazard warnings are unchanged.
- Added tomato seeds and tomatoes, a crop from home.

### Livery update
- Everything people built now shares one look: worn warm ceramic, neutral dark metal, orange safety marks and dark recessed displays. The old mint whites, navy frames, teal salvage and yellow tools are gone.
- Everything alien shares another: blue-black stone, bronze and fine teal seams. The artifact no longer pulses like a neon sign.
- The crash wreck is pale hull again instead of a black shape, also on its shaded side.
- Orange stays orange in shade on the Pika, the Mule, the drone and the wrecks.
- Displays and the glow lamp crystal keep their colour in direct sun.
- Stations such as the Research Terminal light their displays when they have power and go dark when they don't.
- The pod, vehicles and salvage no longer glow in patches at night.
- `docs/design/ART_LANGUAGE.md` describes both looks; the values live in `tools/blender/livery.py` and `game/environment/livery.gd`.
- Smoke and vapour darken with the night and have soft edges; they used to float about as pale grey balls.

### Hearth update

- Added a daily routine for lantern grazer families, with a shared nursery, drinking, grooming, evening greetings, sleep and a nearby grazing area.
- Added juvenile proportions, a smaller collider, amber coat and higher trill. The young can catch up on the route between home and the meadow.
- Added short reactions to movement, a flashlight beam and active equipment. Grazers come home during a storm warning. Drifters tuck their fins. Fleeing threats takes priority.
- Kept home, family position and age variant through reload and late joins. Updated the grazer and drifter PDA notes.

### Wildlight update

- Added living scans and an illustrated PDA page for eight species. Saved progress uses each player's existing scan record.
- Baked distinct vertex markings into seven models, added four regional palettes, adjusted membrane and shell materials and increased the glow on textured animals.
- Added ribbonwings with articulated wingbeats, gliding and luminous markings. Particle density controls their numbers.
- Added a two-light pool for nearby instruments, night tint on glazing and brighter luminous plant tissue.

### Relay update

- Added two buildable instruments with new portraits. The Base Console shows network demand, production, shelter, air, nearby storage and a linked Weather Station forecast. The mast samples outdoor hazards and rotates in the wind.
- Added four hull palettes, RGB pickers, three surface finishes and a factory reset. The host verifies ownership and range. Each structure retains its finish on reload and late join.
- Added drifting spores, falling ash and localized dust devils, and gave vent plumes a head start and a stronger crosswind.

### Haven update

- Added split sensor doors, interlocking airlock gates and safe closure checks. Kept the manual door and fixed the host animation being reset by its own state update.
- Added five Decor pieces, seven catalog portraits and a shared quilted sleeping cot model. Preserved existing cot interactions.
- Varied plant sway, grass silhouettes, seed heads, stem stiffness and distant colors using existing samples.
- Kept speculative item collection on the main thread with the dummy renderer to avoid a material initialization race. Graphical clients retain threaded loading.

### Homeward update

- Move owned freestanding machines and crates without rebuilding them. Preserve inventory, configuration and job progress. Recheck links, placement rules and extractor resources on relocation.
- Added Panoramic Wall and Glass Ceiling to Survival Basics, with catalog renders, collision, shelter and objective support. Daylight can reach growbeds through glass.
- Added personal effects, emergency stores, illuminated hatch markings and cable damage to the lifepod. Blended rock shelves, moss, ash, soil and silt with existing biome noise.

### Afterglow update

- Kept the world scene template alive to prevent orphaned sky textures. Added a three-load renderer audit.
- Rebuilt eight scan targets, exposed the bow liner, shaded nine mineral deposits and refreshed the build catalog.
- Linked six machine mechanisms to production progress and power interruptions.
- Added short full-refund undo for the last paid placement, fitted downhill supports, corner brackets, snap diamonds and a blocked-placement X.
- Added regression tests for solo and network undo, shared meshes, ore materials, foundation supports, ghost validity and machine cycles.

### Traverse update

- Reworked the survey chart to shade only changed survey pixels in short passes, with immediate coverage, scale, north, distance, bearing and quick pod pinning.
- Prioritized active hotbar requests without forcing synchronous loading. Kept a stable grip when a model arrives late. Added jump lag and landing movement with camera motion support.
- Reduced distant pose and idle AI work while preserving movement ticks and close encounters. Added a pose audit, cold equipment benchmark, chart timing and regression tests.

### Research update

- Replaced the research list with five groups, scan progress, illustrated results, costs and links to related blueprints.
- Added the animated Research Terminal, its building portrait and three optional specimen recipes.
- Throttled distant cosmetic updates independently of machine production. Added reachability, visual clock, research browser and study authorization tests.

### Reclaim update

- Protected the pod exit, recorder pickups and scan sites. Added an early recovery signal, a modeled pack and partial recovery.
- Added session recipe tracking, optional intermediate fabrication with cost preview, and queue timing and priority controls.
- Added a powered salvage press and a new building portrait. Expanded shutdown cleanup for cached meshes, shaders and rock hulls.

### Foundation update

- Added backup discovery and non-destructive restore, staged save checks and failure handling on exit.
- Added scan grace, recipe search, saved favorites, individual refunds and a full-backpack status.
- Limited repeat map work and added spatial lookups for ore, foundations and power links.
- Baked 12 simplified collision hulls and reduced terrain sampling work without changing the height data on the two comparison seeds.
- Added a factory storm benchmark and the development tracker.

### Salvage update

- Rebuilt the four starting scan targets with chipped coatings, exposed mechanisms, fractured solar cells and pulsing reader strips. Moved three obstructed targets and turned the front panels toward the escape pod.
- Added flexible wrist seals, woven glove surfaces and smoother clearance when looking down or moving into a wall.
- Added two powered Utility builds, the Ore Relay and Recovery Pod. The map can pin surveyed deposits found by a live relay.

### Survey update

- Start World shows a ship descending through the atmosphere as the world loads.
- Crafting uses tabbed recipe grids with links to ingredients and a return path.
- Construction features 36 model portraits and a selected piece inspector. Farm machines also have placement ghosts.
- The scanner restores the compass. Recovering the wreck blueprint unlocks a personal map that remembers explored terrain.

### The Last Crossing

- Added a complete solo route, radio records, an optional investigation and three lasting outcomes.
- Gave the suit a surface filter. Tanks matter in storms, spores, vents and thin air. Food and water last longer.
- Paused the world for solo map and log reading and the pause menu. Moved detailed prompts off the HUD.
- Added build categories, edge extension, grid painting, reverse rotation, alignment and live material counts.
- Shared opaque structure meshes and added panel details, creature surface relief and terrain grading.

### Crash site and field survey update

- New characters start with water and rations. Salvage two scrap and one plant fiber to print a scanner in the pod. Ten directives walk through gathering, blueprint recovery, toolmaking, construction and the first landmark.
- The damaged printer has a fractured panel and accepts hand recipes and basic tools. An intact fabricator adds precision recipes and prints basics in 75% of the time. Both draw from nearby storage. The crafting screen follows the active objective, shows affordable batch sizes and preserves the selection on unchanged inventory polls.
- Survey one, three and six landmarks to increase oxygen capacity, reduce hunger and thirst drain and increase oxygen capacity again. Existing logs count. Discoveries lists the rewards.
- Added a personal map pin, surveyed markers, terrain contours, a scan ring and a live gauge on the scanner. Improved ground detail, clouds, auroras and grass transitions. Oxygen estimates use local conditions.
- Hotbar items are prepared in the background and reused. Updated movement smoothing, buffered jumps, remote teleport handling, map generation, terrain sampling and piece queries. Added repeatable equip and outdoor benchmarks.

### Added
- **Heat gear, relic lore and sinks for the new raw materials**: a new equipment slot, **Layer**. The
  **Heat-Shield Weave** (fabricator: titanium plate x2, composite plate x2, heat core; Geothermal Power blueprint
  from the badlands survey probe) takes 60 % of vent heat; its upgrade, the **Tender Mantle** (weave + umbral alloy
  x2 + a Tender relic), takes 95 % and halves the barrens' extra oxygen drain. The HUD still says "Extreme heat"
  near vents, now with how much is shielded ("Extreme heat (60% shielded)"). Chem lab: **Thermal Tonic** (stalker
  gland, lumen caps, filtered water; halves heat damage for 2 minutes, stacks with the layer, saved) and **Oxygen
  Candle** (lithium salt + sulfur; +90 oxygen at once). **Tender relics are scannable** where they lie: each new
  relic gives the next of three short scanner readouts (PDA > Discoveries > Tender relics) and the first one
  unlocks the mantle. The relic is never needed for core survival.
- **Progression audit** (`tests/unit/progression/test_progression.gd`, walker in `tests/helpers/progression_sim.gd`): simulates a fresh player over the content graph (starter kit, default unlocks, gather by tool tier, creature/bonus drops, crafting by station, building, growbeds, collectors, scanning fragments) to a fixed point and fails with the exact missing link for any unreachable item, recipe, build piece, blueprint or resource node, plus items nothing uses. A second part builds real worlds (seeds 1234, 7, 424242) and checks every resource node kind and scan source is placed. Fixes it drove: composite plate is now a wind turbine cost, umbral alloy a signal array cost, lumen caps a grow light cost. Still open (pending in the test): stalker gland and tender relic have no use.
- **Other players now see you use tools**: the suit avatar swings the pickaxe overhead, slashes with the knife, holds the scanner / drill / build tool out forward while they work, and brings food to the helmet. The owner replicates two small fields on the player synchronizer (`use_anim`, `use_pulse`); receivers only animate when it fits the held item's profile (`avatar_anim` in `data/config/viewmodel.tres`), unknown kinds are dropped, late joiners start idle. Keyframes are exports on `AstronautModel` (`use_swings`, `use_holds`).
- **First-person hands that hold your tools**: you now see your own gloved hand and forearm (off-white suit glove, dark wrist bearing ring and a cuff band in your suit colour, which follows Settings > Suit colour) gripping whatever is selected, and a left hand joins on two-handed tools (pickaxe, mining drill). Fingers close round each handle. Each kind of item has its own animation: the **pickaxe** winds up overhead and comes down in a mining strike with a little impact recoil, and the hit now lands exactly when the pick does (about 0.3 s after the click; repeated mining chains swing to swing); the **knife** does a quick right-to-left slash (hit lands mid-slash); the **mining drill** is pushed forward and vibrates while you hold the button; the **scanner** is pushed forward and raised toward what you aim at with a gentle hum shake while scanning, and drops back on release; the **build tool** is held raised and forward, aiming, while you place pieces; **food, water and medkits** are brought up to the visor (eaten when they get there); anything else does a short hand-forward motion. All of them sway a little at rest, lag behind fast mouse turns, bob with your stride, drop and turn aside while sprinting and rise from below when you switch hotbar slots. The hands draw at their own FOV (independent of the FOV setting and the sprint FOV boost) and never poke into walls (BaseMaterial3D `fov_override` + `z_clip_scale`, no extra viewport). Model: `assets/models/player/fp_arms.glb` (2.5k triangles both arms, `tools/blender/fp_arms.py`); code `game/player/viewmodel*.gd`; item -> animation table and all poses/keyframes in `data/config/viewmodel.tres`. Local only; other players still see the suit avatar holding the item.
- **Raw resources by danger, thermal vents and thin air** (TECH_TREE.md "Danger ladder"): 11 new raw materials with pictures and held models (quartz, spore sac, lumen cap, sulfur, titanium ore, magmatite, lithium salt, umbral ore, chitin shard, stalker gland, tender relic) and 9 new resource nodes with Blender models: quartz outcrops (around the crash site, rich in the barrens), spore shrooms and lumen cap patches in the grove (the caps glow only after dark), sulfur crusts (badlands, rich at vents), titanium seams in badlands cliff and canyon walls, magmatite veins at vents, lithium salt crusts in the barrens, umbral veins deep inside the cave and a rare tender relic lying at some landmarks. Titanium, magmatite and umbral need the mining drill. Node rules gained biome weights, rarity, site groups and a steepness limit; new rules use their own RNG so older worlds keep every node where it was (new ones are added). **Thermal vent fields**: a few steaming vent fields deep in the badlands (seeded, clear of the pod, POIs and landmarks; scorched ground, glowing vent mouths, steam that follows the particle preset). Standing near a vent burns (host-side, "Extreme heat" on the HUD); `environment.get_vent_sites()` / `is_near_vent()` for geothermal machines. **Thin air**: outside breathable air in the barrens oxygen drains 1.6x faster ("Thin air" on the HUD). Wreck crawlers and spire mantises drop chitin shards, stalkers a stalker gland.
- **Water collector and growbeds (early semi-automation, no power)**: the Water Condenser is now a Grounded-style **Water Collector** (`water_condenser` id kept): a dish and glass tank that fill by themselves (rates in `data/config/farming.tres`: base per second, x1.6 grove, x0.5 badlands, x0.35 barrens, x2 at night) with a visible water level; press E to drink (thirst) or, when you are not thirsty, to bottle a water pouch. New **Filtered Collector** (bp_life_support): more water, bottles `filtered_water`. The Hydroponic Bed became a **Growbed** (`hydro_bed`, 1 plot) plus a **Large Growbed** (`growbed_large`, 4 plots): hold a seed (`bulbstalk_seed`, `fiber_sprout`, `lumen_spore`, `shroom_spore`), water (pouch, filtered water, water bulb) or `fertilizer` and press E to plant, water or fertilize; press E on ripe crops to harvest (crop + seed back). Crops grow through 4 visible stages (scaled-down flora models) only while the bed has water and light (open sky in daylight, or a powered **Grow Light** within 3.5 m); fertilizer doubles the speed for 10 minutes. Wild bulbstalks and fiberleaf now sometimes drop their seed (`ResourceNodeDef.bonus_drops`). Host-authoritative, replicated (late joiners included) and saved. Logic in `game/farming/`.
- **Hologram fabrication**: crafting at the fabricator or the pod workbench prints a small hologram of the item on the station's print bed. It builds up layer by layer over the craft time (rising cut-off shader with a glowing scanline at the cut, a faint fresnel ghost above it, cyan like the UI), turns solid at the end, pops and is delivered. Uses `assets/models/items/<id>.glb` (stood upright, scaled to the bed), else an icon card. The host announces each print (`CraftingService.prints`, signals `print_started/print_finished`) to every peer; late joiners get running prints in `on_peer_ready`. Delivery is unchanged (host-side, waits at the head of the queue if the backpack is full; there is no output tray). Queued crafts print one after another; hand crafting (no station) stays instant-queued. The crafting book shows a progress bar and queue count. Jobs now save their `station_entity`.
- **Base-building tech tier 2-3: processed materials, new machines, automation** (docs/design/TECH_TREE.md). 14 processed items with icons and held models (glass, silicon, titanium ingot/plate, biofuel, fertilizer, polymer, battery acid, composite plate, battery cell, power cell + depleted power cell, heat core, umbral alloy) and their recipes: the smelter now also makes glass and silicon from quartz, circuit boards need silicon instead of glow crystal (so automation stays meadow/badlands tier), the biomass generator burns biofuel. New machines with hard-surface models in the pod's style (`tools/blender/machines.py`), status lights, glow and moving parts that run while powered: **bioreactor** (biofuel, fertilizer), **chem lab** (polymer, battery acid), **arc furnace** (titanium, heat cores, umbral alloy; 80 W), **wind turbine** (more on high ground and in the barrens, swings with gusts, stronger in storms), **geothermal tap** (150 W steady; only placeable on a thermal vent via the environment's `is_near_vent`), **power cell charger** (stores surplus in the power cells in its slots and feeds the network from them; charged cells can be carried to another base), **assembler** (auto-crafts a chosen fabricator/hand recipe from its slots and nearby crates into a crate), **transfer link** (moves items from one machine or crate to another, pick ends and an optional item), **auto sorter** (sends items to nearby crates by item / category / "everything else"). The machine screen gets the recipe, link and filter pickers; settings are host-validated, replicated (late joiners) and saved. Four new blueprints from new scannables: Bio-Chemistry (lab modules in the grove), Metallurgy (arc furnace wreckage in the badlands), Geothermal Power (survey probe in the badlands), Logistics (assembler fragments in the cave). The build menu is grouped Structure / Storage / Power / Processing / Life support / Automation / Utility.
- **Spire mantis model from TRELLIS, and a disguise you can't tell apart**: the last scripted creature placeholder is replaced by the owner's generated model (`docs/concept/23_spire_mantis_reference.jpg`): a pale stone ambush predator with a horned head and faint red eye slits (baked glow map), a rock-plated abdomen, four spider legs and two serrated scythe forearms, cut into parts by `tools/blender/mantis_parts.py` (head, abdomen, shoulders + scythe forearms, hips + knees) and sized to its gameplay height (3.2 m). The legs are posed by two-bone IK, so the feet stay planted while it walks, crouches, rises and collapses. While hidden it now shows the **real badlands rock spire** (the same mesh and the environment's own rock spire material, at the size of the smallest real spires) instead of a slimmer look-alike, and the creature itself is not drawn. On ambush the spire bursts: a few rock chunks and a dust puff fall away while the mantis rises from its crouch, scythes up, into its strike; when it gives up it crouches, settles and the spire returns in a little dust. Visuals derive from the replicated anim on every peer; a late joiner who arrives mid-fight sees the creature without a burst. Dying, it drops onto its belly with its legs splayed and scythes limp.
- **Other players are now a real spacesuit, in their own colour**: the pink capsule astronaut is replaced by the owner's TRELLIS spacesuit (`docs/concept/26_suit_reference.jpg`; off-white suit, grey joints, tinted visor), rigged by `tools/blender/suit_rig.py` to a humanoid skeleton (hips, spine, chest, neck, head, shoulders, arms, hands, legs, feet; automatic weights, backpack pinned to the chest and helmet to the head; 7.2k triangles, 1.85 m). It walks (legs, knees, arm swing, hips drop so a foot stays on the ground), breathes when idle, tips its head and chest with your look pitch, and raises its right arm with held items in the right palm (same orientation as before). The orange bands are found by hue into a mask (`assets/models/player/suit_mask.png`) and recoloured live by `game/player/suit.gdshader` (texture shading and scuffs kept); the visor is darker and glossy. New setting **Suit colour** (orange, blue, green, red, yellow, purple, white), saved in your profile and sent to the host when you join or change it (validated against `SuitPalette`), replicated to everyone incl. late joiners; your compass/map marker and pings use it too.
- **The lost pod landmark is a real second escape pod**: the old lathed shell is replaced by a long-abandoned pod from the same ship (`assets/models/props/lost_pod.glb`, new `pod.py --only lost_pod` variant, ~19k triangles): the same ivory hull faded and stained, moss creeping up from the ground and over the roof, lichen crusts, the hatch door gone and the doorway gaping, the cabin stripped bare (two empty crash seats, no lights, console or supplies), every lamp dead; only the beacon on its mast still blinks. It lies pitched back and half buried, with grown-over soil mounds and a few weathered hull plates behind it (no fresh scorch or smoke). It now stands on a low mound and is placed away from hollows (`LandmarkSpec.max_surround_rise`), so terrain no longer hides it from a distance; still scannable.
- **Pod locker starter kit**: on a new world the pod locker holds 2 ration bars and a water pouch (`BuildConfig.pod_fixtures` `contents`). Stocked once by the host when it fits the pod, saved like any locker contents; not restocked on load or when players join.
- **Worn trails that grow where you actually walk** (`GroundWear`, `ground_wear_config.tres`): the host keeps a low-res wear map (2 m cells) and every metre a survivor walks on the ground wears it a tiny bit (sprinting more, jumping and standing still not at all; saturating). It is very slow: barely perceptible after ~90 passes over the same spot, a faint trail after ~250, an established path only after ~1000-1500 (many hours of use of a route). Unused trails slowly grow back. The terrain blends worn ground towards compacted soil with soft, ragged edges (no hard stripes); `environment.get_wear(x, z)` + signal `wear_changed(area)` let grass/flora thin out on worn cells. Host-authoritative: clients get the map compressed when joining and sparse updates of changed cells every few seconds; saved with the world (base64 of a zstd-compressed 16-bit image, under the `time` save key; older saves load with no wear).
- **The escape pod now looks crash-landed**: it lies rolled 9 degrees onto one side in a crater at the end of a long skid furrow it ploughed (new terrain version 3, so older saves keep their ground and an upright pod), with soil berms along the furrow, a crescent of bulldozed soil heaped against its low side, thrown clods and stones, scorched ground and puddles of glassy fused sand. The hull is clean ivory spacecraft paint with crisp panel lines, an orange band and original markings (an emblem roundel, a roll-pattern checker on the crown, hazard chevrons), and the crash on top: a charred black heat shield with a chunk broken off (it lies in the furrow, smoking thinly for the first two days), scorch streaks swept back from it, dents, a torn-open and a crumpled panel, a cracked porthole, a bent beacon mast, a snapped whip antenna, dangling cables, the parachute bay blown open (its lid lies nearby) with the risers running to a torn orange-and-white drogue chute draped over the furrow, and the hatch door slumped crookedly onto the dirt (still the way in). The tidy floodlight is gone: a knocked-over work lamp on the ground lights the hatch at night. Inside: a torn-down ceiling panel with sparking, occasionally flickering cables, a red emergency lamp over the hatch, a smashed console screen and supplies slid to the low side. Fixtures, spawn, pod air and collision follow the tilt.
- **Ground cover**: dense thin alien grass now grows around you instead of a flat green ground texture. Teal meadow grass, violet frilly fronds in the glow grove, sparse rusty tufts in the badlands and only a few pale wiry strands in the crystal barrens. Blades grow out of the ground colour (darker at the root, lighter toward the tip), come in natural patches, sway in gusting wind, bend away from your feet and shrink away smoothly at the edge of the grass radius. No grass on cliffs, rock formations, footpaths, the burnt crash site, inside the pod or under foundations (it comes back when a foundation is removed), and tips glow faintly at night in the grove. GPU-instanced in camera-following chunks with stable world placement (`GrassField`, `grass.gdshader`, `grass_config.tres`); graphics presets set `grass_density` / `grass_radius` / `grass_shadows` (Low: sparse, 16 m, no shadows; Medium: 28 m; High: 42 m with shadows). Client-side only.
- **Plants blend into the ground**: flora bases take on the ground colour under them and darken (fake contact shadow), plants lean a little with the slope plus a random tilt, vary in height, sink into the ground so tilted bases never float, and get grass tufts around them. Flora and grass sway in the same shared wind, which picks up in dust storms (`wind.gdshaderinc`, `FloraSpec` "Grounding" fields).
- **Pod directives, the first 15 minutes**: the escape pod's computer now walks a new survivor through the start in terse system text, never in the survivor's voice: step outside (O2 drains, cabin air refills it), scan the crashed fabricator, salvage scrap, stone and fibre, make a pickaxe at the pod workbench, harvest water from a bulbstalk, drink, then survey an unidentified signal with a 41-second period (the black monolith). One small line top-left on the HUD ("POD SYSTEMS // DIRECTIVE 2/7", the line typed in, a progress readout such as "SCRAP METAL 1/2" and a control hint), a green DIRECTIVE COMPLETE flash and a compass marker; nothing modal. The PDA has a fifth tab, **Directives**, with the done/current steps and a longer readout for each (later ones stay locked). Steps complete only from host-side game events (leaving the air, unlocks, items received, crafts, eating/drinking, logs), per player, replicated to the client and to late joiners, saved with the world; the signal survey is shared, so a teammate's survey counts for everyone. The guided objective card takes over once the chain is done. Steps are data: `data/directives/*.tres`. New setting **Show hints** (Settings) hides the directive line and the objective card; progress keeps tracking.
- **The escape pod is your first home**: a new modelled pod (`tools/blender/pod.py`, ~23k triangles): scorched, half-buried, with a heat shield, panel lines, rivets, vents, hazard stripes, portholes, a beacon mast, a floodlight and an open hatch with a boarding ramp. Inside (about 2.4 m across, room for two) are crash seats, a wall console with screens, a med/O2 station, lockers, a cargo net, cables and ceiling lights. Three fixtures work: the **pod locker** (20-slot storage), the **pod workbench** (hand recipes, also drawing from the locker) and the **pod bunk** (sleep / set your respawn point). The host fits them once per world (old saves get them on load); they cannot be built or taken apart. You now wake up inside the pod; the cabin lights, floodlight and a blinking beacon come on at night.
- **Crash-site wreckage remodelled** (`tools/blender/wreckage.py`): a torn hull section with exposed ribs, stringers and hanging cables, a burnt-out engine nacelle, a snapped wing fin, cargo crates, cable bundles and torn hull plates replace the procedural shapes, with matching collision.
- **Prop shader** (`game/environment/shaders/prop.gdshader`): roughness/metal per face, plus triplanar grime, scratches and scorch, for the pod and wreck models.
- **Landforms and rock formations**: new worlds get rolling hills, long ridges, terraced mesas with sheer cliff faces (and the odd long ramp up), flat-floored canyons with crossings, grove hummocks and jagged crystal outcrops, each biome with its own mix (badlands: mesas, canyons and hoodoos; meadows: soft hills; grove: hummocks; barrens: ridges and spikes). The ground stays calm around every POI and landmark and along the footpaths, so every POI stays reachable on foot. Steep faces render as layered rock with dark seams and weathering streaks instead of stretched grass. Rocks are scattered as real meshes with collision: boulder fields, outcrops, standing slabs, cliff dressing on steep faces, scree at their feet and rare stone arches (new Blender models from `tools/blender/rocks.py`), batched per cell and culled by distance; Low draws fewer scree rocks and no rock shadows. Worlds saved before this keep their old terrain (save schema 2, world info `terrain_version`); resource nodes are kept out of solid rocks.
- **Landmark surveys, the first playable story piece**: hold the scanner on any of the six landmarks (black monolith, stone ring, giant bones, crystal geysers, glowing pool, lost escape pod) to survey it. The host checks you are at the landmark, carry a scanner and actually held it for the scan time; you get a short, dry scanner readout that hints at the planet's mystery (`data/logs/survey_*.tres`, granted by `data/scannables/landmark_*.tres`). A toast announces each find, and the PDA has a fourth tab, **Discoveries**, listing what you have surveyed ("2 of 6 sites surveyed") with NEW markers and an unread count on the tab. Per player, replicated to clients and late joiners, saved with the world (read markers too; older saves load with every collected log marked read).
- **Render scale setting** (Settings > Render scale): draw the 3D world at 50-100 % of the window resolution and upscale it with FSR 1, for laptops and integrated graphics; menus and the HUD stay at full resolution. *Auto* follows the graphics preset (Low 75 %, Medium/High 100 %). Applied live and saved with the settings (`render_scale`).
- **Held item models**: every item now has a proper placeholder model in your hand instead of a few boxes, built in Blender by `tools/blender/held_items.py` (`assets/models/items/<id>.glb`, under 3k triangles each, baked AO, accent colour = the item's icon colour): a survival pick with a wrapped grip and glowing tier strip, a pistol-grip mining drill with a twisted bit and battery pack, a scanner with a live waveform screen and lens, the builder gun with a glowing canister and a hologram block, a serrated survival knife, plus tanks, medkit, bottles, bowls, rations, ores, ingots, wire spool, circuit board and the rest. Items without a model still get the old primitive shape.
- **Drifter model from TRELLIS**: the drifter is now the generated model (from the Gemini reference), cut into flippers, tail and a dozen tendril strands that each sway about their own root, with its veins glowing at night (`tools/blender/drifter_parts.py`). Textured creature models now follow the day/night glow and hit flash through their emission texture.
- **Lantern Grazer from a TRELLIS mesh**: the scripted placeholder is replaced by an image-to-3D model (`docs/concept/22_lantern_grazer_reference.jpg`), cut by `tools/blender/grazer_parts.py` into six legs, head, lure stalk and tail found from the mesh itself (feet clustering, throat line, the thin stalk above the skull), with overlap bands at the cuts so nothing gaps when they swing. The bulb glows from a baked emission map, dim by day and bright at night; the tail now wags.
- **Moss leviathan model**: the scripted placeholder is replaced by a generated (TRELLIS) mesh of the concept art, cut into animated parts by `tools/blender/leviathan_parts.py`: the legs bend at the knee as each foot swings forward, the head nods with its hanging tendrils, and the violet mushrooms and cyan veins on its back glow at night. The placeholder's legs bend at the knee too.
- **Burrow maw model**: the scripted placeholder is replaced by a TRELLIS mesh made from the concept art (`tools/blender/maw_parts.py`): a skinned ridged worm (body bones Seg0..3, Mouth, nine feelers) with a sand mound, under 6k triangles. Buried, its head curls mouth-up just under the sand so only the twitching feeler ring shows; the tell gapes the mouth and shakes the ground; the strike rises out of the mound and lunges the toothed mouth forward; afterwards it lingers half out, writhing. The throat and the feeler tips glow from a baked emission map (faintly by day, strongly at night).
- **PDA** (Tab): the inventory is now a three-tab PDA. **Backpack** shows a big card for the selected item (picture, what it is, how to use it, its numbers). **Crafting** is a crafting book: an index by section and a page per recipe with a big picture, ingredients as have/need tiles (click one you can make to turn to its page), where it's made and Craft / Craft x5. It lists only standard recipes and the ones your blueprints unlocked; locked ones are hidden and counted ("9 more recipes to discover"). **Databank** has an entry for every item you know about, with what it's made from and used in. Station crafting uses the same book, filtered to the station.
- **Item pictures**: a flat placeholder picture for all 33 items (`tools/icons/item_icons.py` -> `assets/icons/items/`), and a one-line `ItemDef.usage` ("Hold left click on rock...").
- **Hotbar caption**: switching to a slot shows the item's name and how to use it just above the hotbar for a couple of seconds.
- **New Wreck Crawler model** from an image-to-3D (TRELLIS) mesh of the concept art: a grey, scrap-plated crawler with orange heat vents that glow brighter at night (baked glow map). `tools/blender/crawler_parts.py` orients and scales it onto the ground, decimates it to ~5k triangles and cuts it into parts found from the mesh itself: four legs (hip and knee, with overlapping faces at every cut so nothing opens when they move) and the two front palps, which play the claw poses (raised while it stalks, striking down on a bite). The crawler animation now drives any number of legs (diagonal trot with four, tripod with six); the procedural placeholder still works without the model.

### Changed
- New tools (picked up, crafted or found) go to the hotbar first, moving a material stack out to the backpack if the hotbar is full; raw and refined materials now fill the backpack first so the hotbar stays free for tools (`InventoryService.server_give`, `Inventory.add(..., empty_order)`).
- **Visual polish: mesas, pod surroundings, meadow grass.** Badlands mesas on new worlds (terrain version 4) have flat plateau tops with a crisp rim and cliffs of even width per tier (shaped by distance from each tier's edge instead of by noise value, which left rounded domes and sheer one-cell steps that the 2 m terrain grid turned into stair-steps); worlds saved on version 3 or older keep their ground. The soil heaped against the crashed pod and the clods thrown round it are broken, flattish chunks of earth with fractured faces and varied dirt colours instead of smooth brown lumps (`pod.py` `chunk()`), with a few grey stones. The pod's ivory paint keeps reading off-white in shade (faint warm self-light on pale exterior paint and less sky reflection in `prop.gdshader`). Meadow grass looks fuller at your feet (thin patches fill in and blades widen a little within a few metres of the camera, blades bend away from you less) and its tips stay teal in full sun (deeper teal tip colour, lower blade specular); no extra blades, so the Low preset costs the same.
- **Low preset is much lighter on integrated graphics** (owner's Iris Plus): small decor now stops drawing at a distance that depends on its size and the preset (`DetailCulling`, new preset fields `detail_range_per_metre` / `detail_range_min` / `detail_range_max`): crash debris, cave crystals, scorch marks, scannable props, log pickups and creatures (a stalker vanishes at ~60 m on Low, a leviathan stays in view much further; off on High). Creatures past their draw distance also skip their per-frame bone posing. Resource nodes cast no shadows on Low (`node_shadows`), Low's sun shadow reach is 40 m (was 55) and Low grass a little sparser (0.28). Measured on Low at six typical spots: draw calls down from ~480-560 to under ~300 (3D under ~230 plus ~80 for the HUD), primitives down ~20-30 %. Medium only loses far-away small props and creatures.
- **No more pre-baked footpaths**: the sandy stripes from the crash site to the POIs are gone. The routes are still there invisibly (gentle ground, no solid rocks on them, slightly sparser small plants), but paths now only appear where players wear them in.
- **Smoother biome borders**: ground colour, flora mix, pebble/rock tints and ambience use soft biome blend weights (`get_biome_blend`: the gameplay biome map blurred over ~35 m and domain-warped), and the terrain shader breaks the band into interlocking noisy patches, so meadow, grove, badlands and barrens fade into each other instead of meeting along a line. Gameplay biomes (resources, creatures, landforms, the "Entering..." toast) are unchanged.

### Fixed
- Integrated graphics lost the GPU device again once night fell on High: there the moon no longer casts shadows, grass casts none, the sun/moon use at most 2 shadow splits and the pod work light casts no shadow (the flashlight keeps its shadow).
- Beacons take the owner's chosen suit colour (and follow colour changes, and late joiners) instead of a colour derived from their id.
- Escape pod: the shaded side of the ivory hull no longer reads grey (stronger shade lift and a wider pale-paint range in `prop.gdshader`; bare metal is unchanged).
- **Vent fields now show scorched ground**: the old transparent overlay mesh never showed in renders; the
  charring is now drawn by the terrain shader from a small scorch map built from the vent sites (lit and shadowed
  like the ground, moss speckles burnt off).
- **Lumen caps glow properly at night**: brighter, lit-through glow on lumen cap patches (per-node
  `model_shader_params` in `GatherConfig`), still a tint, not neon.
- Integrated graphics (Intel Iris Plus) lost the GPU device ("Vulkan device was lost", last pass SKY_PASS) on High: every preset there now uses the static sky (no per-frame radiance re-filtering), a 64 px radiance map, a volumetric fog grid capped at 48 and half-size SSAO.
- **Other players hold their items in their hand**: the third-person held model (same `assets/models/items/<id>.glb` as first person) now sits in the avatar's right glove with the arm raised, follows the walk swing, holds pickaxes and knives upright and is scaled up a little to read at a distance; before it floated in front of the chest. The astronaut's visor was buried inside the helmet and is now visible. NetTest covers the remote model swapping when a client changes hotbar slot.
- **HUD at 1280x720**: the pod directive card overlapped the compass and the stat bars touched the hotbar. The compass now narrows (to 420 px) on small windows, then the directive card and stat bars shrink to keep a gap; 1600x900 and up are unchanged.
- **Cliff faces no longer look like woven burlap up close** (Medium/High): the screen-space bump now resolves its gradient against the true face plane (the smooth vertex normal on steep heightfield cliffs made it ill-conditioned: woven moire, black flipped normals), caps the tilt, and fades the noise bump out on cliffs and at grazing angles; cliffs get their relief from an analytic slope of the rock layers instead, which needs no derivatives. Noise taps are reconstructed C2-smooth inside each texel (same tap count) so bilinear texel edges no longer show in the bump, and the weathering streaks run along each wall's own horizontal axis. Low preset unchanged (no bump there).
- **The escape pod reads as ivory paint, not silver metal**: warmer ivory hull paint with subtler panel variation and rough satin (`pod.py` roughness 0.72, fewer and lighter soot streaks; re-exported pod glbs incl. the lost pod); `prop.gdshader` gives pale exterior paint a roughness floor and lower specular, keeps bright scratches, streaks and micro mottling off it and lifts it a little more in shade. Bare-metal parts keep their metal.
- **World map no longer draws the old footpath route lines**, which stopped existing on the ground when the pre-baked footpaths were removed.
- **Creature deaths collapse instead of shrinking**: drifters, lantern grazers and spire mantises fall onto their side (floaters drop to the ground), lie still, and only sink away at the very end.
- **Night glow no longer looks neon**: flora/landmark emission is weaker, slightly richer in colour and fullest at silhouettes (lit from inside rather than painted on); night bloom and bloom spill lowered; stalker and leviathan night glow roughly halved.
- **High preset on integrated graphics**: SDFGI is switched off and shadow maps capped at 2048 on integrated GPUs (likely cause of a crash after about a minute on an Intel Iris laptop).
- **Stalker crouch sinks into the ground**: the body height now follows the feet (computed from the posed leg bones), and the crouch is a spider splay that lowers the body with the feet planted.
- **Smoother creature movement**: the host draws creatures between physics ticks (no 60 Hz stepping at other frame rates), and the stalker's walk cycle follows its measured ground speed (no foot skating) and fades in and out when it starts or stops.

### Added
- **Dev Mode button on the main menu** (editor and debug builds only): starts solo on the `dev` world with the playtest cheats (F6-F12) on, so no launch arguments are needed. `--cheats` still works.
- **Story beats work for 1-4 players with a silent protagonist** (`docs/story/STORY_BEATS.md`): the truth is now about a keeper who *chooses*, not a pair; rhythm monoliths and a ring of cradles replace pair-only set pieces; no Echo Relay workaround.
- **Real models for every creature** (`tools/blender/creatures_models.py` → `assets/models/creatures/`), split into separately animated parts: the **Drifter** is now a translucent pink-violet gas bladder with glowing organs, paddling flippers, a tail fluke and feeding tendrils that trail behind it when it swims; the **Wreck Crawler** a squat crab whose shell has fused with scrap plates and cable, with glowing orange heat vents, teal eye stalks, pincers that open while it stalks and snap when it bites, a tripod scuttle and a death on its back; the **Lantern Grazer** a round six-legged herbivore with big eyes and an anglerfish-like lure bulb; the **Spire Mantis** folds up into the very rock spire mesh of the badlands (dull eyes, stone-coloured scythes) and unfolds pale-edged scythes with burning eyes; the **Burrow Maw** a sand ring of glow-tipped feelers over a ridged worm with three rows of teeth and a glowing throat; the **Moss Leviathan** a mossy giant with a forest of glowing violet mushrooms, hanging moss, a drooping head with tendrils and pillar legs. 1.6k–3.7k triangles each (leviathan 8.5k) for integrated graphics; the procedural placeholders stay as a fallback, and any .glb that follows the part-name contract (see ARCHITECTURE) can replace a model.
- **Glimmer swarm motes** read at dusk and at night: soft additive glow dots kept between 3 and 22 pixels on screen (visible far away, no overdraw blow-up when the swarm is round your head), with per-mote tint, brightness and twinkle. Glowing creatures brighten through twilight instead of switching on at nightfall.
- **The planet's heartbeat.** Every 41 s of world time (`heartbeat_config.tres`) a soft ring of light leaves the meadow monolith and rolls across the world at 45 m/s: moss speckles, a faint ground sheen, the bioluminescent flora, resource node glow, the glow pool and the black-stone landmarks' teal seams flare as it passes (seams hardest, their lights swell). When it reaches you there is a deep synthesized lub-dub thump and a breath of dust lifts off the ground. Derived from the replicated world clock (`TimeService.get_world_seconds()`), so host and clients pulse together with no RPC. Other systems can use `environment.pulse_phase()`, `pulse_strength_at(pos)` and the `heartbeat(beat)` signal (fires on every peer, also headless).
- **Biome ambience**: a looping, synthesized bed per biome, crossfaded by the biome weights where you stand: a gentle breeze in the meadow, a soft spore/insect hum in the grove (louder at night), dry gusts and a hollow whistle in the badlands, sparse crystal chimes in the barrens (`ambience_config.tres`). The monolith and the ruin ring hum faintly when you are near, swelling with the heartbeat.
- The lost escape pod reads as a crash from further away: tipped further over, a 30 m scorched furrow with ploughed-up dirt and torn hull plates behind it, a thread of smoke and an antenna mast whose beacon bulb blinks with its light.
- **Scarier stalkers.** They creep in low at the edge of your light and work round behind you before they charge; the bite is now a short pounce you can sidestep. Pairs hunt together: one shows itself in front and fakes a charge while the other flanks. Shine your flashlight on one and it flinches, hisses and backs out of the beam (then tries from the other side; a committed pounce won't stop). Badly hurt, a stalker slinks off, heals out of sight and comes back. With no player around they hunt drifters and lantern grazers. New poses on the rigged model: low crouch, pounce leap, flinch (also when hit), idle head turns and sniffing, and a proper death collapse. Sounds: distant calls when they appear at nightfall, clicks while they stalk you, a shriek when they charge.
- **Four new creatures** (procedural placeholder bodies), each with its own sounds: **Lantern Grazer** (meadows: timid little six-legged grazers with a glowing bulb, in families of 3–4 that stay together and scatter from predators; saved with the world), **Spire Mantis** (badlands: looks like a pale rock spire — even its prompt says "Mine" — until you get within 5 m, then unfolds its scythes, strikes, chases you a little and goes back to being a rock), **Glimmer Swarm** (barrens and grove, dusk to dawn: a murmuration of glowing motes drawn to flashlights and glowing animals; a swarm around you drains your suit oxygen, swat it to scatter it, switch your light off and it loses interest), **Burrow Maw** (badlands and barrens: only a ring of feelers shows; it creeps underground toward anyone standing still, the ground rumbles, then a huge mouth erupts — keep moving), and the **Moss Leviathan** (glow grove: an enormous peaceful walker with a glowing fungus forest on its back; harmless unless you stand under its feet).
- Creatures spawn by biome and time window (`spawn.biomes`, `spawn.window`), in families (`params.group_min/max`), and react to each other: predators hunt prey, grazers flee predators, swarms gather round glowing creatures, mantises strike anything that wanders into their patch.
- **Landmarks** worth the walk, one per biome plus a stray: a colossal black **monolith** split by seams of teal light (meadow), a **ruin ring** of shattered black pillars around a glowing dais (barrens), the arched **ribcage of a titanic fossil** (badlands), a **crystal geyser field** with vapour plumes (barrens), a **glowing pool** with drifting motes of light (grove) and a **lost escape pod** nose-down in a furrow with its beacon still blinking. Placed from the seed in their biome (`environment.get_landmarks()`, `get_poi("monolith")` ...), solid, and existing worlds keep their POIs, biomes and resource nodes. Models from `tools/blender/landmarks.py`.
- **Resource node models** (`tools/blender/nodes.py` -> `assets/models/nodes/`): ore outcrops veined with rust iron or malachite copper crystals, violet glow crystals, stone piles, layered mossy rocks, fiber tufts, water bulbs, amber resin pods, glowing mender fronds and torn hull debris, 2-3 variants each (under 2.5k triangles), drawn with the flora shader so they glow at night. The procedural look stays as a fallback.
- Terrain detail: bump-mapped ground from the same noise (no extra textures), sedimentary strata on every slope, moss/soil breakup, pale dust and deeper cracks in the badlands, crystal glints in the barrens that twinkle as you move. Off on the Low preset (`terrain_detail`).
- Craggy mountain ridges around the world edge instead of a smooth bowl wall.
- Main menu key art: the crash-site painting (night version in the player's evening, 7 pm to 6 am) with a slow pan and zoom, drifting glowing spores and a dark fade behind the buttons. Falls back to the old starfield if the art is missing (`MenuBackground`, `assets/textures/menu/`).
- First real creature model: the **Stalker**, generated with TRELLIS from the concept art (9k triangles, painted texture) and rigged automatically by `tools/blender/stalker_rig.py`, which finds the six legs in the mesh and builds a skeleton. Procedural animation: tripod gait with knee lift, waving tail, head lunge when it bites, breathing; its cyan spines glow (much brighter at night). It stands taller now (`hover` 0.8).
- **Biomes**: Teal Meadows (around the crash), Glow Grove (violet moss, giant flora, magenta night glow), Rust Badlands (banded ochre ground and cracks, extra iron and copper) and Crystal Barrens (pale stone, glow crystals). Each has its own terrain colours, flora mix and resource spawns, and a toast tells you when you cross into one. Existing worlds keep all their resource nodes and gain the new biome ones.
- Blender flora and rocks (`tools/blender/flora.py` → `assets/models/flora/`): giant glowing mushrooms, coral trees, tube clusters, glow shrubs, rock spires, crystal clusters and boulders, each with 2–3 variants, ray-cast ambient occlusion baked into vertex colours and per-kind face budgets. They scatter by biome; mushrooms and spires have collision, and POI boulders use the new models.
- A glimmer swarm draining your oxygen now warns you on screen (at most every 6 s).
- The map labels the new landmarks, and the compass points to the lost pod's beacon.
- Laptops and other integrated GPUs start on the **Low** graphics preset until you pick one in Settings.
- Playtest cheats (with `--cheats`, host only): **F10** spawns each creature kind in turn in front of you, **F11** jumps to night, **F12** freezes/unfreezes creature AI.
- Concept art in `docs/concept/` (Gemini prompt pack + first 16 images).
- Objective step after the shelter: build a Sleeping Cot and press E on it (respawn point, skip the night). 18 steps now.
- **Relaxed** difficulty for new worlds (picker next to the seed): oxygen, hunger and thirst drain at half speed and creatures hit half as hard. Stored in the world info, shown in the world list and next to the HUD clock; the HUD oxygen seconds account for it.
- Dusk warning toast ~45 s before nightfall, and toasts at nightfall (what to do about predators) and dawn (`TimeService.dusk_warning`, `TimeConfig.dusk_warning_s`).
- Test: three players in one world (building, pings, deaths and leaving reach everyone).
- Sounds that existed but never played: menu buttons click, doors slide with a sound, the scanner hums while scanning, and powered machines (consumers and the biomass generator) hum nearby.
- **Controls** page (main menu and pause menu): every key and what it does, read from the live input map.
- The Fabricator crafts with materials from storage crates within 8 m (backpack first, then the nearest crates). Its panel counts them and says how many crates it uses (`CraftingService.request_station_stock`).
- Co-op: when a teammate dies everyone gets a toast with the reason and a pointer to their backpack on the compass (`SurvivalService.anyone_died`).
- Hunting: drifters drop **Drifter Meat** (edible raw, but poor). Two cuts in a Field Cooker make a **Drifter Roast** (+70 hunger, +20 health, well fed 4 min).
- Settings: **Invert mouse Y**.
- Machine panel opens with a line on what the machine does; machines without buffers (battery, pole, solar) no longer show empty Input/Output headings.
- Death screen button says where you will come back ("Respawn at your cot" / "at the pod").
- Respawn at your sleeping cot: press E on a cot (day or night) to make it your respawn point. You wake up on it after dying; if it has been removed you go back to the pod. Your cot shows as "Your cot" on the compass and map. Saved per player (`SurvivalService.request_set_respawn`, save key `spawn_cots`).
- "Backpack full" warning toast when gathered or crafted items don't fit and drop at your feet (`InventoryService.items_overflowed`, sent to the owning client).
- Death screen says what killed you (oxygen, thirst, hunger or a creature) with a tip on how to avoid it next time.
- Build menu: hover a card to see what the piece does. Every item and build piece now has a description (checked by a test).
- Window Wall build piece (Survival Basics: 2 scrap, 2 resin): snaps and stacks like a wall, just as solid, with a tinted resin-glass window (`StructurePiece.Kind.WINDOW_WALL`).
- Story: three new logs follow Chief Engineer Reyes's trail through the glow grove, the ore field and the crystal cave, rewarding exploration and pointing at the Signal Array (arc *Trail*).
- Shift-click **Craft** to queue up to 5 at once (as many as your backpack and the queue allow).
- Co-op pings: press **T** to mark where you're looking. Every player sees a beam in your suit colour, a "<name> ping" compass marker with distance, and a toast. Host-validated, rate limited, gone after 30 s (`PlayerService.request_ping`, new input action `ping`).
- Hitting rocks, ore, plants and debris throws a small burst of chips in the node's colour (`HitChips`).
- Movement feel: the view widens a little while sprinting and dips on hard landings (tunable in the player's *Feel* exports).
- Battery Bank (Power Systems blueprint: 3 plates, 3 wire, 2 resin): soaks up a network's spare power and supplies up to 40 W when the sun is down or dimmed by a storm (12 kJ, ~5 min at 40 W). Batteries stack (`BatteryMachine`, `PowerService._balance_batteries`).
- Objective waypoints: objectives can name a POI (`ObjectiveDef.poi/poi_label`); the compass shows it as a gold marker with distance ("Wreck", "Ore field", "Standing stones", "Crystal cave") and the map (M) rings it in gold.
- `--cheats` launch flag for playtesting (host only): F6 all blueprints + late-game kit, F7 next storm phase, F8 skip 6 hours, F9 refill stats (`DevCheats`).
- Act 1 ending: the alien alloy blueprint now also unlocks **Alien Alloy** (fabricator: 2 iron ingots + 2 glow crystals) and the **Signal Array** machine (4 alloy, 3 circuits, 4 wire, 4 plates). Keep it on 60 W for 90 s and it transmits: a teal beam goes up and every player, late joiners included, gets the *Signal Sent* log, which opens by itself. Two new objectives lead there (17 total). `DataLogDef.auto_open` for story beats.
- Sort button on the backpack (hotbar left as is) and storage screens: merges partial stacks and groups items by kind (`InventoryService.request_sort`, `Inventory.sort_range`).
- Dust storms: every 8-15 minutes a storm rolls in after a 30 s warning ("Dust storm incoming!"). For 2 minutes the fog turns thick and orange, wind-blown dust streaks past the camera (`StormDust`; fewer particles on the Low preset), a howling wind loop rises with it, and oxygen drains 1.75x faster outside breathable air, so bases, tethers and tanks matter. Solar panels drop to 35% in the dust (biomass generators keep running), and stalkers come out to hunt even by day (`CreatureService.is_hunting_time`). Host-driven, replicated to clients and late joiners (`TimeService.storm`, `StormCycle`); tunables in `time_config.tres` (Weather group).
- Storage: "Take all" and "Deposit matching" buttons in the container screen (deposit skips the hotbar and only moves items the crate already holds); server-validated `request_transfer_all`.
- Wreck Crawlers: squat rust-brown scavengers (up to 2) nest at the aft section and attack anyone within ~24 m of their nest, day or night, but won't chase further. They drop scrap and copper wire. New `guardian` creature behaviour (stalker combat, any hour, leashed to home via `params.leash`).
- Field Cooker (Life Support blueprint, powered): cooks Hearty Stew (2 bio-paste + water bulb) and Frond Broth (filtered water + 2 fiber). Cooked meals restore more and make you **Well fed** (hunger/thirst drain at half rate for 5 / 2 minutes, shown on the HUD, saved).
- Thruster Pack (suit slot): scan the manoeuvring thruster by the aft section's engines, craft at the fabricator (3 metal plate, 2 copper wire, 1 O2 canister). Hold Space in the air to fly up; it drains stamina like sprinting and climbs at most 5 m/s. Other players see blue flames under your tanks.
- World map (M): hill-shaded terrain baked from the seed, footpaths, named POIs, your structures, beacons, backpacks and players in their suit colours; wheel to zoom, drag to pan.
- Guided objectives: a top-left HUD card shows the next step ("Craft a Pickaxe…", "Craft a Builder…", "Build an O2 Tether…", … "Follow the red distress signal…"), 15 steps in `data/config/objectives.tres`. Progress is derived from replicated state (inventory, unlocks, placed pieces, logs), so it needs no saving and skipping ahead just moves it on.
- Compass labels no longer overlap (second label row).
- Aft section wreck: a second crash site ~200 m north (seeded, older worlds keep their layout) with a pilot's log, 2 life-support condensers and a survey drill rig to scan. Unlocks **Life Support** (Water Condenser: filtered water from air; Hydroponic Bed: bio-paste; both need power) and **Mining Drill** (iron + circuit board at the fabricator: tier-2 pickaxe that hits twice per swing). New log for scanning the condensers. Machines with a fixed `MachineDef.item_id` reuse the extractor behaviour. A red distress beam over the wreck is visible from the crash site and the compass shows a "Distress signal" marker; its leaking life support keeps a 7 m air pocket so the trip is a round trip.
- Glow Lamp (1 glow crystal + 1 scrap): lights a 9 m circle that night predators won't enter or attack into (`World.is_lit` / `is_safe_from_creatures`).
- Sleeping Cot: at night, when every living player is in a cot, the night is skipped to dawn (server-validated; HUD shows "Sleeping 1/2").
- Feel: HUD stamina bar (shows while sprinting/recovering); procedural held-tool models (pickaxe, knife, scanner, builder, consumables) with a swing on use; other players are now chunky astronauts with walk animation, helmet that follows their look, O2 backpack and a suit colour per player.
- HUD compass: cardinal points plus markers for the escape pod, teammates (in their suit colour), beacons and death backpacks, with distances.
- Beacon build piece: a tall light beam in your suit colour, shown on everyone's compass.
- Editor: `addons/landfall_editor` fills in the GUT panel's test folders on a fresh PC; tests bind to 127.0.0.1 (no firewall prompt) and skip building visuals (`Session.visuals_enabled`), so in-editor runs are fast.
- Oxygen tethers (Astroneer-style): cheap `o2_tether` build piece (1 scrap, 1 fiber, unlocked from the start). Chain them out from the pod or a base; each linked tether lights up, draws a cable and keeps you breathing within 6 m. Base oxygen raised from 45 s to 60 s.
- Integration: gameplay sounds via `WorldAudio` (footsteps, gather hits, pickups, crafting, building, scans, hurt, low-O2 beep); replicated flashlight (F); drop key (G); bot playthrough test (client gathers → crafts → scans → builds → powers an extractor→smelter→storage chain → host saves, restarts, client rejoins, all asserted); `tools/capture_gameplay.tscn` UI screenshots.
- Steam integration (untested on real Steam): `Platform` init/identity/launch-arg join, `SteamTransport` (lobbies, relay peer, invites, lobby browser), lobby codes; fake-Steam unit tests.
- Player & survival: SurvivalService (O2/hunger/thirst/health sim, death backpacks, respawn, saves), player stamina/crouch/head bob/footsteps/remote smoothing/held-item visuals.
- Inventory & gathering: equip/unequip, drop/pickup entities, split, quick-move, container reach checks, overflow drops; seeded resource node placement (~320 nodes) with procedural visuals, tool/tier rules, respawn and saves.
- Power & automation: machine scenes (8), PowerService networks with link visuals, solar/biomass generators, extractor, smelter, storage, oxygenator, auto-transfer logistics, replicated machine status.
- Creatures: drifter (passive grazer) and stalker (night predator) with server AI, replicated movement, melee combat + loot, population director, procedural visuals, persistence, tests.
- Project foundation on Godot 4.7.2: Session/World architecture, Offline/ENet transports, data-driven
  content (26 items, 15 recipes, 7 blueprints, 6 scannables, 14 build pieces, 10 resource nodes, 4 logs),
  versioned atomic JSON saves with backups, basic first-person player, procedural terrain, day/night clock.
- Crafting queue, scanner + scannable props (crash site, artifact), per-player unlocks status for research UI, data log pickups and saved collection (agent C).
- Building (D): snap-grid piece scenes (foundation, floor, wall, door wall, ramp, roof), BuildService placement/deconstruct/refund, ghost placement mode, enclosed-hut air/shelter, replicated doors, save/load, tests.
- World/environment (F): chunked LOD terrain with a stylized 3-ground shader, procedural alien flora (MultiMesh, bioluminescent at night), boulders, Meridian wreck, escape pod, cave grotto and artifact stone ring, alien sky with sun + two moons + stars, Low/Medium/High graphics presets (SDFGI on High, ADR 0008), synthesized SFX/ambient set with `Sfx` helper and `AudioDirector`, TimeService config resource and reliable join sync.
- GUT test suite with in-process host/client multiplayer harness; CI with headless tests and Windows export.
- Docs: AGENTS, README, CONTRIBUTING, GDD, ARCHITECTURE, ROADMAP, STORY, PLAYTEST, ADRs 0001–0007.
- UI/UX: shared dark-navy/teal theme, animated main menu (solo/host/join via Steam or direct IP, world select/new/delete, settings), HUD (stat bars, hotbar, prompts, clock, scan bar, toasts, damage vignette, death screen, F3 overlay) and modal screens (inventory + equipment + hand crafting, station crafting, build menu, research, logs, container, machine panel, pause) with generated item icons.

### Changed
- **Graphics presets for integrated GPUs** (owner's laptop: Intel Iris Plus). Low: FSR 1 at 75 % render scale instead of FSR 2 (FSR 2 added a motion-vector pass with ~40 % more draw calls), 2 shadow cascades at 55 m, no flora shadows, no SSAO/glow/volumetric fog/SDFGI, coarse mesh LODs sooner, shorter terrain LOD, a static sky with a 32 px radiance map. Medium: 2 shadow cascades, half-resolution low-quality SSAO, a smaller volumetric fog grid, static sky (64 px). High is unchanged apart from LODs. The Blender flora, landmark and resource node models now get automatic mesh LODs: about 5x fewer triangles drawn in the grove on Medium (1.52 M -> 0.25 M) and 6x on Low (0.75 M -> 0.12 M).
- The sky only re-filters its reflection cubemap when the time of day moves a preset-dependent step; the twinkling stars (which forced a re-filter every frame) are High-only.
- Resource nodes stop drawing at a per-placement distance scaled by the preset (`gathering.tres` *Draw distance*), and small plants no longer cast shadows. Smoke at the crash site follows the particle preset.
- Build menu: sections Structure / Utility / Power / Machines in that order (beacon, lamp, tether and cot moved to Utility; solar, biomass, battery and pole to Power), 4 cards per row and a taller list; pieces you can't afford yet have a plain (not highlighted) Build button.

### Fixed
- Lantern grazer families no longer spill out of the meadow: herd followers now respect the spawn biomes (and shelters) like their leader.
- Salmon-pink pebbles: the small scatter stones are neutral stone now, tinted per biome (rust in the badlands, violet in the grove, pale in the barrens).
- The glow pool's water disc faced down, and its glow never followed the night (it was never registered); it faces up and brightens at night and with the heartbeat.
- Moire stripes on far slopes (most visible on Low, without TAA): the terrain's strata bands fade out where they get thinner than a pixel.
- **Rust Badlands rendered purple around the ore field.** The terrain colours always matched the biome map; the map itself gave the ground there to the meadow, because the crash site's "always meadow" core reaches 70-126 m and the ore field can be under 100 m away, so both cores overlapped and the meadow (with its bias) won, painting the meadow's violet upland soil. Now the nearer home owns an overlapping core: the ground within 45 m of the ore field is badlands on every tested seed, and the crash site stays meadow. (Biome-limited resource nodes in older worlds may sit in slightly different spots; ids are unchanged.)
- Washed-out pink haze by day: thinner volumetric fog that no longer paints the sky, fog with aerial perspective (distance takes the sky colour) and sun scatter, sky-tinted ambient light, AgX contrast and a little saturation; warmer dusk, and a darker night where the bioluminescence pops. All tunables in `sky_config.tres`.
- Distant terrain no longer shows a lighting seam where the detailed and low-detail chunks meet (every LOD uses full-resolution normals), and slopes use per-biome rock instead of ochre everywhere.
- Thin winding black lines across valleys in the morning and evening: they were the terrain's chunk skirts casting shadow through slopes that faced away from the sun. Terrain now casts double-sided shadows, so hills and the rim throw real shadows instead.
- Deconstructing a storage crate or machine no longer destroys what is inside: the contents go to the player who took it down (overflow drops at their feet), or spill as pickups if no one did.
- Tests no longer leak ~320 objects at exit (the signal array test chained a property off a loaded temporary).
- The Field of view slider in Settings now actually changes the camera (it was saved but never applied). New *Camera motion* toggle turns off head bob, the sprint FOV kick and the landing dip.
- Fullscreen is restored on the next launch (it was saved but the game always opened windowed).
- Creatures were silent: stalkers and wreck crawlers now growl when they charge, every creature makes a hit sound, drifters chirp now and then. The thruster pack has a looping roar (new synthesized `thruster_loop`).
- Two local instances no longer share a name: the default name is the OS account name (USER on Linux/macOS) plus the profile, e.g. "Charlie (p2)".
- First-person pickaxe/knife are held upright instead of pointing into the camera.
