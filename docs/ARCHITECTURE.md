# Architecture

This document is the **contract** between systems. If you change a public API listed here, update this
file in the same PR.

## Overview

```mermaid
flowchart TB
    subgraph Autoloads["Autoloads (global, no game state)"]
        Content["Content<br/>data registry"]
        Settings
        Platform["Platform<br/>identity + Steam"]
        App["App<br/>menu ↔ game flow, CLI args"]
    end
    App -->|creates| Session
    subgraph Session["Session (one per running game; own SceneMultiplayer)"]
        T["Transport<br/>Offline / ENet / Steam"]
        Reg["player registry<br/>peer_id → PlayerInfo"]
        subgraph World
            Env["Environment<br/>(GameEnvironment: terrain, sky, POIs)"]
            subgraph Services
                Time[TimeService] --> Unl[UnlockService] --> Inv[InventoryService] --> Gat[GatherService]
                Gat --> Bld[BuildService] --> Pow[PowerService] --> Cra[CraftingService]
                Cra --> Cre[CreatureService] --> Sto[StoryService] --> Sur[SurvivalService] --> Ply[PlayerService] --> Sav[SaveService]
            end
            Ent["Entities<br/>Players / Pieces / Creatures / Backpacks<br/>(MultiplayerSpawners)"]
        end
    end
    T --- Reg
    UI["ui/ (GameUI)<br/>local only"] -.reads + request_*.-> Services
    Sav -->|JSON| Disk[("user://saves/&lt;world&gt;/world.json")]
```

- **Autoloads** are global and contain no per-game state: `Content` (read-only data), `Settings`
  (user prefs), `Platform` (identity + Steam), `App` (scene flow).
- A **Session** is one running game: transport, its own `SceneMultiplayer` (registered with
  `SceneTree.set_multiplayer(mp, session_path)`), the player registry and the **World**. Because nothing
  lives in autoloads, tests run a host and several clients side by side in one process.
- The **World** holds the environment, the **services** (one per gameplay system, children of
  `World/Services`, all extending `WorldService`) and entity containers.
- UI is local-only and never mutates state: it reads services (mirrors on clients) and calls `request_*`.

## Lifecycle

| Step | Host / solo | Client |
|---|---|---|
| 1 | `Session.start_host(transport, opts, identity)` → `transport.host()` | `Session.start_client(transport, target, identity)` |
| 2 | World instanced → `World.start_as_server(opts)`: load save if any → `configure(info)` → `SaveService.apply_loaded()` → each service `deserialize()` | World instanced immediately (unconfigured) so replication targets exist; transport connects |
| 3 | host's own player registered → `notify_peer_ready()` | on connect: `Session._rpc_register(protocol, key, name)` → server |
| 4 | validates protocol + unique key → `_rpc_welcome(info, roster)` → `notify_peer_ready(info)` → services send snapshots, PlayerService spawns avatar | `_rpc_welcome` → `World.configure(info)` → services `on_world_configured()` |
| 5 | on disconnect: `notify_peer_left(info)` (services record state by `player_key`) | |
| 6 | `Session.shutdown(save=true)` → `SaveService.save_now()` | |

`WorldService` hooks (override what you need), called in service order:

```gdscript
func get_save_key() -> String            # "" = not persistent
func serialize() -> Dictionary           # server; JSON-safe only
func deserialize(data: Dictionary)       # server; after configure, before any player joins
func on_world_configured()               # everyone; world.info (seed...) known
func on_peer_ready(info: PlayerInfo)     # server; send this player its snapshots (also for host)
func on_peer_left(info: PlayerInfo)      # server; remember per-player state by player_key
# helpers: is_server(), sender_peer(), sender_key(), peer_for_key(key), local_player_key()
```

## Authority rules

1. **Server-authoritative:** inventory, crafting, building placement/removal, resource nodes, machines,
   power, creatures, survival stats, unlocks, story logs, time of day, saves.
2. **Client-authoritative:** only the local player's own movement, look direction, held-item display
   and hotbar selection (`Player` node authority = owning peer; synced with a MultiplayerSynchronizer).
   The server moves a player only by asking its owner (`Player.teleport.rpc_id(peer, pos)`).
3. **Requests:** client calls `request_x(args)` → `_srv_x.rpc_id(1, args)`; handler pattern:

   ```gdscript
   func request_place(piece_id: String, xform: Transform3D) -> void:
       _srv_place.rpc_id(1, piece_id, xform)

   @rpc("any_peer", "call_local", "reliable")
   func _srv_place(piece_id: String, xform: Transform3D) -> void:
       if not is_server(): return
       var key := sender_key()
       if key == "": return
       var reason := check_place(key, piece_id, xform)   # validate EVERYTHING
       if reason != "": return                           # optionally rpc a failure message back
       server_place(piece_id, xform, key)
   ```

   `call_local` makes the host's own requests run through the same validation.
4. **Replication:**
   - per-player data (inventory, stats, unlocks, logs): `rpc_id(peer, snapshot)` on join and on change;
     clients store a read-only mirror and emit the same `*_changed` signals as the server.
   - world entities: `world.make_entity_container(name, spawn_fn)` (call in `_ready`, same name on all
     peers) → server calls `container.get_meta("spawner").spawn(data)`; `spawn_fn(data) -> Node` runs on
     every peer. Late joiners automatically receive existing entities.
   - moving entities (creatures, machine status): `MultiplayerSynchronizer` with server authority.
   - deterministic static content (terrain, decorative flora, log pickups) is built locally from the
     seed; anything with state (resource node depletion) is replicated.
5. **Server-only side effects** (`server_*` methods) must never be called on clients. Guard with
   `if not is_server(): return`.

## Identity & save keys

- `player_key`: `"steam:<id64>"` on Steam, `"local:<uuid>"` otherwise (`Platform.get_player_key()`,
  file `user://[profiles/<p>/]local_id.txt`, override `--player-key=`). Per-player saved data is always
  keyed by `player_key`, so a friend's inventory/position/unlocks come back when they rejoin.
- `peer_id` is per-connection only. Host is always peer 1.
- `entity_id` (int): `world.new_entity_id()` on the server, persisted (`next_entity_id` in the save).

## Save format

`user://saves/<world_name>/world.json` (+ `world.json.bak1..3`), written atomically (temp + rename),
autosaved every `core.tres:autosave_interval_s` and on host quit.

```json
{
  "schema_version": 1,
  "game_version": "0.1.0",
  "saved_unix": 1764820000,
  "world": {"info": {"world_name": "dev", "seed": 1234, "created_unix": 0}, "next_entity_id": 57},
  "systems": {
    "time": {"time_of_day": 0.41, "day": 3},
    "unlocks": {"records": {"<player_key>": {"blueprints": [], "scanned": [], "scan_counts": {}}}},
    "inventory": {"inventories": {"player:<key>": {"id": "...", "slots": [{"id": "stone", "count": 3}, {}]}}},
    "gathering": {"depleted": {"17": 120.5}},
    "building": {"pieces": [{"id": 4, "piece": "foundation", "xform": [12 floats], "owner": "<key>", "state": {}}]},
    "creatures": {}, "story": {}, "survival": {}, "players": {"records": {"<key>": {"pos": [x, y, z], "yaw": 0.0}}}
  }
}
```

Changing the format: bump `GameConstants.SAVE_SCHEMA_VERSION`, add `_migrate_to_N` in
`core/save/save_migrations.gd` (+ a `match` arm) and a test with an old fixture. `--new` never deletes
old saves; they are overwritten only when a world with the same name is saved.

## Service contracts

Full signatures and doc comments live in the scripts; this is the summary other systems may rely on.

### Data (`Content` autoload, `core/data/*.gd`)
`Content.get_item/recipe/blueprint/scannable/build_piece/machine/creature/log/resource_node(id)`,
`has_*`, `recipes_for_station(station)`, `item_name(id)`, `validate_all()`. Cross-references are string ids.

### Inventory — `world.inventory: InventoryService` (B)
Ids: `player:<key>` (32 slots, 0..7 hotbar), `equip:<key>` (slots: tank, suit, layer; older 2-slot equipment inventories are grown in `on_peer_ready`), `container:<entity_id>`,
`machine:<entity_id>:in|out`. Signals `inventory_changed(inventory_id)`, `items_received(key, item, n)`,
`item_consumed(key, item)` (server, after the effects).
Read: `get_inventory(id)`, `get_player_inventory(key)`, `get_local_inventory()`, `get_equipment_stat(key, stat)`.
Server: `server_create_inventory(id, size)`, `server_remove_inventory(id)`, `server_give(key, item, n) -> leftover`,
`server_take(id, {item: n}) -> bool`, `server_changed(id)`, `server_set_viewer(id, peer, bool)`.
Client: `request_move(from_id, from_slot, to_id, to_slot, count=-1)`, `request_open(id)`, `request_close(id)`,
`request_consume(slot)`, `request_equip(slot)`, `request_unequip(equip_idx)`, `request_drop(inv_id, slot, count=-1)`,
`request_split(inv_id, slot)`, `request_quick_move(inv_id, slot)`, `request_transfer_all(container_id, "take_all"|"deposit")`, `request_sort(inv_id)` (backpack minus hotbar, or an open storage container), `request_pickup(entity_id)`; server `register_container_locator(prefix, fn(inv_id)->Vector3)`,
`server_spawn_pickup(item, n, pos)`; `server_give(key, item, n, allow_overflow_drop=true)` drops overflow as a pickup.
`server_give` puts tools in the hotbar first (moving a material stack to the backpack if the hotbar is full) and
raw/refined materials in the backpack first; `Inventory.add(item, n, empty_order)` takes the empty-slot order.
`Inventory` (core): `add/remove/remove_all/has_items/count_of/space_for/can_add_all/to_counts/to_data/load_data`.

### Gathering — `world.gathering: GatherService` (B)
`request_hit(node_id, item_id)` (server validates distance, tool kind/tier and `min_hit_interval_s`),
`auto_tick` (tests), `is_node_alive(id)`, `get_node_def(id)`, `get_node_ids()`,
`get_node_position(id)`; signals `node_state_changed(id, alive)`, `harvested(key, id, drops)`.
Visuals (`NodeVisuals`): the Blender model `assets/models/nodes/<id>.glb` (`tools/blender/nodes.py`; variants
V0.., one picked per node from `hash(seed, id)`, drawn with the flora shader and following
`environment.night_glow_changed`), else the procedural primitives. On the server, placements that fall inside
a landmark are pushed to its edge (`NodePlacer.push_out_of`) - positions change, ids never do.
**Placement by danger** (`NodeSpawnRule`): `biome` (only there), `biome_weights` ({biome: accept chance}, richer
in harder places), `chance` (rarity per node), `site_group` (scatter around a random site of a group passed to
`NodePlacer.generate`: GatherService passes `"vent_fields"` = `environment.get_vent_fields()` and `"landmarks"`),
`max_normal_y` (only on steep ground: titanium seams in cliff/canyon walls). Rules from
`GatherConfig.shared_rng_rules` (27) on each draw from their own RNG seeded by their index, so appending a rule
never moves older nodes (append only: ids are list positions). Nodes are also pushed `vent_keepout` m off vents.
Raw resource ladder (docs/design/TECH_TREE.md): quartz outcrops (meadow, rich in barrens), spore shrooms and
lumen cap patches (grove; caps glow only at night), sulfur crusts (badlands, rich at vents), titanium seams
(badlands cliffs, drill), magmatite veins (vent fields, drill), lithium salt crusts (barrens), umbral veins (inside
the cave, drill), rare tender relics at landmarks (never respawn).

### Unlocks / scanning — `world.unlocks: UnlockService` (C)
`is_blueprint_unlocked(key, bp)`, `is_recipe_unlocked(key, recipe)`, `is_build_piece_unlocked(key, piece)`,
signal `scan_progress(scannable, fraction)` (local scanner), `get_unlocked_blueprints(key)`, `get_scan_count(key, scannable)`, `has_scanned_instance(key, instance)`;
server `server_unlock(key, bp)`, `server_register_scan(key, scannable, instance) -> PackedStringArray`;
client `request_scan(scannable_id, instance_key)`; signals `unlocks_changed(key)`, `scan_completed(key, scannable, unlocked)`.
`Scannable` node (core): `scannable_id`, `instance_key` (unique per placed instance).
Server checks (`check_scan`): known instance, distance (`config.scan_reach` or the instance's own `reach`),
the player carries a scanner (`has_scanner`, any `tool_kind == "scanner"` item), and for **timed** instances
that the scanner reported the start (`request_scan_begin`, sent by `ScanController` when a scan starts) at
least `scan_time * config.scan_time_tolerance` ago. `register_scannable_instance(key, pos, id, reach=0, timed=false)`.
**Landmark surveys:** `ScanProps.attach_landmarks` gives every collision body under a landmark's holder
(`LandmarkBuilder.HOLDER_PREFIX + id`) a Scannable for ScannableDef `landmark_<id>` (instance key = that id,
timed, reach = landmark `clear_radius` + `scan_reach`); its `grants_log` is a `survey_<id>` log.

### Crafting — `world.crafting: CraftingService` (C)

`CraftingService.supports(station, required)` treats the recipe station as a minimum tier for
`hand`, `pod_fabricator` and `fabricator`, in that order. Other stations require an exact match.
The pod piece and machine keep their `pod_workbench` ids for saved worlds. The server resolves the
station from its entity and checks reach. Both the UI and queue use `duration(recipe, station)` with
`CraftingConfig.basic_time_scale`. Already queued jobs retain their stored duration.
The content registry's exact station lookup stays available for specialist processors.


`request_craft(recipe_id, station_entity_id=0, count=1)`, `check_craft(key, recipe, station, station_entity_id=0) -> reason`,
`get_available_recipes(key, station)`, `get_queue(key)`; server `server_enqueue(key, recipe, station, station_entity_id=0) -> reason`
(takes the inputs now, delivers after the adjusted duration), `server_craft(key, recipe, station) -> reason` (instant);
signals `craft_started/finished/failed`, `queue_changed(key)`. Queues are saved. Tunables: `CraftingConfig`.
**Fabrication prints:** the head job of a queue ordered at a station entity is announced by the host
(`_rpc_print`: station entity, recipe, player, duration, elapsed) to all peers and kept in `crafting.prints`
(`get_print_progress(entity_id)`, signals `print_started/print_finished`; clocks run locally from `elapsed`).
`FabricationPrint` (child `PrintBed` of `FabricatorMachine`, offset `print_bed_offset`) only draws it; delivery is
unchanged. Late joiners get running prints in `on_peer_ready`. One print per station at a time.
Station crafts take inputs from the backpack first, then from storage crates within `station_storage_radius`
of the station entity (`get_craft_sources`; crate piece ids = `CraftingConfig.storage_piece_ids`, which
includes the pod locker). The UI asks `request_station_stock(entity_id)` for the crate
totals (`station_stock`, `station_stock_received`), re-asked every second while a station panel is open.
**PDA visibility rule (UI only):** the crafting book and databank (`ui/components/pda_catalog.gd`) list only
*known* recipes: `requires_blueprint == ""` (standard) or `unlocks.is_recipe_unlocked(key, id)`. Locked ones
are hidden and only counted. Known items = inputs/outputs of known recipes plus what the player carries.
Every item has a picture (`icon_path`, drawn by `tools/icons/item_icons.py`) and a one-line `usage`.

### Story — `world.story: StoryService` (C)

`survey_count(key)` counts unique survey logs. Changes, snapshots and loads invalidate this cache.
`SurvivalService` derives personal bonuses from it and replicates the effective oxygen rate in
`o2_rate`. No additional player progression fields are needed in the save. For resource nodes, scan
validation checks the live instance, position and definition from the gathering service.


`has_log(key, log)`, `get_collected_logs(key)`, `request_collect_log(log)`, `server_grant_log(key, log)`;
signal `log_collected(key, log)`. Read markers: `is_log_read(key, log)`, `get_unread_logs(key, arc="")`,
`request_mark_read(log)` (server checks the player has it), signal `logs_read_changed(key)`; saved as
`story.read` and sent with the join snapshot. `get_collected_in_arc(key, arc)`, `count_in_arc(arc)`.
Logs with `arc == StoryService.SURVEY_ARC` ("survey") are landmark scanner readouts and `RELIC_ARC` ("relic")
Tender relic readouts; both (`StoryService.DISCOVERY_ARCS`) are listed in the PDA's Discoveries tab. A
`ScannableDef.log_sequence` grants its Nth log for the Nth distinct instance a player scans (relic nodes:
`ResourceNodeDef.scannable_id = "tender_relic"`, instance `node_<id>`; scanning also unlocks `bp_tender_mantle`). The
Discoveries tab (`ui/components/discoveries_panel.gd`). Log pickups are placed from `DataLogDef.spawn_poi/spawn_offset`.
Guided objectives (`ObjectiveList`, data `data/config/objectives.tres`) are not a service: progress is
derived on any peer from replicated state (`current_index(world, key)` = one past the furthest met
objective; kinds `item`/`blueprint`/`piece`/`log`). Nothing is saved or sent. The HUD shows this card only
once the pod directive chain is finished.
**Pod directives** (`world.story.directives: DirectiveService`, child node `Directives` of StoryService, which
forwards its hooks and saves it as `story.directives`): the first-steps chain, data `data/directives/*.tres`
(`DirectiveDef`, ordered by `order`, loaded by `DirectiveChain.load_dir()`; not in `Content`). Kinds:
`leave_air`, `blueprint`, `scan`, `obtain` (`items`, counted as max(carried, received while active)), `craft`, `build` (piece present in the shared world),
`consume` (`stat` the item must raise), `log`. Steps are strictly in order and complete only on the server from
service signals (`survival.stats_changed`, `unlocks.unlocks_changed/scan_completed`, `inventory.items_received/
inventory_changed/item_consumed`, `crafting.craft_finished`, `building.piece_placed`, `story.log_collected`); on each event the current
step is checked and any following steps already satisfied cascade. Per-player records `{done, progress}` keyed by
`player_key`; `shared` steps go into `team_done` and count for everyone (online players at once, others on join).
The owning client gets `_rpc_state(key, effective_done, progress, completed)` on join and on change. API:
`get_current(key)`, `get_current_index(key)`, `is_done(key, id)`, `is_chain_complete(key)`, `has_record(key)`,
`get_progress(key, def) -> Vector2i`, `get_item_progress(key, def, item)`, server `server_complete(key, id)`;
signals `directives_changed(key)`, `directive_completed(key, id)` (server + owning client). UI: `DirectivePanel`
(HUD line) and `DirectivesPanel` (PDA tab); the `show_hints` setting off hides the HUD line, the objective card
and their compass marker (the PDA tab still lists the directives). Text rule: the pod computer speaks (upper-case system lines), never the player.

**Wreck interior** (`world.story.wreck: WreckService`, child node `Wreck` of StoryService, saved as
`story.wreck`, optional key): host state for the power cell, the sealed hatch and the searched lockers.
Clients call `request_use(id)` / `request_cut(item_id)`; the host checks reach, life, carried items and
one-time loot, then sends the whole small state to everyone (and to late joiners). `WreckInterior`
(`game/environment/`) is the stateless scene part, built by PoiBuilder on every peer. Its solids are box
shapes generated with the model by `tools/blender/wreck_interior.py`; move a wall there, never in the
scene, and keep the constants of the two files equal. Its rooms are a shelter provider, building is
refused in its ways through (`blocks_way`), and resource nodes are pushed out of it (`node_keepout`).

**After the ending** (`world.story.aftermath: AftermathService`, child node `Aftermath` of StoryService, saved as
`story.aftermath`, optional key): once `story.route` is set the host finds spots with `StorySites.find()` (outside
POI clearings, rock zones, vents, nodes, flora and player pieces; level ground), saves them and publishes the whole
small state in one RPC; `AftermathView` builds solids and targets on every peer and meshes only with visuals.
Rules advance once per dawn (`dawn_index()`), at most `MAX_DAWNS` after an absence. `StoryService.story_circles()`
is the ground the story took (BuildService refuses pieces there), `get_markers()` what the map shows, and
`wildlife()` how the animals changed: CreatureService reads it in `spawn_rule()`, `temper()` and `alive_cap()`.
`GameEnvironment.heart_silent` stops the beat, its glow wave and the hums; nothing touches the sky.
**Discoveries change the world** (`world.story.changes: WorldChanges`, node `Changes`, optional key `story.changes`):
the host polls once a second for crew finds (`crew_found()`), so old saves catch up. The glowing pool and the stone
ring go ASLEEP > STIRRING (surveyed) > AWAKE (next dawn); a silent heart sends both back. Kills by people raise
`hunted`, which fades per dawn and sets `wary`. `StoryService.wildlife()` merges both child services.
**Side stories** (`world.story.traces: SideStories`, node `Traces`, optional key `story.traces`): the host places four
sites once with `StorySites.find()`, old worlds included, and saves them; doors, clamps and per-player pickups are one
small published state. The clamp window is a function of the world clock, so peers agree without extra RPCs.
It also stages the clues that replaced note text (`carrier`: the lit studs after the monolith is read). Every story site
goes through `StorySites.settle()`, which widens its search step by step. Test placement with visuals on: a headless
world has no plants (`get_flora_bases()` is empty), so spots are much easier to find there. `is_blocked()` catches solids
that no keep-out list knows (lone boulders, parked vehicles).

### Building — `world.building: BuildService` (D)
`check_place(key, piece, xform) -> reason`, `request_place(piece, xform)`, `request_deconstruct(entity_id)`,
server `server_place(piece, xform, owner="", state={}) -> entity_id`, `server_remove(entity_id, refund_to="")`,
`get_piece_node(entity_id)`, `get_pieces()`, `snap_transform(piece, xform)`, client placement mode
`begin_placement(piece)`, `cancel_placement()`, `is_placing()`; signals `piece_placed`, `piece_removed`.
Registers air + shelter providers with the World (inside an enclosed base = breathable + sheltered).
**Oxygen tethers** (`o2_tether` piece, `TetherNetwork`): a tether is active when it links (BFS, within
`tether_link_range`) back to the escape pod (`tether_pod_link_range`) or a foundation; active tethers make air
within `tether_air_radius`. Computed on every peer from the replicated piece registry (`is_tethered(pos)` is an
air provider, `is_tether_active(id)`), so no extra replication; cables are drawn locally.
`get_pieces_of(piece_id) -> [{id, pos, owner}]` and `get_piece_owner(id)` (every peer) feed the HUD compass
(beacons). `world.survival.get_backpack_positions()` likewise.
**Piece entity contract** (used by machines): root gets metas `entity_id`, `piece_id`; optional methods
`on_placed(world, entity_id)`, `serialize_entity() -> Dictionary`, `deserialize_entity(d)`, `on_removed()`.
**Escape pod fixtures** (the first home): on the first `on_peer_ready` of a world the host calls
`server_fit_pod()`, which places `BuildConfig.pod_fixtures` (`pod_locker` storage, `pod_workbench` basic fabrication
station, `pod_bunk` cot) in `environment.get_pod_transform()`'s frame, owned by `pod_owner` ("pod"). They are
ordinary pieces (spawner replication, saved with the rest; `"pod_fitted"` in the building save so it happens
once; older saves get them on load). `BuildPieceDef.buildable = false` hides them from the build menu and
rejects building and deconstructing them. `get_pod_fixtures() -> {piece_id: entity_id}` on every peer.

### Power & machines — `world.power: PowerService` (E)
`register_machine(m)`, `unregister_machine(m)`, `get_machines()`, `get_machine(entity_id)`, `is_powered(m)`,
`get_network_stats(m)`, `get_network_machines(m)`, `auto_tick` + `tick(delta)` (tests drive time with `PowerTestHelper.advance`);
signal `networks_changed`. `Machine` base (extends StaticBody3D): `machine_def`, `entity_id`, `powered`,
`progress`, `status_text`, `machine_tick(delta)` (server), `get_input_inventory_id()`, `get_output_inventory_id()`,
`get_info()` (UI). Output is pushed automatically into the next machine/storage within link range; state
(powered/progress/status) reaches clients through a per-machine `StateSync` MultiplayerSynchronizer.
Machines tick on the server every physics frame while the world runs, regardless of player distance.
Networks with `BatteryMachine`s: surplus charges them (up to `params.max_rate`), a shortfall is drawn from
them only if they can cover all of it (`_balance_batteries`); charge is `progress` x `params.capacity`.
`SignalArrayMachine` (the Act 1 finale) charges `progress` while powered; at 1.0 it stops drawing power and
grants `params.grants_log` to every online player each `params.grant_interval` (so late joiners get it).
Logs with `DataLogDef.auto_open` open the reader on the receiving client.
Base-building tech (docs/design/TECH_TREE.md): processors (`ProcessorMachine`: smelter, bioreactor,
chem lab, arc furnace) pick the first ready recipe of their `station`; `WindMachine` (height x biome x
`PowerConfig.wind_gust_curve` x storm), `GeothermalMachine` (only on a vent), `ChargerMachine` (a
`BatteryMachine` whose capacity is the power cells in its slots; whole cells flip `power_cell_empty` <->
`power_cell`). **Configurable machines**: `Machine.settings_text` (JSON, synced + saved as `settings`) holds
player choices; clients call `world.power.request_configure(entity_id, data)` -> `_srv_configure` (range
`PowerConfig.configure_range`) -> `Machine.server_configure(key, data)` -> `validate_settings()` (returns the
clean dict or `{"error"}`). Used by `AssemblerMachine` (`{"recipe"}`; ingredients from its input + crates
within `params.storage_radius`), `TransferLinkMachine` (`{"from", "to", "item"}` entity ids within
`params.reach`; moves `link_output_id()` -> `link_input_for(item)` at `params.items_per_second`) and
`SorterMachine` (`{"rules": [{"crate", "filter"}]}`, filter = item id / `cat:<n>` / `*`). The machine screen
shows these through `MachineConfigPanel`. Placement rules: `BuildService.check_place` ends with
`MachinePlacement.check` (geothermal needs `environment.is_near_vent(pos, radius)`; tests set
`world.power.vent_provider`). Models: `tools/blender/machines.py` -> `assets/models/power/<id>.glb`
("Model" + moving parts), animated by `MachineFx` (spin + glow while powered).

### Farming — `game/farming/` (machines under PowerService, no service of their own)
`FarmMachine` (extends `Machine`) is the base of `CollectorMachine` (water collector, no power), `GrowbedMachine` and
`GrowLightMachine` (the only powered one). Tunables: `data/config/farming.tres` (`FarmConfig`, `CropDef` per seed);
per-machine capacity/plots in `MachineDef.params`. The host simulates in `machine_tick`; replicated through the Machine
`StateSync` (`Machine._sync_props()` lets subclasses add properties: `water_pct`, `plots_view` = `"seed|stage"` per plot,
`lit`, `fed`). Requests are RPCs on the machine node itself (`request_collect`, `request_use(held_item)` ->
`_srv_*` -> `server_collect/server_use`, validating reach and that the item is in the caller's inventory). Dynamic prompts via
`FarmInteractable`. Saved by `serialize_entity` (`water`, `plots`, `fert_left`). Growth needs water > 0 and light
(grow light in range, else sky ray free of structures and sun >= `min_sun`).

### Creatures — `world.creatures: CreatureService` (G)
`request_attack(entity_id, item_id)`, server `server_damage(entity_id, amount, source_key)`,
`server_spawn(creature_id, pos) -> entity_id`, `server_spawn_group(def, pos, size)`, `server_remove(id)`,
`get_creature(id)`, `get_creature_nodes()`, `ai_enabled` (tests/bots); signals `creature_died(id, creature)`,
`creature_attacked(id, key, amount)`, `player_drained(id, key, amount)` (server).
Creatures damage players with `world.survival.server_damage(key, amount, "creature")` (after
`creature_damage()`); glimmer swarms drain oxygen with `server_apply_effects(key, {"oxygen": -x})`.
Creature-vs-creature bites use `server_damage(id, amount, "")` (no loot).

**AI layout.** `Creature` (node: sync, collider, movement `set_move/steer/can_stand`, `bite()`) runs a
server-only `CreatureBrain` picked by `CreatureDef.behaviour`; brains read `get_player_snapshots()`
(key, pos, sheltered, dead, speed, yaw, head pitch, flashlight — yaw/pitch/flashlight replicate from the owning
client's Player) and `get_creature_snapshots()` (entity, pos, `prey`/`predator`/`glow` flags from params),
both cached for `snapshot_interval`, and decide with the **pure** static functions in `CreatureAI`
(unit-tested). Tunables are `CreatureDef.params`; features switch on by the presence of a param.

| behaviour | brain | creatures | states |
|---|---|---|---|
| `passive_grazer` | `GrazerBrain` | drifter, lantern grazer | GRAZE/WANDER/FLEE; flees sprinters, hits and predators (`predator_flee_range`); herd members wander round `leader_id` |
| `night_predator`, `guardian` | `StalkerBrain` | stalker, wreck crawler | PROWL → STALK → CHARGE → POUNCE → BITE → BACKOFF; FLINCH (flashlight), WITHDRAW (hurt, heals, returns), RETREAT (dawn) |
| `ambusher` | `AmbusherBrain` | spire mantis, burrow maw | HIDDEN → UNFOLD (the tell) → strike → CHARGE (chase) → RETURN → HIDDEN |
| `swarm` | `SwarmBrain` | glimmer swarm | WANDER / SWARM (orbit a light, drain O2) / FLEE (swatted) / RETREAT (window over) |
| `titan` | `TitanBrain` | moss leviathan | GRAZE / ROAM between far waypoints in its biome; stomps anyone `underfoot_radius` under it |

Stalker tactics: it holds a ring at `stalk_distance` round its target and slides round it toward a goal
bearing relative to the target's facing (`ring_dir`, `stalk_goal_angle`); it charges once it is
`attack_angle` off the target's front (or after `stalk_patience`). Stalkers on the same target
(`hunters_of`) split roles with `pack_role`: the lowest id feints from the front (charges, breaks off at
`feint_break_dist`), the rest flank. In a flashlight cone (`in_flashlight`: range/half-angle params, yaw +
head pitch) it flinches (cooldown `flinch_cooldown`) and backs out, circling the other way; a committed
charge inside `pounce_range` doesn't stop. With no player in range it hunts `prey` creatures. Lamps and
shelter still keep it out (`avoid_shelter`).

**Spawning.** The director (every `director_interval`) despawns creatures beyond `despawn_distance`, then
for each def whose time rule is open (`spawn.time` day|night|any — storms count as night — plus optional
`spawn.window` [from, to] time of day, may wrap) spawns up to `max_alive` (scaled by `players_per_extra`)
under the global `max_creatures`, at a point `min_dist_from_players`..`params.spawn_max_dist` from a player
(or round `params.poi`) whose biome is in `spawn.biomes` (empty = anywhere; `spawn.attempts` tries).
`params.group_min/max/group_radius` spawn a family led by the first one (followers also obey
`spawn.biomes` and keep out of shelters, `follower_attempts` tries each). Only `params.persist` creatures are
saved (drifters, lantern grazers; optional `leader` field, old saves load leaderless); predators respawn.
Wreck crawlers (`guardian`) spawn round a POI and only target players within `params.leash` of home.

**Presentation (client side).** `CreatureVisuals` animates from the replicated `anim` (`CreatureAI.Anim`:
IDLE, WALK, RUN, ATTACK, DEAD, STALK, POUNCE, FLINCH, HIDDEN, EMERGE — append only). Stalkers load
`assets/models/creatures/stalker.glb`: a mesh generated with TRELLIS (source in
`assets/models/creatures/source/`, ignored by Godot) and rigged by `tools/blender/stalker_rig.py`, which finds
the legs from the mesh and writes a skeleton (Spine0..2, Neck, Head, Tail0..N, Leg<i>_Upper/Lower) plus an
emission map for the cyan spines. Bones are posed procedurally: tripod gait with knee lift, tail wave,
breathing, idle head turns and sniffing, a low crouch while stalking, the pounce leap, a flinch (lit or hit)
and a death collapse. Every other kind has a `CreatureShape` (`game/creatures/shapes/`, picked by id, else
by behaviour) that drives a **part-animated model**: `CreatureModel` loads `assets/models/creatures/<id>.glb`
(or `params.model`), built by `tools/blender/creatures_models.py` (vertex colour = albedo x baked AO, alpha =
glow mask; triangle budgets 6k, leviathan 15k). Model contract: metres, -Z forward, origin = the creature's
origin (ground at y = -hover), animated parts are nodes named as listed at the top of each shape (Leg0..,
Head, Tail, Claw0_Pincer...) with their origin on the joint; nodes ending in `_Clear` draw translucent;
textured meshes (an image-to-3D replacement) keep their material. The wreck crawler is such a TRELLIS mesh,
cut into parts by `tools/blender/crawler_parts.py` (legs found from the mesh, overlapping faces at each cut,
baked vent glow map). Missing parts get empty stand-ins, and a
missing model falls back to the shape's procedural placeholder, so any .glb can be dropped in. One material
per creature (`creature.gdshader`) carries the night glow and the hit flash. A hidden spire mantis draws only
the badlands rock spire (flora mesh + the environment's shared material, `CreatureShape.use_environment` ->
`GameEnvironment.get_flora_material`) and bursts out of it when its replicated anim leaves HIDDEN. Glimmer swarm motes are one MultiMesh of additive camera-facing quads whose
on-screen size is clamped (`swarm_mote.gdshader`: readable far away at dusk, bounded overdraw up close).
`night` passed to the visuals ramps through twilight (sun elevation), not just day/night. Disguised ambushers show
`params.hidden_prompt` instead of "Attack". `CreatureSounds` gives each creature a voice (`params.voice` or by
behaviour): synthesized one-shots (cached, no asset files) for distant stalker calls, stalking clicks, the
charge shriek, the flinch hiss, mantis clacks, the maw's rumble and roar, the swarm's shimmer loop and the
leviathan's moan and footfalls, plus the library's hit/growl/chirp.

### Survival — `world.survival: SurvivalService` (A)
`get_stats(key) -> {health, max_health, oxygen, max_oxygen, hunger, thirst, dead, well_fed}`, `get_local_stats()`,
`is_dead(key)`, server `server_damage(key, amount, cause)`, `server_apply_effects(key, effects)`,
client `request_respawn()`; signals `stats_changed(key, stats)`, `player_died(key, cause)`, `player_respawned(key)`, `respawn_point_set(key, cot_id)` (owner + server). `anyone_died(key, cause)` fires on every peer. World difficulty: `world.info["difficulty"]` ("normal" | "relaxed", set at creation); `is_relaxed()`, server `creature_damage(amount)`, `oxygen_seconds(o2)` (HUD).
Also `request_recover(backpack_entity_id)`, server `server_respawn(key)`, `server_tick(delta)`/`time_scale` (tests), `get_backpack_ids()`; `request_set_respawn(cot_id)` (must stand by the cot) and server `get_respawn_position(key)` (beside that cot while it stands, else the pod; saved as `spawn_cots`); tunables in `data/config/survival.tres`. Oxygen drains unless `world.is_breathable(pos)`; capacity = base + `inventory.get_equipment_stat(key, "o2_capacity")`.
**Hazard zones** (server, in `server_tick`): within `vent_heat_radius` of a thermal vent (`environment.is_near_vent`)
health drains `vent_heat_damage_per_s` x (1 - `get_heat_resist(key)`), death cause `"heat"`. Heat resist =
1 - (1 - equipment stat `heat_resist`, clamped 0..1) x (1 - `heat_guard_resist` while the stats timer `heat_guard`
from a thermal tonic runs; saved). Outside breathable air in a `thin_air_biomes` biome (barrens) oxygen drains
`thin_air_o2_drain_mult` faster, eased toward 1x by equipment stat `thin_air_resist`. Active hazard ids ride in
the owner's stats snapshot (`"hazards"`, not saved) with `"heat_resist"`; the HUD shows `hazard_lines(stats)`
("Extreme heat", "Extreme heat (60% shielded)", "Thin air").

### Players — `world.players: PlayerService` (A)
`get_local_player()`, `get_player_node(peer)`, `get_player_by_key(key)`, `get_all_players()`,
`server_teleport(key, pos)`; signals `player_spawned(p)`, `local_player_spawned(p)`, `player_despawned(key)`.
Pings (T): `request_ping(pos)` → server `server_ping(key, pos)` (alive, within `ping_max_distance`, rate
limit) → `_rpc_ping` to all peers → `pings` / `get_active_pings()` (transient, not saved; expire after
`ping_lifetime_s`), signal `pinged(key, pos)`; the compass and a local beam show them.
Suit colour (a networked per-player *setting*, not world state): the profile's `Settings` "suit_color"
(a `SuitPalette` id) is sent by `request_suit_color(id)` when the local player spawns and whenever the
setting changes → server `server_set_suit_color(key, id)` (palette ids only) → `_rpc_suit_color` to all;
`on_peer_ready` sends the whole `suit_colors` dict to the joiner. Not saved with the world (each player's
profile re-sends it). `get_suit_color(key)` / `color_of(key)` (stable per-key fallback until known), signal
`suit_color_changed(key, id)`; remote avatars (`AstronautModel.set_suit_color`), compass, map and pings use it.
`Player`: `peer_id`, `player_key`, `display_name`, `is_local()`, `held_item_id`, `selected_slot`,
`input_locked`, `get_aim_target()`, `get_aim_origin/direction()`, `use_primary()`, `move_with_input(...)`;
signals `aim_target_changed(interactable)`, `selected_slot_changed(i)`, `footstep(surface)`; local `stamina`, `crouching`.
First-person hands (local player only, client-side, nothing networked): `Player.get_viewmodel()` → `Viewmodel`
under the camera holds the item model in a gloved `ViewmodelArm` (left arm too for two-handed profiles).
Item → `ViewmodelProfile` via `ViewmodelConfig` (`data/config/viewmodel.tres`: item id, then `tool_kind:tier`,
`tool_kind`, category, default). `use_primary()` asks the viewmodel for the use motion and applies the
`Interactable.use` after the profile's `hit_delay()` (the pick lands with its strike); `consume_selected()`
sends `request_consume` when the food reaches the visor. Viewmodel materials are duplicates with
`fov_override` (own FOV) and `z_clip_scale` (drawn over nearby walls); new held models get this for free.
Profiles with `hold_style` "palm" or "side" take the item's seat and each digit's curl from `ViewmodelGrips`
(`data/config/viewmodel_grips.tres`, measured by `tools/fit_grips.tscn`; rerun it after changing an item model,
a grip or the arms). Items without a fit are placed from their bounding box.

### Time — `world.time_service: TimeService` (F)
`get_time_of_day()` (0..1, 0.5 = noon), `is_night()`, `get_clock_string()`, `day`, server `set_time(t)`;
signals `phase_changed(is_night)`, `day_changed(day)`. Sleeping: `request_sleep(cot_entity_id)` (server checks
night, cot, distance, alive); when all living players sleep the clock jumps to `config.wake_time`; signal
`sleep_changed(sleeping, needed)` on every peer.
Weather: `storm: StormCycle` (CLEAR → WARNING → STORM, host-driven from `time_config` Weather group, sent to
joiners in `on_peer_ready`), `is_storm()`, `get_o2_drain_mult()` (read by SurvivalService outside air), server
`server_set_storm(phase, seconds)`; signal `storm_changed(phase)`; `environment.set_storm(amount)` drives the fog.

### Environment — `world.environment: GameEnvironment` (F)
`build(seed, terrain_version)`, `get_height(x, z)`, `get_normal_y(x, z)`, `get_rock_zones()`, `get_spawn_point()`, `get_poi(name)` (`crash_site`, `pod`, `grove`,
`ore_field`, `cave`, `artifact`, `aft_section` + the landmarks), `get_poi_names()`, `get_landmarks()`,
`get_landmark_spec(id)`, `get_night_glow()` + signal `night_glow_changed(amount)`, `set_time_of_day(t)`, `is_in_pod_air(pos)`, `is_in_wreck_air(pos)` (the air provider: pod + aft section pocket), `get_world_size()`,
`apply_graphics_preset("low"|"medium"|"high")` (also follows the `graphics_preset` setting; see ADR 0008).
`get_pod_transform()`: the escape pod's frame on its cabin floor (origin on the floor, +Z out of the hatch,
towards the crash site, +Y out of the floor: on terrain version 3+ the crashed pod is rolled `pod_tilt_deg`
onto its -X side, so fixtures placed in this frame tilt with it); `get_spawn_point()` is inside the cabin.
`is_in_pod_cabin(pos)`: inside the pod (a shelter provider, registered by SurvivalService). `get_pod_crater(x, z)`: the crash crater / skid furrow height offset (0 outside it). Pod sizes live in `environment_config.tres`
(`pod_inner_radius`, `pod_air_radius`, `pod_floor_height`, `pod_clear_radius`).
**Hard-surface prop models** (`tools/blender/hardsurface.py`, `pod.py`, `wreckage.py` -> `assets/models/props/`):
the pod, its fixtures and the crash-site wreck. Contract: vertex colour = sRGB albedo x baked AO (alpha = glow
mask), UV = (roughness, metallic), UV2.x = weathering (1 outside .. 0 indoors); drawn with
`shaders/prop.gdshader`, which adds triplanar grime, scratches and height-based scorch scaled by UV2.x. An object
named `Collision` is a low-poly trimesh used for physics only, `Glass` is drawn with the glass material,
`V0..Vn` are variants of one kind. `PropModel` loads them (static `load_meshes`, `collision_shape`, `material`)
and is also a node for piece scenes; `PoiBuilder._prop()` places them in the world (collision on every peer).
Palette and surface values come from `tools/blender/livery.py` and `Livery` (same numbers, `test_livery.gd`; rules in
`docs/design/ART_LANGUAGE.md`). `EnvMaterials.set_night_glow` also passes the night to the shared prop, salvage and
vehicle materials (`set_night`), whose daylight shade lift fades with it. Stations built in code (`StationGeometry`,
`Recycler`) use the same prop material; `Machine.powered` swaps it for the unlit one.
The `render_scale` setting (0 = Auto = the preset's `scaling_scale`, else 0.5..1.0) overrides the preset's 3D
resolution live (`GraphicsPresets.apply_render_scale`; FSR 1 below native, the UI is never scaled).
Generation is deterministic from the seed on every peer, so terrain/flora are never replicated.
**Terrain** (`get_height` is the single source of truth: collision, meshes, flora, rocks, nodes and creatures all
sample it). World info carries `terrain_version` (`GameEnvironment.TERRAIN_VERSION`, set by `World.configure`;
saves from before schema 2 are migrated to `LEGACY_TERRAIN_VERSION` = 1, the plain rolling noise, so existing bases
are not buried). Version 2 layers per-biome landforms (`EnvironmentConfig` "Terrain features": hills, ridges,
terraced mesas, gated canyons, hummocks, jagged outcrops) over the base noise; they fade to zero around every
POI pad / clearing (`feature_poi_blend`) and along the invisible routes (`feature_path_blend`), so POIs stay flat and
the crash site connects to every POI on walkable ground (tested by a slope-limited flood fill). The landform
biome weights come from a coarse cached grid, so get_height stays cheap. Version 3 adds the pod's crash site
(`_pod_crater`, config `pod_crater_*`, `pod_furrow_*`, `pod_bow_berm`): a tilted bed under the pod, a skid
furrow with soil berms behind it and a crescent of bulldozed soil ahead; `tools/blender/pod.py` mirrors those
numbers to seat its soil heaps and slumped ramp. Version 4 (`PLATEAU_TERRAIN_VERSION`) shapes each mesa tier by
distance in from its own noise contour (noise above the tier level over the noise gradient, `_mesa_profile`,
config `mesa_cliff_width`, `mesa_tier_step`, `mesa_rim_profile`), so tops are flat plateaus with crisp rims and
cliffs are an even width whatever the noise does; v3 saves keep the noise-valued terraces. Changing generation in a way that moves
the ground under saves means bumping `TERRAIN_VERSION` (and keeping the old path).
**Thermal vent fields** (`VentFields`, `vent_config.tres`): a few fields deep in the badlands, from their own seeded
RNG after the landmarks, clear of POIs/landmarks/routes; no collision and no height change. Data on every peer
(`get_vent_sites()`, `get_vent_fields()`, `is_near_vent(pos, radius)`; machines such as a geothermal tap use it);
clients add scorched ground, vent mouths with a molten glow and steam (`PARTICLE_GROUP`, follows the preset).
Each field centre is a decor exclusion (no flora, grass or rocks).
**Rock formations** (`RockSpec` list in `environment_config.tres`, built by `RockScatter` after the landmarks):
FIELD clusters, CLIFF dressing on steep faces, SCREE at their feet, LANDMARK arches. Solid kinds get collision
(layer 1, also headless; convex hulls, trimesh for arches) and are listed by `get_rock_zones()` (GatherService
pushes resource nodes out of them); decoration-only kinds are client-only and scaled by the preset's
`rock_detail_density`. MultiMesh per (cell, kind, variant) with visibility ranges; `rock.gdshader` tints each
instance by biome (custom data) and adds world-height strata that match the terrain's cliff rock.
**Biomes** (`BiomeMap`): `get_biome(x, z)` / `get_biome_id(x, z)` (`meadow`, `grove`, `badlands`, `barrens`) /
`get_biome_weights(x, z)` (crisp: gameplay) / `get_biome_blend(x, z)` (soft: visuals; the crisp weights blurred
over `biome_blend_radius` on a cached grid and domain-warped, same dominant biome). Each biome is anchored at a home POI (crash site, grove, ore field, cave) and also
appears in noise-driven patches. Soft blend weights feed the terrain colours (vertex colour G/B/A; the shader also breaks the band into
noisy interlocking patches), flora density (`FloraSpec.biome_density`), pebble/rock tints and the ambience mix;
the crisp weights feed landforms, rock density and resource placement (`NodeSpawnRule.biome`; such rules are appended at the end of
`gathering.tres` so older worlds keep their node ids). The UI toasts "Entering the …" via `BiomeWatch`.
Where two home cores overlap (the ore field can be < 100 m from the crash site) the nearer home owns the core
(`biome_core_margin`). `TerrainBuilder.chunk_arrays()` is a pure function (tested headless): vertex colour
R = 0 (unused), G/B/A = grove/badlands/barrens blend weights.
**Routes** (`get_path_segments`, `get_path_mask`): straight lines from the crash site to the POIs. They are not
drawn; they keep the ground gentle, solid rocks off (`is_clear_for_decor`) and small flora a little sparser
(`is_clear_for_decor(x, z, margin, soft_routes = true)` keeps `route_flora_keep` of it).
**Worn trails** (`GroundWear`, child node of TimeService so world.tscn is untouched: `world.time_service.wear`;
tunables `ground_wear_config.tres`): a wear map of `cell_size` (2 m) cells, 0..1 each. Host: every
`sample_interval_s` each living player's position is sampled; grounded movement (feet within `ground_tolerance`
of `get_height`, speed between `min_speed` and `max_speed`) adds `wear_per_meter x (1 - wear)` per metre along
the way (bilinear splat; x `sprint_mult` at sprint speed); `decay_per_hour` slowly erodes it. Clients mirror the
quantized levels (0..255): the whole map zstd-compressed in `on_peer_ready` (TimeService forwards), then sparse
`(indices, levels)` updates of changed cells every `broadcast_interval_s`. Read on any peer with
`environment.get_wear(x, z)` (bilinear) and signal `environment.wear_changed(area: Rect2)` (grass/flora thin out).
Visuals: an R8 `wear_map` texture (re-uploaded at most every `gpu_upload_interval_s`) the terrain shader blends
towards worn soil with noisy edges (`wear_visible` range). Saved inside the `time` save data as `wear`
(`{version, cell_size, size, data: base64(zstd(u16 image))}`; a different grid or a missing key = no wear).
**Landmarks** (`LandmarkSpec` list in `environment_config.tres`, built by `LandmarkBuilder`): `monolith`
(meadow), `ruin_ring` (barrens), `fossil` (badlands), `geyser_field` (barrens), `glow_pool` (grove),
`lost_pod` (anywhere). Each is placed from its own RNG (`hash(seed, landmark_seed_salt)`) *after* the
original POIs and the biome map, at the spot deepest in its biome within its distance band from the crash
site, away from other POIs and footpaths; it adds a terrain pad, a POI and a decor exclusion, and collision
(layer 1, also headless). Append new specs at the end so older worlds keep theirs. A spec with
`max_surround_rise` prefers spots the ground around does not tower over (the lost pod, so it is not hidden in a
hollow); a negative `pad_depth` raises its pad into a low mound. The ancient structures share a look: black
stone with teal light seams that glow brighter at night. The lost pod is `assets/models/props/lost_pod.glb`
(`pod.py --only lost_pod`), drawn with the prop shader like the survivors' pod.
**Heartbeat** (`Heartbeat`, `heartbeat_config.tres`, story motif): every `period_s` (41) seconds of world time a
glow wave leaves `origin_poi` (the monolith, else the crash site) at `wave_speed`. Timing is a pure function of
`TimeService.get_world_seconds()` (= (day - 1 + time_of_day) * day_length, replicated with the clock), which
TimeService pushes every frame via `environment.set_world_clock(s)`, so every peer pulses together without an
RPC. API: `pulse_phase()` (0..1 at the origin, 0 = beat), `pulse_period()`, `pulse_strength_at(pos)` (0..1 wave
strength passing there now), `get_heartbeat_origin()`, `get_world_clock()`, signal `heartbeat(beat)` (every peer,
also headless; once per beat, never repeated by a client clock correction). Visuals: shaders that
`#include "heartbeat.gdshaderinc"` get one `pulse_time` uniform per frame while a wave is out
(`EnvMaterials.set_pulse_time`); other systems register their own such materials with
`environment.follow_heartbeat(material, gain)` (GatherService does for node models). `HeartbeatFx` (clients)
plays the thump and lifts dust when the wave reaches the camera, and runs the landmark hums.
**Graphics presets** (`presets/*.tres`, `GraphicsPresetData`) also set shadow cascades (`shadow_splits`), flora
shadows/fade, `mesh_lod_threshold` (imported models have auto LODs), SSAO quality, the volumetric fog grid, and
the sky (`sky_twinkle`: the High-only `sky.gdshader` uses TIME and re-filters the radiance map every frame; Low and
Medium use `sky_static.gdshader`, updated every `sky_update_step` of the day). `environment.graphics` holds the
active preset and `graphics_applied(data)` fires on every change: systems with their own visuals scale with it
(resource nodes: `GatherConfig.draw_distance` x `flora_visibility`, shadows by `node_shadows`).
**Size-based culling** (`DetailCulling`): small decor stops drawing beyond bounding radius x
`detail_range_per_metre` (clamped to `detail_range_min`, unlimited past `detail_range_max`; 0 = off, High). Used
for POI decor (`PoiBuilder`), scannable props, log pickups and creatures (which also skip their per-frame pose
update while out of range). Call `DetailCulling.follow_preset(world, roots)` for new client-side decor; nodes
that set their own `visibility_range_end` (MultiMesh flora/rocks) are left alone.
**Ground cover** (`GrassField`, clients only, no collision or networking): a pool of chunk
`MultiMeshInstance3D`s (`GrassConfig.chunk_size`, one draw call each, frustum-culled) is moved over the
world-aligned chunk grid around the camera; chunks share a dense (near) and a sparse (far) lattice MultiMesh,
so blades never swim. `grass.gdshader` jitters each clump from a hash of its lattice point, plants every blade on
the terrain's exact triangles (height grid texture, `ground.gdshaderinc`), picks the biome look and density from
the `GrassMask` texture (R density, G/B/A biome weights; baked from biomes, slope, footpaths, rock zones, decor
exclusions, the crash site and flora bases), fades blades out by distance and bends them in the shared wind
(`wind.gdshaderinc`, also used by `flora.gdshader`; `EnvMaterials.setup_wind` / `set_wind_storm`). Foundations
clear the grass via `BuildService.piece_placed/piece_removed`; worn ground thins it through an optional
`GameEnvironment.get_wear(x, z)` (0..1, polled around the camera). Presets: `grass_density`, `grass_radius`,
`grass_shadows`; `GrassField.budget()` gives the worst-case clumps/chunks per preset (tested).
Flora bases blend into the ground colour (`FloraSpec` base_* fields, the same `ground.gdshaderinc`) and are
planted with `FloraScatter.grounded_transform` (slope lean, tilt jitter, height jitter, sink).
**Look**: `SkyDirector` drives sun/moons, sky-tinted ambient, exponential fog with aerial perspective and
sun scatter, volumetric fog (Medium/High), AgX contrast and saturation from `sky_config.tres`. Graphics
presets also switch the terrain shader's bump/glint detail (`terrain_detail`, off on Low) and scale the
ambient particle systems in `GameEnvironment.PARTICLE_GROUP` (smoke, geyser plumes).

**Plants, ores and crops** (`tools/blender/organic.py` toolkit; `flora.py`, `nodes.py`, `crops.py`). Vertex colour =
sRGB albedo x AO (alpha = glow), UV.x = sway weight, UV.y = line phase: `flora.gdshader` darkens a thin groove at
every half-integer (gills, ribs, veins), so lines cost no triangles. Meshes are named `V0..` per variant, and the
variant count decides what grows where, so never change it. Stones add `F0..`, a simple far mesh per variant:
`FloraScatter.load_model_meshes` skips them unless asked, and `ResourceNode.set_draw_distance` swaps them in at
`GatherConfig.far_model_distance`. Crops are `assets/models/crops/<seed item>.glb` with `S0..S3` (one mesh per
growth stage), drawn with the wild plant's shared material from `GatherService.model_material(id)`.
**Mountains.** Version 5 (`MOUNTAIN_FOOT_TERRAIN_VERSION`) only changes the raised edge, the outer `rim_margin` metres:
`_mountain_foot` builds scree, a rock face too steep to stand on all the way round, and shoulders (config group
"Mountain foot"). Ground, POIs and nodes inside are identical to version 4. `TerrainBuilder` adds `EdgeGuard`, four
invisible walls on the map's edge for every version, on layer 5 (creature): players collide with it, the horizon
giant's sight ray, building and animals' feelers do not. `TerrainBuilder.heights` is always the real ground;
`drawn` is what the chunks show and differs only in worlds before version 5, high on the edge and only where it is
too steep to stand (`_soften_old_edge`). Behind the edge stands `MountainRange` (clients only, no collision, no
shadows, no per-frame work): 8 sectors of one ring, whose shapes and fine relief were eroded offline by
`tools/terrain/backdrop_range.py` (one strip per biome in `assets/textures/terrain/range_*.png`; its constants
must match `mountain_range.gd`). It bends its inner rows to the edge of whatever terrain version is there. It is
not gameplay: changing it never moves the ground. Rock colours of both are in `range.gdshaderinc`.

### Audio (F + lead)
`Sfx.play_3d(parent, id, pos)`, `Sfx.play_ui(node, id)`, `Sfx.stop(player)`; ids are in
`assets/audio/sound_library.tres` (no-op headless). `AudioDirector` (in the environment) runs the day/night bed and
one loop per biome (`ambience_config.tres`), crossfaded by `get_biome_weights()` at the camera and scaled by day/night.
All sounds are synthesized by `tools/audio/generate_sounds.py` (deterministic; it also writes the library).
`WorldAudio` (child of every World) turns service signals into local sounds: footsteps, gather hits, pickups,
crafting, building, scans, hurt and the low-oxygen beep. New sounds: add a `SoundDef` to the library, then
either call `Sfx` from presentation code or add a handler in `WorldAudio`. Never play sounds from server logic.

### World helpers
`world.wants_visuals()` (false headless and when `session.visuals_enabled` is off, which NetTest does):
check it before building meshes, cameras or sky. `World.of(node)`, `request_ui(kind, data)` + signal `ui_requested(kind, data)` (local only: gameplay asks
the UI to open `"container"`, `"machine"`, `"crafting"`, `"log"`, `"build_menu"`, `"message"` screens), `world.is_server()`, `new_entity_id()`, `make_entity_container(name, spawn_fn)`,
`register_air_provider(fn)`, `is_breathable(pos)`, `register_shelter_provider(fn)`, `is_sheltered(pos)`,
`register_light_provider(fn)`, `is_lit(pos)` (glow lamps), `is_safe_from_creatures(pos)` (sheltered or lit),
`get_height(x, z)`, `get_local_player()`.

### Interaction (core)
`Interactable` node next to a collider: `prompt`, `use_prompt`, `max_distance`, `target_id`; signals
`interacted(player)` (E) and `used(player, item_id)` (primary, repeats every `ItemDef.use_interval`).
Signals fire on the **local client only**; handlers call `request_*`. The local `Player` aims with a
ray (mask: world, structure, interactable, creature) and calls these.

### Networking (core + I)
`Transport` (`host(opts)`, `join(target)`, `poll()`, `close()`, `get_join_info()`, `supports_invites()`,
`invite_friends()`, signals `host_ready(join_info)`, `join_failed(reason)`, `peer_ready(peer)`),
`TransportFactory.create("offline"|"enet"|"steam")` (null when Steam is unavailable).
`Session`: `start_solo/start_host/start_client/shutdown`, `players`, `get_player(_by_key)`, signals
`connected`, `connection_failed(reason)`, `disconnected(reason)`, `player_joined/left(info)`.
`SteamTransport` (I): hosts a friends-only Steam lobby tagged with `SteamConstants` metadata (game + protocol),
connects through `SteamMultiplayerPeer`; `get_join_info()` is a lobby code (`LobbyCode.encode/parse`, `LF-XXXXXXX-C`),
`invite_friends()` opens the overlay, `find_lobbies()` lists friends' lobbies. `Platform` (autoload) initialises
Steam if the GodotSteam addon is present (duck-typed: `Engine.get_singleton("Steam")`), supplies identity
(`steam:<id>` or `local:<uuid>`), and emits `lobby_join_requested(lobby_id)` for overlay joins and
`+connect_lobby`. Tests use `FakeSteam`; see ADR 0002.

## Physics layers

1 world (terrain, rocks) · 2 player · 3 structure (build pieces, machines) · 4 interactable (resource
nodes, pickups, logs) · 5 creature · 6 placement ghost (never collides).

## Testing

- GUT 9.7.1 (`tests/`), run headless with `tools/run_tests.sh`.
- `tests/helpers/net_test.gd` (`NetTest`): `start_host()`, `join_client(host, key)`, `eventually(cond)`;
  real ENet over localhost, sessions in one process, throwaway save dir.
- `tests/integration/` holds the multiplayer smoke test and the bot playthrough.

## The Last Crossing

StoryService derives the world decision from saved log IDs. The solo player or local host calls choose_route after the array reply. The host checks the three optional records across collected logs before accepting the second car. Each peer receives its own ending record through the existing log replication path. Rejoining players get the route in their snapshot. No new save fields are required.

GameUI owns a SceneTree pause only during solo reading, map and pause screens. Machine panels run in real time. SurvivalService separates breathable shelter from outdoor filtering. The latter refills a tank slowly and leaves the hatch progression event intact.

BuildPlacer.extend_edge offsets grid previews before the existing snap and validation steps. Each request still passes through the server inventory, collision and range checks. StructurePiece groups fixed opaque boxes into one indexed mesh per kind. Glass and moving doors retain separate materials and transforms.

## Survey update

The host samples each player's position every 350 ms and stamps a 45 m radius on a 128 × 128 grid at default world size. StoryService serializes the grid as base64 per player. A joining player receives their own grid and reliable cell updates when new terrain is uncovered. Map visibility is a presentation choice. The authoritative host performs no map rendering. The local chart composites terrain only on open or while visible with new survey data.

The build catalog uses one 1536 × 1792 atlas. Run tools/render_build_catalog.tscn with a windowed Godot editor or runtime to regenerate it and the ID table after changing models. The current atlas has 39 portraits in six columns. The renderer derives the row count from the number of pieces.

MainMenu creates a Descent canvas for Start World. Scene resources preload on a background thread. Main-thread builders report bounded progress to the canvas between batches. It pumps window events and presents the 2D layer, then restores 3D and fades out on the first rendered world frame. The loading overlay is absent during headless tests and command-line quick starts.


## Salvage update

SalvageModel bakes vertex colors, normals, surface UVs and a finish selector in UV2.x into one cached indexed mesh per wreck. ScanProps owns the original interaction and collision. The shader reuses PropModel's noise and animates the reader strip without per-frame scripts.

FieldStation shares a fixed chassis and moving head per machine design. Power and healing use the machine network on the host. MapScreen queries powered relays while open, filters live deposits through the personal survey and reuses the ordinary waypoint signal.


## Foundation update

The save service stages writes next to the target, checks the write and length, rotates readable backups and renames the temporary file over the current save. The world selector can restore a dated copy into a different directory. This is a file-level safeguard and does not validate every subsystem payload.

Crafting jobs use authority-issued session tickets for cancellation. Reload creates fresh tickets. The host checks ownership and backpack capacity before removing a job. Favorites are local profile settings.

Mineral buckets follow the gathering layout. The foundation index follows placement and removal. Power groups use a local neighbor search at the maximum link radius before the exact distance check. Solo maps redraw on view or survey changes. Live markers refresh at 10 Hz.

For a fixed-seed stress scene run `godot --disable-vsync res://tools/field_bench.tscn -- --stress --samples=180 --quality=medium`. Compare identical settings and hardware. The final pass adds 96 machines, foundations and 12 grazers in a dust storm. Headless runs verify setup only.

Run `godot --headless res://tools/bake_rock_hulls.tscn` after editing solid rocks. The resource in game/environment/rock_hulls.res stores the original simplified convex hulls by geometry hash. Unrecognized geometry still uses the runtime simplifier. Path bounds filter only the local terrain fade. Full distance queries remain available for gameplay.


## Reclaim update

The builder checks placement bounds against the hatch and registered pickups and props before accepting a player request. Restore and scripted spawning bypass player placement checks. Recovery leaves overflow in the original container.

Combined jobs reserve ingredients once. The host recalculates the plan for the requesting player and rejects changed input costs. Each ticket saves the actual paid materials and final outputs with any surplus. Old queues fall back to recipe defaults. The active job cannot be displaced. Clients can only move waiting tickets in their own queues.

The recycler has one manually loaded input and four output slots. Data defines batch quantities and returns. It checks capacity before drawing power and again before consuming input. Its visible press follows replicated progress.

## Research update

ResearchScreen builds its branches from live blueprint gates. The client sends only a study ID to PowerService, which checks distance and identity. ResearchTerminal resolves the specimen on the host and uses the existing per-player unlock record. StationGeometry batches static and moving parts separately. Machine.visual_step accumulates cosmetic time for a single visual driver per machine. PowerService simulation never uses this clock.

## Hearth update

CreatureService assigns a single nest position and a slot to every member of a new lantern grazer group. Optional fields nest and slot in the existing creature record carry the same data into the spawner on reload. The first follower is the juvenile. An absent slot keeps the prior behavior. Client visuals share one ground mesh per home and release it when the last member leaves. Territory spacing applies to the population director. The normal distance despawn rules still apply.

GrazerBrain on the host checks immediate threats before transient stimuli and daily travel. Powered sources share a half-second position cache. The route uses the existing steering and terrain constraints. A blocked path pauses before another attempt. Poses travel through the existing replicated animation value. Join with the same game build for the additional pose IDs.

## Wildlight update

A creature carries a Scannable with a wild entity key. The local scanner extends its existing ray to 14 m and keeps normal use distances for all other targets. The host resolves the living entity on both scan requests, including scanner possession, current position and a timing check at completion. A single bio species key is recorded in the existing unlock arrays. The guide reads the local counts and displays regions from a static atlas.

The vertex color channel carries bind-space pigments. The imported UV, normal and emission maps remain available. Per-animal materials receive the local spawn palette. Moving across a boundary does not change a coat.

Verge is built only on visual clients. It selects the two nearest eligible instruments at night and reuses shadowless lights. The ground relative ribbonwing patch updates its instance transforms when crossing 10 m cell boundaries or changing particle density. A single shared mesh uses shader motion. Neither system affects physics, shelter, AI, saved state or replication.

## Relay update

The console uses the existing PowerService configuration RPC. The server verifies player distance and identity, derives the center from the machine, checks ownership and sends the report only to the operator. Reports are requested once per second while open. The grid defines production scope. A 24 m sphere defines the shared crate summary and owner-only structural paint. Pod fixtures are excluded.

The existing per-entity state dictionary optionally contains coat, two six-digit RGB values followed by a roughness preset index. An absent key retains the original material. Clients take the current paint set from the host, including on late join. Each finish shares one shader material across shells. Glass keeps its own material.

Weather Station samples outdoor air at the mast every half second while powered. Its timer includes the warning phase. Ambient drift uses two client-side MultiMeshes with shader motion and preset-dependent instance counts. Headless simulation skips them.

## Haven update

BuildService checks living avatars near sensor doors on the host every 0.15 simulation seconds. The narrower approach and wider release zone avoid chatter. Airlock gates use existing wall slot keys one grid unit along either normal. A clear, open neighbor closes before the requested gate opens. Opening a competing gate cancels pending requests for adjacent gates. Closing checks player clearance. The host publishes only state transitions through the existing door RPC. Only the open flag persists. An interrupted interlock can reload with both gates closed, and either can be operated manually. There is no new atmospheric simulation.

Decor is a normal build category. Furnishing scenes expose get_local_bounds using the same dimensions as their collision box. The cot keeps its original ID and interactions. Cached geometry and a finish flag in UV2 distinguish new equipment from wrecks. The grass shader varies growth from stable lattice keys. Headless viewmodel requests use the existing queue but collect synchronously, avoiding cross-thread work with the dummy renderer.

## Homeward update

BuildService.begin_placement accepts an optional moving entity ID. A nonzero ID selects the relocation preview. BuildService.request_move sends the entity ID and destination to the host. It checks identity, life, tool, both distances, a buildable free-standing Machine, ownership, protected areas, player and structure collisions, and vent requirements. The old body is excluded only from its own overlap and preview ray. The authoritative transform changes in place and power links recompute. The original purchase is the only payment. No replacement container or new undo ticket is created. Extractors rescan, resetting progress if the ore changes.

The spawner retains original spawn data. A reliable move snapshot corrects that transform for late joiners, including updates arriving before spawn. The registry stores the final transform for saving. The save schema is unchanged.

Glazing reuses deck and wall slot groups. BuildService.objective_count includes structural alternatives while exact ID queries remain unchanged. Solid roof glass counts toward shelter. GrowbedMachine.sun_reaches skips only skylight bodies and checks for further blockers. The lifepod details use a cached mesh culled beyond 18 metres.

## Afterglow update

Session retains the PackedScene template as private metadata on each live world. Dropping the template immediately after instantiation can orphan the original sky radiance textures before the first Compatibility frame. The scene is released with its world and is outside save state. Run tools/world_reload_audit.tscn with a rendering display to check repeated sessions.

BuildService.request_undo() sends a reliable request without a target ID. The server records one successful paid placement per player key with a simulation-time expiry. Undo validates ownership, life, tool and distance before consuming the record and sharing the dismantling path. Only this path requests the full recipe cost. The existing rescue and overflow rules apply. Direct spawns, loads and pod fixtures grant no undo record. The save schema is unchanged.

StructurePiece.fit_supports(height_at) samples four corners once after a foundation spawns. Its optional local mesh shares the hull material and leaves bounds and collision unchanged. BuildPlacer prepares two guide meshes at selection and swaps on validity changes. MachineFx follows replicated progress without modifying production. SalvageModel caches a surface per design. NodeVisuals reuses one finish per mineral and the shared noise map.

## Traverse update

WorldMap caches a 256-square height field and painted survey weights. Coverage uses a nearest-neighbor binary mask cropped to the playable rim. The visual edge uses bilinear weights. One pending revision prevents live map starvation. The UI advances work while paused and stops when closed. Viewmodel collects threaded scenes on the main thread, attaching a maximum of one finished scene per frame. Idle AI checks all players periodically. Distant poses accumulate elapsed time without throttling physics.

## Echo update

Host brains only. The cached creature snapshot carries the direct predator location for one-hop warnings. A listener flees for 2.4 s without rebroadcasting. A stalker keeps the selected snapshot key through charge and pounce. A missing or sheltered target cannot be replaced at landing. The eight-second break after two misses includes disengagement. No save or RPC format changes.

WorldAudio resolves terrain at step cadence. For the local player a supporting StructurePiece takes precedence over terrain. Shelter takes precedence over both. Remote proxies lack slide contacts and use biome or shelter. Each of the ten short mono one-shots uses the shared Sfx library. CreatureSounds changes the pitch on entering RUN, with a six-second cooldown per animal.

## Touch update

Player requests cosmetic gestures on the local Viewmodel. Only the left skeleton leaves the grip. Each frame begins from the two-handed profile transform or a fixed offscreen start. New items and active swings cancel reaches. The pose audit adds three paths at 19 samples each to the six existing paths for every item. It checks model bounds against the camera near plane. It cannot evaluate skinned fingers.

WorldAudio polls PowerService's existing registry at 5 Hz on visual peers. It selects up to six working drives within 24 m using a bounded sorted list and a slight preference for continuing voices. The mixer remembers states for nearby machines, including inaudible ones, so entering the radius never plays a startup cue. One transition per 0.55 s limits simultaneous alerts. Motor loops are children of the owning machine. The simulator, RPCs and save schema are unchanged.

## Refit update

ModBench.JOBS is shared by the menu, host validation, PDA and progression simulator. PowerService checks distance and sender. The bench checks power, life state, ingredients and space after removing inputs on a copy. The request carries only a job key. The press animation uses the existing progress property and two shared mesh surfaces.

InventoryService appends Module to the three original slots on peer readiness. Suit effects use the existing equipment stats. ScanController and UnlockService both use scan_seconds. The hit bonus applies to the mining drill on valid tool nodes. Damaged relays have a 25% bonus roll on hull debris. The rebuild route keeps previously depleted saves playable.

## Harvest update

The three machines take their actions through `PowerService.request_configure`, which checks sender and distance. The machine validates the rest and answers the one peer by RPC on its own node.

**LogisticsTerminal** defines connected as a StorageMachine on the same power network or within `BuildService.FINISH_RADIUS`. The locker owned by the pod is excluded. The host keeps one stock snapshot with a revision, rebuilt only after an inventory or crate change. An open screen polls with its revision and receives data only when that is stale. Takes and stores resolve against live inventories in the same call, so a stale client list cannot lose or duplicate items. StockGrid draws any number of entries with a fixed pool of cells.

**AtmosphericProcessor** samples biome, vents, sky and storm on a throttle. Rates live in MachineDef.params.

**Bred seeds** carry their traits in the item id: `bulbstalk_seed~2101` is yield 2, growth 1, low thirst 0, hardiness 1. A wild seed is always the plain id. Slots stay `{id, count}`, so stacks, links, pickups, snapshots and saves need no change and lines never merge. `SeedGenes.ensure(id)` derives the ItemDef on first sight. Inventory, pickups and the held item call it. Any new path that brings item ids in from the network or a file without an Inventory must call it too. There are at most 255 derived definitions per crop, and malformed ids are ignored.

**GeneticsLab** keeps its job, studied samples and last result in the replicated and saved `settings_text`. Materials wait in the input buffer until the job finishes, so cancelling or dismantling returns them. The screen and the host both use `odds_for()` and `problem_with()`.

## Half tiles and angled walls

A 4 m cell is cut by its diagonals into four quarters (0 = +X, 1 = +Z, 2 = -X, 3 = -Z). Every tile stores
the quarters it covers as a bitmask: a square tile covers all four, a triangular one two. Occupancy, shelter
and room air compare quarters, so mixed cells need no special cases. The list of ids that are half tiles,
diagonals, partitions or need a floor is in `BuildConfig`; a new shape joins by its id and a `StructurePiece`
kind. `StructurePiece.get_query_shape` gives the exact overlap shape where a box would be too large. Quarters
are derived from the piece id and its transform, so the save format is unchanged. There is no load-bearing
simulation: a piece stays when what is under it is removed.

## Outfitter update

### Side-grades

A side-grade is an ordinary `ItemDef` whose `variant_of` names the item it stands in for. Its effects are
stats, read from the item in the hands or summed over worn gear by `get_equipment_stat` (negatives allowed):

| Stat | Read from | Enforced by |
|---|---|---|
| `gather_yield`, `no_seeds`, `max_hardness` (most hits a seam may take) | swung tool | host, `GatherService.check_hit/server_hit` |
| `use_interval` | swung tool | host, `_swing_ready`: a token bucket that tolerates bunched packets (`swing_burst_s`) |
| `scan_reach`, `wild_range`, `scan_time` | scanner in the hands | host, `UnlockService`; a scan from beyond the normal reach must be begun and timed |
| `scan_cone`, `scan_steady` | scanner in the hands | local aim only (`Player._widen_aim`, `ScanController`) |
| `o2_refill`, `o2_capacity`, `creature_guard` | worn gear | host, `SurvivalService` |
| `sprint_speed`, `stamina_drain` (worn), `held_speed` (held) | player | owner, like all movement |

`GearTradeoffs.lines()` derives the green and red card lines from the same data. A new stat needs an entry in
its `STATS` table. Bench modules stay in the Module slot and add to these; no side-grade uses that slot.

### Supply cases and the first-expedition budget

Supply cases are ordinary resource nodes with `placement = "cache"`, one hit, no respawn, and `count = 1` rules at
the end of `gathering.tres`. `CacheVisual` keeps the opened case visible; `is_node_alive` false means emptied.
`GatherService.plan_nodes(env, seed, config)` is the pure node plan of a world, shared by the service and tests.
`tests/helpers/expedition_audit.gd` walks the directive chain over that plan and consumes what it gathers;
`test_first_expedition.gd` pins nodes, hits, units, returns to the pod and repeats of one node kind.

### Carried deployables and the field shelter

`ItemDef.deploys` names a build piece; using the item starts ordinary placement. That piece has `buildable = false`
and `deploy_item` set back to the item, which is its whole cost: `check_place` skips the blueprint and builder tool but
keeps range, overlap and ground checks. Such a piece has no undo and cannot be deconstructed.
Machine params `level_radius` / `level_step` make `MachinePlacement` ask for flat ground.

`FieldShelter` (a `Machine`) is live while `open_amount` is 1 and `progress` (charge) is above 0. Live means it provides
air, shelter (`PowerService` registers one shelter provider for all of them) and power. `progress` is replicated in
0.2 % steps; the exact charge is saved as `charge`, the hood as `open`.

`Machine.get_panel_action()` adds one button to the machine screen, sent through `PowerService.request_configure`.
Packing checks room, distance and life twice: when asked, and again deferred after the fold, because the locker or the
backpack may have changed. Only then are the locker emptied, the piece removed and the items given. A failed second
check moves nothing and the hood goes back up. A kit that never made air comes back whole, otherwise spent.

## Living sky update

**Biome weather.** `BiomeWeather` (node `Weather` under TimeService) owns one `WeatherSpell` per biome. The host
advances and turns them (`server_set(biome, active, seconds, strength)`), sends a reliable RPC on each change and a
snapshot to joiners; clients only count down. Saved under `weather` in the time service's data. Queries on every
peer: `amounts()`, `amounts_at(pos)`, `solar_at`, `collector_at`, `wind_power_at`, `sight_at`, `name_at`,
`forecast_at`. Tunables: `weather_config.tres` (one `WeatherSpec` per biome plus the cave's air). `WeatherView`
(clients) samples it four times a second, eases the result and feeds `SkyDirector.set_air`, `AmbientDrift.want`,
the storm dust, terrain wetness and `AudioDirector.set_weather_loop`. Weather must never write a sky uniform:
that re-filters the radiance map.

**Music.** `MusicDirector` (client only, `Music` bus) plays loops of one length in an `AudioStreamSynchronized`;
`MusicMixer` (pure, unit-tested) decides layer gains on the bar and leaves silences. Danger comes from replicated
creature animations, never from AI state, and a hidden ambusher adds none. `play_stinger(kind)` queues for the
next beat; `set_awe(0..1)` fades in the open layer.

**Horizon giant.** `HorizonGiant` (node `Horizon` under CreatureService) replicates only a `GiantPass` (start,
bearing, side, close); position, gait, footfalls and calls are pure functions of the world clock. The line lies
outside the playable square by construction (`GiantPass.distance`) and it has no collider. Host: schedule and
`Creature.hush` (brains decide through `CreatureBrain.listens`). Scans use the instance key `wild:giant`, answered
by `HorizonGiant.scan_target()` in `UnlockService._scan_target`. Saved under `giant` in the creatures data
(optional key). Its shader is unshaded and does its own haze in linear colour; unshaded output must be encoded
when `OUTPUT_IS_SRGB`, or the Compatibility renderer shows it far too dark.

## Motor Pool update

Design and numbers: `docs/design/VEHICLES.md`. Code: `game/vehicles/`; tunables: `data/config/vehicle*.tres`.

- `VehicleService` hangs under the power service (`world.power.vehicles`), so `world.tscn` is unchanged. A `Vehicle` is a
  `BatteryMachine` build piece: existence, cargo, charge and saves go through building and power. Extra state (hull, dock)
  is optional keys in the piece's `state`.
- Host decides seats, cargo, energy, hull, light, recall and parking. The driver's client owns the motion and sends states; the host
  checks speed budget, climb, map bounds and finite numbers, and answers a bad state with `_cl_jump` and a higher `epoch`
  (states from an older epoch are dropped). Other peers interpolate.
- `VehicleMotor` is a kinematic body on the height field; `VehicleProbe` does its sweeps. The sweep mask must keep layer 5:
  the EdgeGuard walls are on it.
- Parked means left and still. Only parked vehicles are on the power network, which is rebuilt on that change alone.
- `Crawler` adds a cabin (`is_inside`, air, shelter, `has_standing`). A new vehicle with an inside overrides the same hooks.
- `VehicleVisual.clear_cache()` and `CrawlerVisual.clear_cache()` drop shared materials on shutdown.

## Recon drone

Design and numbers: `docs/design/DRONE.md`. Code: `game/drone/`; tunables: `data/config/drone.tres`.

- `DroneService` hangs under the power service (`world.power.drones`), which saves it (key `power`, additive). Drones in the
  world are spawned entities; on foot they are items whose id carries the charge (`DroneCharge`, hooked into `SeedGenes.ensure`).
- Remote view: `Player.enter_remote(drone)` moves the player's own camera out (`top_level`); `is_remote()`, `view_position()`
  and `view_yaw()` tell UI where the player looks from. World rules keep using `global_position`, which is the body.
- Creatures see low drones as player snapshots with the key `drone:<id>`. Anything that acts on a snapshot's key must check
  `DroneService.is_drone_key()` first, as `server_creature_bite` and `server_drain` do.
