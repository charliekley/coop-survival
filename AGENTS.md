# AGENTS.md — working guide for agents and humans

**Landfall** is a first-person co-op survival game on an alien planet (Godot 4, typed GDScript).
Two survivors crash-land, scavenge, scan wreckage to unlock blueprints, build a base, set up power and
automation, and survive oxygen, hunger, thirst and night predators. The host runs a listen server and
is authoritative over the world; friends join over Steam (or direct IP for dev). Everything content-like
(items, recipes, unlocks, pieces, machines, creatures, logs) is data in `data/`.

**Pinned engine: Godot 4.7.2-stable, standard build (NOT .NET).** Also pinned in `.godot-version`
and `README.md`. Do not open the project in any other version: it rewrites files.

## Run, test, export

```bash
# Linux/CI (headless). Install Godot 4.7.2 as `godot` on PATH, or set GODOT=/path/to/godot.
tools/run_tests.sh                                   # full GUT suite (unit + multiplayer integration)
tools/run_tests_parallel.sh                          # the same suite over 4 processes (much faster locally)
tools/run_tests.sh -gselect=test_inventory           # one test script
tools/run_tests.sh -gdir=res://tests/unit/building   # one folder
godot --headless --path . --import                   # refresh class cache after adding class_name files
godot --path . -- --solo --world=dev                 # play solo, skipping the menu
godot --path . -- --host --world=dev --profile=p1 &  # host on ENet
godot --path . -- --join=127.0.0.1 --profile=p2      # second instance joins (separate identity)
godot --headless --path . --export-release "Windows Desktop" build/windows/Landfall.exe
python3 tools/terrain/backdrop_range.py               # re-erode the mountains round the map (pip: numpy numba scipy pillow)
godot --headless --path . res://tools/fit_grips.tscn    # refit first-person grips after changing an item model or the arms (check: tools/pose_audit.tscn)
python3 tools/icons/item_icons.py                    # redraw the placeholder item pictures (assets/icons/items)
blender -b -P tools/blender/held_items.py -- --out assets/models/items --renders /tmp/held  # held item models (+ lineup render; --only pickaxe,scanner), then --import and fit_grips
blender -b -P tools/blender/base_machines.py -- --only smelter,battery   # everyday machine models (no --only = all), then --import
blender -b -P tools/blender/machines.py -- --only arc_furnace            # later-tier machine models (parts kit: machine_kit.py)
blender -b -P tools/blender/drone.py -- --only petrel   # recon drone and its wreck (sounds: tools/audio/generate_drone.py)
blender -b -P tools/blender/nodes.py -- --out assets/models/nodes   # plants and ores (--only a,b); same for flora.py -> flora, crops.py -> crops
blender -b -P tools/blender/stalker_rig.py -- --src assets/models/creatures/source/stalker_trellis.glb --out assets/models/creatures/stalker.glb  # re-rig (apt: blender python3-numpy)
```

Windows: `tools\run_two_instances.bat` launches a host and a client on one PC. In the editor use
*Debug > Customize Run Instances*: 2 instances, args `-- --host --profile=p1` and `-- --join=127.0.0.1 --profile=p2`.
`--profile=NAME` gives each instance its own settings and player identity (`user://profiles/NAME`).

## Repo map

| Path | What | Owner |
|---|---|---|
| `project.godot`, `export_presets.cfg`, `default_bus_layout.tres`, `autoload/app.gd`, `autoload/content_db.gd`, `autoload/settings.gd` | engine config, autoloads, input map | **lead only** |
| `core/` | contracts and shared infrastructure: Session, World, WorldService, transports, data classes, Inventory, save system, Interactable | lead (changes by PR + review) |
| `game/player/`, `game/survival/` | player controller, stats, death/backpack | A |
| `game/inventory/`, `game/gathering/` | inventory service, hotbar logic, resource nodes, tools | B |
| `game/crafting/`, `game/unlocks/`, `game/story/` | crafting, scanner/unlocks, data logs | C |
| `game/building/` | snap building, placement, deconstruction, shelter | D |
| `game/power/` | machines, power networks, automation | E |
| `game/environment/` | terrain, biome, sky, day/night, graphics presets, audio | F |
| `game/creatures/` | creatures and AI | G |
| `ui/` | menus, HUD, inventory/crafting/build/research/log screens | H |
| `net/steam/`, `autoload/platform.gd` | Steam transport, lobbies, invites | I |
| `data/<kind>/` | content definitions (`.tres`) — owned by the matching system owner | see above |
| `assets/` | models, textures, audio, materials (LFS for binaries; credit in `CREDITS.md`) | whoever adds |
| `tests/unit/<system>/`, `tests/integration/` | GUT tests; `tests/helpers/net_test.gd` multiplayer harness | everyone |
| `docs/` | GDD, ARCHITECTURE, ROADMAP (task board), STORY, PLAYTEST, `decisions/` ADRs | everyone |
| `tools/` | scripts (tests, two-instance launch, GodotSteam install) | lead |

## Code conventions

- **Statically typed GDScript everywhere**: `var hp: float = 10.0`, `func f(a: int) -> String:`,
  typed arrays `Array[Player]`, `for x: String in list`. Inferred `:=` is fine when the type is obvious.
- `class_name` on every reusable script. One class per file. Files `snake_case.gd`, classes `PascalCase`,
  signals past tense (`item_added`), private members `_prefixed`, constants `UPPER_CASE`.
- **No magic numbers**: tunables live in data (`data/config/*.tres`, content `.tres`) or `@export` vars
  on the owning scene/script. Content ids are `snake_case` strings matching the file name.
- Signals for "something happened"; direct method calls for "do this". Don't connect across systems by
  node path; get services from the world: `World.of(self).inventory`.
- **No session state in autoloads.** Autoloads are global (`Content`, `Settings`, `Platform`, `App`);
  everything about a running game lives under a `Session` → `World` so tests can run host + clients in
  one process. Never read `get_tree().root` for game state.
- Prefer small composed scenes over giant ones. Build nodes in code when that avoids shared-scene edits.
- After adding a `class_name` file run `godot --headless --path . --import` (tests script does this).

## Multiplayer rules (read `docs/ARCHITECTURE.md` "Authority rules")

1. **The host is authoritative** for inventory, crafting, building, resource nodes, machines, creatures,
   survival stats, unlocks and saves. Only the local player's movement/camera is client-owned.
2. **Never mutate world state on a client.** Clients call `service.request_x(...)`, which does
   `_srv_x.rpc_id(1, ...)`. The `_srv_x` handler is `@rpc("any_peer", "call_local", "reliable")`,
   starts with `if not is_server(): return`, identifies the caller with `sender_key()`, **validates
   everything** (distance, ownership, item counts, unlocks), then mutates and replicates.
3. Server → client state: per-player snapshots via `rpc_id(peer, ...)` in `on_peer_ready()` + on change;
   world entities via `world.make_entity_container(name, spawn_fn)` (MultiplayerSpawner) and
   `MultiplayerSynchronizer` (server authority) for moving things. Late joiners must get everything.
4. Persistent services implement `get_save_key()/serialize()/deserialize()` with JSON-safe data
   (use `Codec` for vectors/transforms). Per-player data is keyed by `player_key`, never `peer_id`.
5. **Adding a networked thing:** pick the owning service → server-side state + `request_*` RPC →
   replicate (snapshot RPC or spawner/synchronizer) → `serialize/deserialize` → a NetTest that runs a
   host + client and asserts the client sees the change → update ARCHITECTURE.md if it's a new pattern.
6. Pitfalls: RPC node paths must be identical on host and client (fixed names, created in the same
   order); `multiplayer` is per-Session, so always use the node's own `multiplayer`, never a global one;
   `get_remote_sender_id()` is 0 for local non-RPC calls (use `sender_peer()`); don't trust client data.

## Godot file rules for parallel work

- `.tscn`/`.tres` are text but **merge badly**. One owner per scene at a time (see Repo map). Need a change
  in someone else's scene? Ask in your PR or make a small sub-scene you own and ask the owner to instance it.
- **`project.godot`, autoload registration, input map, export presets and `core/world/world.tscn` are
  lead-owned.** Request changes in your PR description ("Lead: please add input action `x` = key Y").
- Never hand-edit or delete `uid://` values carelessly; when hand-writing scenes, reference resources by
  `path=` and omit `uid` — Godot fills it in. Commit the `.uid` files Godot generates next to scripts.
- New content = new `.tres` file in `data/<kind>/` (id = file name). Adding files never conflicts.

## Definition of done

- [ ] `tools/run_tests.sh` passes headless; new behaviour has tests (multiplayer behaviour has a NetTest).
- [ ] No new errors or warnings in the Godot output (run the game/tests and read the log).
- [ ] Statically typed; no magic numbers; contracts in `docs/ARCHITECTURE.md` still true (update them).
- [ ] `CHANGELOG.md` entry under *Unreleased*; ROADMAP checkbox ticked; new assets in `CREDITS.md`.
- [ ] Save format changed ⇒ bump `GameConstants.SAVE_SCHEMA_VERSION` + migration in
      `core/save/save_migrations.gd` + migration test.

## Picking up work

1. Read `docs/ROADMAP.md` (the task board) and `docs/ARCHITECTURE.md`.
2. Claim a task: put your name/agent id next to it in ROADMAP.md in your first commit.
3. Branch: `feat/<area>-<short>` or `fix/<area>-<short>`. Small PRs, one concern each.
4. Stay inside your owned paths. Touching another area? Say so in the PR and keep it minimal.
5. Open a PR using the template; CI must be green before merge.
