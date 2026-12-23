# Roadmap (shared task board)

Claim a task by adding `(@you)` after it in your first commit. Tick it when merged.
Agent letters refer to the ownership table in `AGENTS.md`.

## Refit update

- [x] 27 Salvage, rebuild, strip and repair a damaged suit relay.
- [x] 28 Give rare finds new uses in modules for scanning, drilling and thin air.
- [x] 47 Add an 8 W Modification Bench and a swappable Module slot.

## Touch update

- [x] 71 First-person reaches for harvesting, pickups, storage and terminals.
- [x] 72 Equip grip, wrist inertia and independent pointing finger.
- [x] 74 Four machine sound families and a shared fault cue.

## Echo update

- [x] 63 Commit to a pursuit, let close prey distract a stalking hunter and disengage after repeated misses.
- [x] 70 Relay predator sightings between nearby drifters and grazers.
- [x] 73 Alternate footfalls for five materials and spaces.

## Hearth update

- [x] 62 Drinking, grooming, sleeping, grazing and greeting poses.
- [x] 65 Woven nurseries, spaced home territories and daily migration to pasture.
- [x] 66 Grazer and drifter responses to storm warnings, machines, light and movement.
- [x] 67 Juvenile and adult variants for lantern grazer families.
- [x] Delivered in Echo.

## Wildlight update

- [x] 58 Instrument lights, glazing, animal glow and luminous foliage.
- [x] 61 Seven marked models, textured shells and membranes, regional color variants.
- [x] 64 Small ambient ribbonwings in meadows and groves.
- [x] 68 Living scans and an illustrated guide to eight species.
- [x] Delivered in Hearth.

## Relay update

- [x] 38 Custom hull colors, running lights and roughness.
- [x] 40 Base Console with storage, production, grid and atmosphere.
- [x] 44 Weather Station with hazard sampling and storm forecast.
- [x] 57 Spore drift, ash, dust devils and vent steam.
- [x] Delivered in Wildlight.

## Harvest update

- [x] 46 Logistics Terminal: search, take, store and locate across connected crates.
- [x] 48 Atmospheric Processor with argon, methane and vent vapour canisters.
- [x] 49 Genetics Lab, four seed traits and growbeds that honour them.

## Haven update

- [x] 37 Sensor doors, two-panel slides and interlocked gates.
- [x] 39 Decorative desk, shelf, quartz display, plant, sunset print and cot refresh.
- [x] 56 Ground-cover variation and distance-dependent wind response.
- [x] Delivered in Relay.

## Homeward update

- [x] 32 Move machines and storage in place with inventory, power recalculation and late-join synchronization.
- [x] 36 Panoramic walls and glass ceilings with daylight for crops.
- [x] 53 and 55 Cabin details and blended terrain.
- [ ] Next, expand doors and furniture, then vary vegetation and distant detail.

## Afterglow update

- [x] 19 Fixed the Compatibility sky texture leak across world reloads.
- [x] 26, 51, 52 and 54 cover production cycles, later scan targets, the bow and mineral finishes.
- [x] 31, 33 and 34 add placement undo, fitted feet and snap guides.
- [ ] Next, move machines intact, dress the escape pod and improve terrain transitions. Keep Windows graphics checks open.

## Traverse update

Task 17 shipped. Tasks 8 and 11 have new checks. Keep physical GPU testing open. Production animation and late wreck work are next.

## Research update

Delivered tasks 18, 21 and 42. Test first-person clearance, equipment switching and large factories on Windows with Forward+ next. Keep the four-release Fieldbook cumulative.

## Reclaim update

- [x] Direct placement protection and pre-compass pack recovery.
- [x] Recipe tracking, combined crafting, queue priority and the Salvage Recycler.

## Foundation update

- [x] Backup recovery, safer saving, scan grace and craft queue refunds.
- [x] Search, favorites, local spatial queries and the storm factory benchmark.
- [ ] Continue with [the numbered development tracker](LANDFALL_BACKLOG.md).

## Salvage update

- [x] Seal first-person wrists during animation and lower the hands at obstructions.
- [x] Batch four detailed starter wrecks, preserving the original scan IDs and collision.
- [x] Connect solar and medical scans to powered exploration and recovery equipment.

## Survey update

- [x] Construction catalog and recipe navigation
- [x] Discovery-based terrain chart and navigation unlocks
- [x] Animated world entry with generation checkpoints

## The Last Crossing

- [x] Solo and shared story routes with persistent choices and tests
- [x] Outdoor filter, quieter interface and solo reading pause
- [x] Construction workflow, shared hull meshes and wildlife surfaces

## Crash site update

- [x] Salvaged scanner, cumulative station tiers, revised directives and host validation
- [x] Suit upgrades for surveys, personal navigation pin and scanning feedback
- [x] Hotbar model reuse, terrain and map optimizations, field and equip benchmarks
- [ ] Profile the shipped Forward+ renderer on a Windows gaming laptop and play through the new start over Steam

## Milestone 0 — Foundation (lead) ✅
- [x] Godot 4.7.2 project, folder layout, autoloads, input map, export presets
- [x] Session/World architecture, Offline + ENet transports, transport abstraction
- [x] Data classes + Content registry + starter content
- [x] Save system (atomic JSON, backups, migrations) + SaveService
- [x] GUT + in-process multiplayer test harness; host/client connect + save/reload test
- [x] Docs, ADRs, CI, templates

## Milestone 1 — Vertical slice

### A — Player & survival
- [x] First-person feel: head bob, sprint stamina, crouch, footstep hooks, smoothed remote players
- [x] Hotbar selection drives `held_item_id`; tool use repeat; held item visual
- [x] First-person gloved hands holding the tool, per-tool use animations (pick strike, knife slash, drill/scanner push, consume to visor) (Claude)
- [x] SurvivalService: O2/hunger/thirst/health simulation, breathable zones, consumables
- [x] Death → backpack container at death spot (recoverable by anyone) → respawn at pod
- [x] Tests: stat drain, O2 refill in pod air, death/backpack/respawn over the network

### B — Inventory & gathering
- [x] InventoryService: equip/unequip, drop, split, consume wiring, container distance checks
- [x] GatherService: seeded node placement around POIs, visuals per node type, hits/drops/respawn
- [x] Tool rules (tool kind + tier), hit feedback
- [x] Tests: gather over network, respawn, saves

### C — Crafting, scanning, story
- [x] CraftingService: hand + fabricator crafting with craft time, validation
- [x] Scanner tool behaviour + Scannable instances in the crash site (fabricator, tank fragments, solar wreck, extractor fragments) and artifact
- [x] StoryService: log pickups at POIs, collection, per-player saved logs
- [x] Tests: unlock by scanning, craft gated by blueprint, logs persist

### D — Building
- [x] Piece scenes (foundation, floor, wall, door wall, ramp, roof, storage crate shell) in stylized placeholder style
- [x] Placement mode: ghost, snapping (grid floor/wall/free), rotate, validity color, place/deconstruct with refund
- [x] Shelter/air provider (enclosed base is breathable), door open/close synced
- [x] Tests: place/remove over network, refund, save/load pieces + entity state

### E — Power & automation
- [x] Machine scenes: fabricator, storage crate, solar panel, biomass generator, power pole, oxygenator, auto-extractor, smelter
- [x] Power networks (auto-link in range), satisfaction, link visuals
- [x] Extractor → smelter → storage chain with auto-transfer; oxygenator air provider
- [x] Tests: chain produces ingots headless over time; state persists through save/load

### F — World, environment, graphics, audio
- [x] Biome: alien flora (decorative + bioluminescent at night), rocks, crash wreck + pod at crash site, cave, artifact site
- [x] Ground cover grass around the camera (per-biome, wind, preset-scaled) and flora grounded into the terrain (claude)
- [x] Sky/day-night polish (alien sun + moon), fog, glow, GI choice (ADR 0008), graphics presets Low/Med/High
- [x] Audio: ambient loops day/night, footsteps, gather/craft/build SFX, creature sounds (CC0), bus volumes
- [x] Screenshot tool (day/night) for docs/screenshots
- [x] Integrated-GPU presets (Claude, environment agent): FSR 1 + LODs + fewer cascades on Low/Medium, static sky
- [x] The 41 s planet heartbeat (glow wave, thump, dust, landmark hum) from the world clock; biome ambience loops

### G — Creatures
- [x] Passive grazer (day): wander, flee, drops
- [x] Night predator: spawns at night, hunts nearest player, avoids shelter, attacks, can be killed
- [x] Server AI, synced movement, save/restore
- [x] Tests: predator spawns at night and damages a player; killing drops loot
- [x] Scary stalkers (Claude, creature agent): flank from behind, pair feints, pounce, flashlight flinch,
      withdraw-and-return, hunt prey; crouch/pounce/flinch/death/idle poses; synthesized calls, clicks, shriek
- [x] Placeholder mobs: lantern grazer (families), spire mantis, glimmer swarm, burrow maw, moss leviathan
- [x] Spawning by biome + time window + caps; creature interactions (predator/prey/lure/territory)
- [x] Real models for the new mobs (Claude, creature agent): Blender-scripted, part-animated, procedural fallback;
      replaceable by any .glb following the part-name contract (e.g. image-to-3D meshes)

### H — UI/UX (agent H)
- [x] Main menu: Solo / Host (Steam) / Join (invite/code) / Direct IP / Load-New world / Settings / Quit
- [x] HUD: stats, hotbar, crosshair + prompts, time, scan progress, toasts, damage/O2 warnings
- [x] Inventory + equipment + container screens; crafting screen (hand/fabricator); build menu; research/unlock screen (locked + hint); log reader; pause; settings (graphics, audio, mouse, name)
- [x] Machine panel (status, power, buffers)

### I — Steam
- [x] Platform: GodotSteam detection + init (App ID 480), persona name, `steam:` player keys
- [x] SteamTransport: lobby create (metadata filter key), join by lobby code/id, SteamMultiplayerPeer
- [x] Friend invite / overlay Join Game / `+connect_lobby` handling; graceful fallback when unavailable
- [x] Install script + docs for the GodotSteam addon

### Lead — integration
- [x] Merge branches, wire UI ↔ services, fix regressions
- [x] Bot playthrough test: gather → craft → scan → build → power → produce → save → reload → assert (`tests/integration/test_bot_playthrough.gd`)
- [x] Screenshots under Xvfb (day/night) (`tools/capture_screenshots.tscn`, `tools/capture_gameplay.tscn`)
- [x] CI green + Windows build artifact (on `main`, or *Run workflow* on any branch)

## Vertical slice — definition of done
- [x] Open in Godot 4.7.2 on Windows, Play, new world, walk a good-looking alien biome with day/night
      *(first Windows playtest: single player works; feedback "oxygen a bit annoying" led to tethers)*
- [ ] Friend joins over **Steam** (invite or lobby code) from another network; Direct IP works with Steam off
      *(Direct IP verified with two processes; Steam code is tested against a fake only — PLAYTEST §1, ADR 0002)*
- [x] Both players see each other (model + name tag), building, harvested nodes, machines, creatures in sync
- [x] Gather → craft basic tools → craft O2 tank/consumables; survival stats matter; death drops a recoverable backpack
- [x] Scan ≥3 things to unlock ≥3 blueprints; research UI shows locked items and how to get them
- [x] Build a small base (foundation, walls, floor, ramp, door, roof); the base provides oxygen/shelter
- [x] Power + one automated chain keeps running while players are away (within the loaded world)
- [x] One hostile creature at night that players can fight off or avoid
- [x] 2–3 data logs at the crash site start the story
- [x] Host saves; quit; reload; friend rejoins with inventory, position and unlocks restored, and the whole world
- [x] Tests + headless multiplayer smoke test pass in CI; CI produces a downloadable Windows build
- [x] All docs exist and are accurate

Automated evidence: 349 GUT tests incl. the host+client bot playthrough; `docs/screenshots/`.

## Post-slice improvements (lead, first playtest feedback)
- [x] Oxygen: Astroneer-style O2 tethers from pod/base; base O2 45 s -> 60 s
- [x] GUT editor panel works on a fresh clone (`addons/landfall_editor`); fast in-editor test runs
- [x] Feel: stamina bar, procedural held tools with swing, astronaut avatars with suit colours
- [x] Navigation: HUD compass (pod, beacons, teammates, backpacks, distress signal), world map (M), beacons
- [x] Night: glow lamps keep predators out; sleeping cots skip the night when everyone sleeps
- [x] Onboarding: guided objective card (18 steps, derived from state) with gold compass/map waypoints
- [x] Content: aft section wreck (2nd POI) with logs, wreck crawlers, life support (condenser, hydro bed,
      field cooker + well-fed buff), mining drill, thruster pack
- [x] Audio: creature growl/hit/chirp, thruster loop; distinct default names for two local instances
- [x] Storage: take all / deposit matching / sort
- [x] Weather: dust storms (warning, fog, dust, wind, faster O2 drain outside, dimmer solar, stalkers by day)
- [x] Co-op pings (T)
- [x] Battery bank (store solar for night and storms)
- [x] Act 1 ending: alien alloy + Signal Array (powered charge, finale log for everyone)
- [x] Feel: hit chips, sprint FOV kick, landing dip (Camera motion toggle); FOV/fullscreen settings fixed
- [x] Playtest tools: `--cheats` (F6-F9); shift-click bulk crafting
- [x] Respawn at your sleeping cot; death screen explains the cause; build-menu tooltips; backpack-full toast
- [x] World polish: badlands colour fix, clearer sky/fog, per-biome terrain detail, resource node models, six seeded landmarks (monolith, ruin ring, fossil, crystal geysers, glow pool, lost pod) (agent world-polish)
- [x] Escape pod as the first home (modelled pod with interior, locker, workbench, bunk, night lights) + remodelled crash-site wreckage (agent pod-home)
- [x] Terrain landforms (hills, mesas/cliffs, canyons, ridges, hummocks, outcrops) + rock formations with collision; old saves keep legacy terrain (agent terrain)
- [x] Landmark surveys: scanning each landmark gives a scanner readout (PDA Discoveries tab, unread markers, co-op + saves)
- [x] Render scale setting (FSR 1, 50-100 %, Auto per preset) for integrated GPUs
- [x] Low preset perf pass (Claude): size-based culling of small decor and creatures, no resource-node shadows on Low, co-op held items in the avatar hand, HUD fits 1280x720
- [x] Player spacesuit (Claude): TRELLIS suit rigged for remote avatars, Settings > Suit colour networked per player
- [x] First-15-minutes pod directives (event-driven, per player, saved; HUD line + PDA tab; Show hints setting) (agent hints)
- [x] Raw resource ladder by biome danger: 11 raw items, 9 nodes, thermal vent fields (heat), barrens thin air, chitin/gland drops (agent resources)
- [x] Side-grade equipment, first-expedition rebalance with a budget test, Expedition Kit field shelter (agent gear)
- [x] Pika scout: one-seat vehicle with client-owned driving, host checks, charging, cargo, recall (agent vehicles)
- [x] Petrel recon drone: remote flight, chart and tags, hazards, recall (agent recon-drone)
- [x] Mule crawler: walk-in mobile base, parked-only interior, bunk, fabricator, storage, solar (agent vehicles)
- [ ] Playtest all of the above on Windows with two PCs (PLAYTEST.md)

## Later (proposed)
- Second biome + vehicles; deeper logistics (conveyors, sorting); deformable terrain (ADR 0006);
  more story (the Source, Act 2); dedicated server; 4-player polish.
