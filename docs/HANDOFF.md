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
- In progress or next: co-op view of held items unverified.
- Done: the `lost_pod` landmark uses `lost_pod.glb` (`pod.py --only lost_pod`): the same pod long abandoned
  (moss, faded paint, door gone, cabin empty, lights dead, only the beacon blinks), pitched back and half
  buried on a low mound, placed away from hollows so terrain doesn't hide it. The world map no longer draws
  route lines. The pod locker holds a starter kit (2 ration bars, 1 water pouch) on new worlds only.
- First-15-minutes guidance is done as **pod directives** (`data/directives/`, `DirectiveService` under
  StoryService): terse pod-computer lines on the HUD + a PDA Directives tab, event-driven, per player,
  saved; Settings > Show hints turns the HUD guidance off. Ideas not done yet: a pod flight-recorder
  scannable (story beat "the pods landed too softly") as a directive.

## Branch

Work happens on `claude/clever-mccarthy-6fff6j` (no PRs unless asked).
