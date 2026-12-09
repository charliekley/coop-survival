# Changelog

All notable changes. Format: [Keep a Changelog](https://keepachangelog.com/). Versions follow
`application/config/version` in project.godot.

## [Unreleased]

### Added
- **Landmarks** worth the walk, one per biome plus a stray: a colossal black **monolith** split by seams of teal light (meadow), a **ruin ring** of shattered black pillars around a glowing dais (barrens), the arched **ribcage of a titanic fossil** (badlands), a **crystal geyser field** with vapour plumes (barrens), a **glowing pool** with drifting motes of light (grove) and a **lost escape pod** nose-down in a furrow with its beacon still blinking. Placed from the seed in their biome (`environment.get_landmarks()`, `get_poi("monolith")` ...), solid, and existing worlds keep their POIs, biomes and resource nodes. Models from `tools/blender/landmarks.py`.
- **Resource node models** (`tools/blender/nodes.py` -> `assets/models/nodes/`): ore outcrops veined with rust iron or malachite copper crystals, violet glow crystals, stone piles, layered mossy rocks, fiber tufts, water bulbs, amber resin pods, glowing mender fronds and torn hull debris, 2-3 variants each (under 2.5k triangles), drawn with the flora shader so they glow at night. The procedural look stays as a fallback.
- Terrain detail: bump-mapped ground from the same noise (no extra textures), sedimentary strata on every slope, moss/soil breakup, pale dust and deeper cracks in the badlands, crystal glints in the barrens that twinkle as you move. Off on the Low preset (`terrain_detail`).
- Craggy mountain ridges around the world edge instead of a smooth bowl wall.
- Main menu key art: the crash-site painting (night version in the player's evening, 7 pm to 6 am) with a slow pan and zoom, drifting glowing spores and a dark fade behind the buttons. Falls back to the old starfield if the art is missing (`MenuBackground`, `assets/textures/menu/`).
- First real creature model: the **Stalker**, generated with TRELLIS from the concept art (9k triangles, painted texture) and rigged automatically by `tools/blender/stalker_rig.py`, which finds the six legs in the mesh and builds a skeleton. Procedural animation: tripod gait with knee lift, waving tail, head lunge when it bites, breathing; its cyan spines glow (much brighter at night). It stands taller now (`hover` 0.8).
- **Biomes**: Teal Meadows (around the crash), Glow Grove (violet moss, giant flora, magenta night glow), Rust Badlands (banded ochre ground and cracks, extra iron and copper) and Crystal Barrens (pale stone, glow crystals). Each has its own terrain colours, flora mix and resource spawns, and a toast tells you when you cross into one. Existing worlds keep all their resource nodes and gain the new biome ones.
- Blender flora and rocks (`tools/blender/flora.py` → `assets/models/flora/`): giant glowing mushrooms, coral trees, tube clusters, glow shrubs, rock spires, crystal clusters and boulders, each with 2–3 variants, ray-cast ambient occlusion baked into vertex colours and per-kind face budgets. They scatter by biome; mushrooms and spires have collision, and POI boulders use the new models.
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
- Build menu: sections Structure / Utility / Power / Machines in that order (beacon, lamp, tether and cot moved to Utility; solar, biomass, battery and pole to Power), 4 cards per row and a taller list; pieces you can't afford yet have a plain (not highlighted) Build button.

### Fixed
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
