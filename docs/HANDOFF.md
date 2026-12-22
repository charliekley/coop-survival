# Handoff: where the project is and how the owner likes to work

Read this at the start of a new session, after AGENTS.md. Keep it current: update it when a
decision is made or a big piece of work lands.

## The owner

- Plays and tests on a **laptop with Intel Iris Plus integrated graphics** (i7-1065G7, no NVIDIA
  GPU). Performance on integrated graphics matters: keep the Low preset light, check triangle
  budgets, and remember the High preset crashed there once (SDFGI and big shadow maps are now off
  on integrated GPUs).
- Not a programmer by trade: give click-by-click steps for Godot, GitHub Desktop and Windows.
- Works through **GitHub Desktop** on Windows; the project is cloned outside OneDrive.
- Likes big autonomous pushes: it's fine to fan work out to **parallel agents (use Opus)** in
  worktrees, then merge, test and send renders. Always show in-game renders of visual work.
- Wants the **main menu** on F5; Dev Mode is a menu button (debug builds only), not run args.

## Creative direction

- Subnautica / The Forest style: world-driven mystery, **no protagonist dialogue** (no lines,
  thoughts or radio chatter). Story comes from the world, scanner readouts and crew logs.
- One story for **1-4 players** (Grounded-style): nothing is locked behind co-op.
- Story beats: `docs/story/STORY_BEATS.md` (beats only; not fleshed out on purpose).
- Original designs only; ideas may come from other games, looks must not.
- Night glow should read as lit-from-inside, never neon.
- The escape pod is the first home base (live out of it early on).

## Art pipeline (image -> 3D)

- Concept and reference images: Gemini, saved in `docs/concept/` (next free number in
  `docs/concept/MODEL_PIPELINE.md`). The owner pastes images and `.glb` files into chat.
- 3D: **TRELLIS on Hugging Face Spaces** (free ZeroGPU quota, a few models a day). Modly and other
  local tools don't work on the owner's laptop (no NVIDIA GPU).
- In repo: source mesh in `assets/models/creatures/source/<id>_trellis.glb`, a Blender script
  `tools/blender/<id>_parts.py` (or `stalker_rig.py` / `maw_parts.py` for skinned ones) turns it
  into the game model. Pattern: orient + scale, drop debris, decimate to the budget (6000 tris,
  leviathan 15000), cut into the parts the creature's shape animates with an overlap band at each
  cut (or skin to bones), bake a glow emission texture from the texture's hue. Generated
  materials import fully metallic; `CreatureModel.fix_generated_surface` makes them rough skin.
- `tools/blender/creatures_models.py` only builds placeholders; it skips kinds with a TRELLIS
  source unless asked with `--only`.
- Hard-surface props (escape pod, its fixtures, crash wreckage) are modelled in code, not TRELLIS:
  `tools/blender/pod.py` and `wreckage.py` on top of `hardsurface.py` (bevels, panel insets,
  rivets, baked AO, roughness/metal per face), drawn by `game/environment/shaders/prop.gdshader`.

## Status (keep updated)

- Fabrication presentation done: stations print a hologram of the crafted item (`game/crafting/fabrication_print.gd`, shader `fabrication_print.gdshader`), replicated via `CraftingService.prints`; crafting book shows queue progress. No output tray exists (full backpack = job waits). Pod workbench uses the default `print_bed_offset` (tune in `pod_workbench.tscn` if the bed moves).
- All 7 creatures have TRELLIS models: stalker, drifter, wreck crawler, lantern grazer, moss leviathan,
  burrow maw and spire mantis (`mantis_parts.py`: rigid parts, legs posed by IK in `MantisShape`). A hidden
  mantis draws only the real badlands rock spire (the environment's own rock spire material via
  `GameEnvironment.get_flora_material`); on ambush the spire bursts into chunks + dust and the model rises.
- Done recently: PDA (backpack / crafting book / databank / discoveries), item pictures, hotbar
  caption, render-scale setting, scannable landmark survey readouts, playtest fixes (glow, crouch,
  walk smoothing, integrated-GPU preset), escape pod remodel as a working first home (you wake up
  inside; locker, workbench, bunk, O2, night lights) and remodelled crash-site wreckage. The pod now
  reads as crash-landed (owner asked; ivory spacecraft paint, not dark metal): tilted 9 degrees in a
  crater at the end of a skid furrow (terrain version 3), damage, torn drogue chute, debris, sparking
  cabin (`pod.py` mirrors the crater numbers from `environment_config.gd`).
- Also done: Blender placeholder models for all 33 held items (`tools/blender/held_items.py`;
  real models replace `assets/models/items/<id>.glb`), creature deaths collapse instead of
  shrinking.
- Ground: pre-baked footpaths removed (owner: "scars on the land"); trails now wear in very slowly where
  players walk (`GroundWear`: ~250 passes for a faint trail, ~1000+ for a clear path). Biome borders blend over
  ~35 m (`get_biome_blend`). Grass/flora should thin on worn ground via `environment.get_wear(x, z)`.
- Done: ground cover grass (`GrassField`, per-biome blades, wind, presets scale it; Low stays light) and
  flora grounded into the terrain (base colour blend, slope lean, sink, tufts, shared wind).
- Terrain is done: hills, mesas, canyons, cliffs, rock formations (terrain version 2), pod crash crater (3),
  flat-topped plateau mesas with crisp rims (4). Bump `TERRAIN_VERSION` for any change that moves the ground.
- Polish pass done: chunky broken soil clods round the pod, ivory hull stays off-white in shade, meadow grass
  fuller underfoot with teal tips (worth an in-game look on the laptop).
- In progress or next: spire mantis TRELLIS model (hidden it should show the real badlands spire mesh,
  then burst out as the stone creature), co-op view of held items unverified.
- In progress or next: terrain (hills, mesas, cliffs, rock formations; agent running), spire mantis
  TRELLIS model (hidden it should show the real badlands spire mesh, then burst out as the stone
  creature).
- In progress or next: co-op view of held items unverified.
- Done: the `lost_pod` landmark uses `lost_pod.glb` (`pod.py --only lost_pod`): the same pod long abandoned
  (moss, faded paint, door gone, cabin empty, lights dead, only the beacon blinks), pitched back and half
  buried on a low mound, placed away from hollows so terrain doesn't hide it. The world map no longer draws
  route lines. The pod locker holds a starter kit (2 ration bars, 1 water pouch) on new worlds only.
- Co-op held items verified: other players see the same `assets/models/items/<id>.glb` in the avatar's right
  glove (arm raised, swung tools upright, 1.3x scale); NetTest `test_held_items_coop`. HUD fits 1280x720.
- Player avatar (what other players see) is the owner's TRELLIS spacesuit (`docs/concept/26`), rigged by
  `tools/blender/suit_rig.py` (A-pose rest; `AstronautModel` lowers the arms and animates the bones in code),
  accent bands recoloured live from a hue mask (`suit.gdshader`); Settings > Suit colour, networked per player,
  saved in the profile. Held items follow the Grip_R bone. The TRELLIS texture's back (backpack, back of the
  legs) is dark brown, unlike the off-white front; a regenerated mesh or a texture touch-up would fix it.
- First-person hands done (owner asked to see the hand holding the tool, with better animations): gloved
  arms `assets/models/player/fp_arms.glb` from `tools/blender/fp_arms.py` (rest = fist closed round a 2 cm
  handle, finger bones curl in code, cuff band = suit colour), `game/player/viewmodel.gd` animates them
  procedurally; every pose, grip and keyframe is data in `data/config/viewmodel.tres` (regenerate nothing,
  just edit numbers; tune with an in-game capture). Hands use `fov_override` 72 + `z_clip_scale` (no second
  viewport, cheap on Iris). Pick/knife hits now land with the strike (`hit_delay`). Remote players now see the use: `Player.use_anim`/`use_pulse`
  replicate, `ViewmodelProfile.avatar_anim` picks strike/slash/hold/consume, `AstronautModel.set_use` poses the right arm (NetTest `test_use_anim_coop`).
  Beacons use the owner's suit colour. Pod shade lift raised in `prop.gdshader` (`paint_shade_lift` 0.85, `paint_luma` 0.22-0.42).
- Harvest update done (backlog 46, 48, 49): Logistics Terminal, Atmospheric Processor, Genetics Lab. A bred seed's
  traits live in its item id (`bulbstalk_seed~2101`); code that brings item ids in from the network or a file
  without going through `Inventory` must call `SeedGenes.ensure(id)`. See ARCHITECTURE.md "Harvest update".
- Bulkhead update done (backlog 35, 77): building compares quarter-cell masks (ARCHITECTURE.md "Half tiles and
  angled walls"). The wreck interior's model and collision both come from `tools/blender/wreck_interior.py`
  (`-- --out assets/models/props`), layout numbers mirrored in `wreck_interior.gd`; state is `world.story.wreck`.
  After adding a build piece, re-render `tools/render_build_catalog.tscn`: the picture sheet is alphabetical.
- Outfitter update done (backlog 29, 30, 50): side-grades use `ItemDef.variant_of`, card lines come from `GearTradeoffs`.
  The first-expedition budget is pinned by `test_first_expedition.gd`; change costs or yields with that test open. Items
  with `deploys` place a build piece from the hand; `Machine.get_panel_action()` adds one button to a machine's panel.
- Story items done (76, 78, 79, 80): `world.story.aftermath`, `.changes` and `.traces`, each with its own optional save key.
  All spots go through `StorySites.settle()`; test placement with visuals on, because headless worlds have no plants.
- Art pass done (60, Livery): hard-surface colours come from `tools/blender/livery.py` and `Livery` (kept equal by a test);
  rules in `docs/design/ART_LANGUAGE.md`. Don't type new whites or oranges. Judge colour in Vulkan Low, not OpenGL. The
  shade lift on pale paint fades at night through `set_night`.
- Drone done (43): Petrel recon drone, `world.power.drones`, design in `docs/design/DRONE.md`. Remote view is
  `Player.enter_remote()`. UI should use `view_position()` / `view_yaw()`; world rules keep `global_position` (the body).
  Creatures see low drones as snapshots with key `drone:<id>`; anything acting on snapshot keys must check
  `DroneService.is_drone_key()`.
- Vehicles done (45): Pika scout and Mule crawler in `game/vehicles/`, reached through `world.power.vehicles`. Design and
  numbers in `docs/design/VEHICLES.md`, tunables in `data/config/vehicle*.tres`, models from `tools/blender/vehicles.py`.
  The Mule's interior is parked-only by design. The vehicle sweep mask must keep layer 5 (EdgeGuard).
- Mountains done (Highlands): `MountainRange` is looks only; re-erode with `tools/terrain/backdrop_range.py` (its constants
  must match `mountain_range.gd`). `TERRAIN_VERSION` is 5 and changes only the outer 40 m; older worlds keep their ground.
  `TerrainBuilder.heights` is the real ground, `drawn` is what is shown. `EdgeGuard` (layer 5, value 16) keeps players in on
  every version: anything else that moves near the edge must include that layer in its mask.
- Models refit (Foundry + Verdure): machines come from `tools/blender/base_machines.py` and `machines.py` on
  `machine_kit.py`. Moving parts are separate named meshes whose pivots match the part nodes in the `.tscn`;
  `PropModel.set_lit()` swaps two shared materials for power on/off. Keep prop weathering at or below 0.12 (above
  it pale paint lights itself at night; only the pod hull does that). Plants, ores and crops come from
  `flora.py`, `nodes.py` and `crops.py` on `organic.py`: UV.y holds the gill/vein lines, F meshes are the far
  versions of stones, S0-S3 are crop stages. Never change the number of variants: it decides what grows where.
  `PLANT_SOFT_LIGHT` (EnvMaterials) keeps shaded plants readable.
- Living sky update done (backlog 59, 69, 75): biome weather (`BiomeWeather` / `WeatherView`, `weather_config.tres`), adaptive
  score (`MusicDirector`, `music_config.tres`), horizon giant (`HorizonGiant`, `horizon_giant_config.tres`; preview with
  `world.creatures.giant.server_begin(close)` on the host). Weather must never write sky uniforms. The music and giant
  sounds were checked only by analysis; the owner should listen. Do not run `tools/audio/generate_sounds.py` as is, it drops
  later rows of `sound_library.tres`; add sounds with `tools/audio/sound_table.py`.
- First-15-minutes guidance is done as **pod directives** (`data/directives/`, `DirectiveService` under
  StoryService): terse pod-computer lines on the HUD + a PDA Directives tab, event-driven, per player,
  saved; Settings > Show hints turns the HUD guidance off. Ideas not done yet: a pod flight-recorder
  scannable (story beat "the pods landed too softly") as a directive.

- Done: raw resource ladder (TECH_TREE.md): 11 raw items + 9 resource nodes placed by biome danger, thermal vent
  fields in the badlands (heat damage, `environment.is_near_vent`), barrens thin air (O2 x1.6), chitin/gland creature
  drops. Since done: heat gear in a new equipment **layer** slot (heat-shield weave 60 %, Tender mantle 95 % +
  thin-air relief), thermal tonic + oxygen candle at the chem lab, scannable relics with 3 readouts (Discoveries >
  Tender relics); every raw has a recipe use. Vent scorch is now drawn by the terrain shader (`scorch_map` from
  `VentFields.build_scorch_image`; the old overlay mesh never rendered). Lumen caps glow brighter at night
  (`GatherConfig.model_shader_params`). Lumen cap patches and spore shrooms drop `lumen_spore` / `shroom_spore` (30 %).
- Done: T1 farming (tech tree): water collector (unpowered, biome/night rates, drink/bottle), filtered collector, growbed
  small/large, grow light, seeds from wild plants (`bonus_drops`). See ARCHITECTURE "Farming". Still to hook up by others:
  `lumen_cap`/`spore_sac`/`fertilizer` items + lumen/spore resource nodes (add `lumen_spore`/`shroom_spore` bonus drops),
  blueprint lists for the new pieces, seed item icons.
- Base-building tech T2/T3 done (Dec 2026): processed materials, bioreactor / chem lab / arc furnace / wind /
  geothermal / power cell charger / assembler / transfer link / auto sorter, new blueprints from grove, badlands
  and cave fragments (see `docs/design/TECH_TREE.md` "As built"). Machine models: `tools/blender/machines.py`
  (hard-surface, pod style). Geothermal needs the resources agent's `environment.is_near_vent`.
  `fertilizer` item, blueprint lists for the new pieces, seed item icons.

## Progression audit (dead-end check)

`tests/unit/progression/test_progression.gd` (walker: `tests/helpers/progression_sim.gd`) walks the content graph like a player
and runs in the normal suite. A failure names the missing link, e.g. `recipe X: input Y has no source`, `piece P: blueprint B locked`,
`node N: needs a pickaxe of tier 2`, `scannable S needs 2 placed instances, has 1`. Fix the data (add a drop, recipe or scan prop,
fix an id), not the test. The walk treats every biome as reachable (hazards are gear-countered), kill-drops as obtainable, and
fixtures of the pod as built. New content is covered automatically; things the data model can't see (code-only sources/uses) go in
`UNOBTAINABLE` / `NO_USE_YET` at the top of the test with a reason. `PENDING_USE` lists items that need a design decision
(shown as pending, not failing; delete the entry when the use is added). If you add a new item source or sink mechanism
(new machine output, new fuel list), teach `ProgressionSim` (`_farm`, `item_uses`) about it. The world part builds seeds 1234/7/424242
and checks every node kind and scan source is placed (add new scan props to `ScanProps.LAYOUT`).

## Outside contributions

- Dec 13 2026: the owner had ChatGPT do a polish pass and sent it as a zip of the whole project
  (`Landfall-Salvage.zip`, based on 9ad23c3) plus HTML preview pages. Imported as one commit
  ("Import ChatGPT polish pass"): Salvage / Survey / Last Crossing / crash-site updates in CHANGELOG
  (descent loading screen, tabbed crafting, build portraits, explored-terrain map, survey rewards,
  Ore Relay + Recovery Pod, directive chain, radio logs). 558/558 tests passed. To import another zip:
  find its base commit by hashing files against recent commits, copy it over a branch from that commit
  (skip `.godot/`), commit, run tests, capture, merge.

## Performance budget (Low preset, owner's Iris Plus)

- Dec 2026 crash on the owner's laptop: "Vulkan device was lost" (TDR), last pass SKY_PASS, on High. Fix:
  `GraphicsPresets.for_adapter` gives integrated GPUs the static sky, a 64 px radiance map, a fog grid
  capped at 48 and half-size SSAO on every preset. If it recurs, ask for `%APPDATA%\Godot\app_userdata\Landfall\logs\godot.log`.
- Second crash (night, Dec 16): the breadcrumbs named only UI and blit passes, so the cause is not proven.
  The owner's driver reports Vulkan 1.2.177 (about 2021): suggest updating it from Intel's site first.
- Safety net (Dec 21): `CrashGuard` (`core/crash_guard.gd`) leaves a marker while a world runs. If the
  previous log shows a lost device, `safe_graphics` rises: 1 = `GraphicsPresets.safe_mode()`, 2 = OpenGL via
  `user://renderer.cfg` (the project's `project_settings_override`). `FrameGovernor` caps fps and scales
  resolution. Weak-GPU checks go through `GpuInfo`, never the raw adapter type (OpenGL reports "other").
- `ShaderWarmup` compiles creature and lighting shaders behind the loading screen (first stalker: 14.5 s to
  0.26 s on software Vulkan). Numbers and the soak test: `docs/PERFORMANCE_CHECKS.md`. New creatures are included automatically.
- Inventory rule (owner request): tools go to the hotbar first, materials to the backpack first.

Measured with a capture under xvfb (software GL, so frame times there are meaningless; counts are what
matter): RenderingServer draw calls / primitives per frame at 1600x900, seed 1234, midday. Totals include
~80 draw calls of HUD. After the Dec 2026 perf pass (size-based `DetailCulling`, no resource-node shadows
on Low, Low shadow reach 40 m, grass 0.28):

| View | Low before | Low after | Medium before | Medium after |
|---|---|---|---|---|
| inside pod | 507 dc / 391k | 339 / 293k | 698 / 745k | 535 / 676k |
| pod hatch | 492 / 392k | 321 / 292k | 685 / 749k | 517 / 674k |
| meadow | 218 / 116k | 198 / 109k | 357 / 470k | 356 / 470k |
| grove | 612 / 323k | 346 / 231k | 901 / 746k | 650 / 688k |
| badlands | 543 / 307k | 324 / 199k | 791 / 743k | 643 / 704k |
| landmark | 523 / 290k | 287 / 212k | 803 / 800k | 581 / 769k |

What is left on Low near the pod: the pod model (28k tris, drawn again in both shadow cascades), terrain
chunks + their shadows (~48k), grass (~50k), wreck (~39k), flora MultiMeshes (~45 dc), the cave's 17 separate
wall/roof meshes (visible from far), HUD ~80 dc. Creatures used to be the biggest cost (up to 190 dc).
New small client-side decor should call `DetailCulling.follow_preset(world, [root])`.
Note: capture scripts share `user://` (settings.cfg) across worktrees; never leave a changed `fov` or preset.

## Branch

Work happens on `claude/clever-mccarthy-6fff6j` (no PRs unless asked).
