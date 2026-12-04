# Roadmap (shared task board)

Claim a task by adding `(@you)` after it in your first commit. Tick it when merged.
Agent letters refer to the ownership table in `AGENTS.md`.

## Milestone 0 — Foundation (lead) ✅
- [x] Godot 4.7.2 project, folder layout, autoloads, input map, export presets
- [x] Session/World architecture, Offline + ENet transports, transport abstraction
- [x] Data classes + Content registry + starter content
- [x] Save system (atomic JSON, backups, migrations) + SaveService
- [x] GUT + in-process multiplayer test harness; host/client connect + save/reload test
- [x] Docs, ADRs, CI, templates

## Milestone 1 — Vertical slice

### A — Player & survival
- [ ] First-person feel: head bob, sprint stamina, crouch, footstep hooks, smoothed remote players
- [ ] Hotbar selection drives `held_item_id`; tool use repeat; held item visual
- [ ] SurvivalService: O2/hunger/thirst/health simulation, breathable zones, consumables
- [ ] Death → backpack container at death spot (recoverable by anyone) → respawn at pod
- [ ] Tests: stat drain, O2 refill in pod air, death/backpack/respawn over the network

### B — Inventory & gathering
- [ ] InventoryService: equip/unequip, drop, split, consume wiring, container distance checks
- [ ] GatherService: seeded node placement around POIs, visuals per node type, hits/drops/respawn
- [ ] Tool rules (tool kind + tier), hit feedback
- [ ] Tests: gather over network, respawn, saves

### C — Crafting, scanning, story
- [ ] CraftingService: hand + fabricator crafting with craft time, validation
- [ ] Scanner tool behaviour + Scannable instances in the crash site (fabricator, tank fragments, solar wreck, extractor fragments) and artifact
- [ ] StoryService: log pickups at POIs, collection, per-player saved logs
- [ ] Tests: unlock by scanning, craft gated by blueprint, logs persist

### D — Building
- [ ] Piece scenes (foundation, floor, wall, door wall, ramp, roof, storage crate shell) in stylized placeholder style
- [ ] Placement mode: ghost, snapping (grid floor/wall/free), rotate, validity color, place/deconstruct with refund
- [ ] Shelter/air provider (enclosed base is breathable), door open/close synced
- [ ] Tests: place/remove over network, refund, save/load pieces + entity state

### E — Power & automation
- [ ] Machine scenes: fabricator, storage crate, solar panel, biomass generator, power pole, oxygenator, auto-extractor, smelter
- [ ] Power networks (auto-link in range), satisfaction, link visuals
- [ ] Extractor → smelter → storage chain with auto-transfer; oxygenator air provider
- [ ] Tests: chain produces ingots headless over time; state persists through save/load

### F — World, environment, graphics, audio
- [ ] Biome: alien flora (decorative + bioluminescent at night), rocks, crash wreck + pod at crash site, cave, artifact site
- [ ] Sky/day-night polish (alien sun + moon), fog, glow, GI choice (ADR 0008), graphics presets Low/Med/High
- [ ] Audio: ambient loops day/night, footsteps, gather/craft/build SFX, creature sounds (CC0), bus volumes
- [ ] Screenshot tool (day/night) for docs/screenshots

### G — Creatures
- [ ] Passive grazer (day): wander, flee, drops
- [ ] Night predator: spawns at night, hunts nearest player, avoids shelter, attacks, can be killed
- [ ] Server AI, synced movement, save/restore
- [ ] Tests: predator spawns at night and damages a player; killing drops loot

### H — UI/UX (agent H)
- [x] Main menu: Solo / Host (Steam) / Join (invite/code) / Direct IP / Load-New world / Settings / Quit
- [x] HUD: stats, hotbar, crosshair + prompts, time, scan progress, toasts, damage/O2 warnings
- [x] Inventory + equipment + container screens; crafting screen (hand/fabricator); build menu; research/unlock screen (locked + hint); log reader; pause; settings (graphics, audio, mouse, name)
- [x] Machine panel (status, power, buffers)

### I — Steam
- [ ] Platform: GodotSteam detection + init (App ID 480), persona name, `steam:` player keys
- [ ] SteamTransport: lobby create (metadata filter key), join by lobby code/id, SteamMultiplayerPeer
- [ ] Friend invite / overlay Join Game / `+connect_lobby` handling; graceful fallback when unavailable
- [ ] Install script + docs for the GodotSteam addon

### Lead — integration
- [ ] Merge branches, wire UI ↔ services, fix regressions
- [ ] Bot playthrough test: gather → craft → scan → build → power → produce → save → reload → assert
- [ ] Screenshots under Xvfb (day/night)
- [ ] CI green + Windows build artifact

## Vertical slice — definition of done
- [ ] Open in Godot 4.7.2 on Windows, Play, new world, walk a good-looking alien biome with day/night
- [ ] Friend joins over **Steam** (invite or lobby code) from another network; Direct IP works with Steam off
- [ ] Both players see each other (model + name tag), building, harvested nodes, machines, creatures in sync
- [ ] Gather → craft basic tools → craft O2 tank/consumables; survival stats matter; death drops a recoverable backpack
- [ ] Scan ≥3 things to unlock ≥3 blueprints; research UI shows locked items and how to get them
- [ ] Build a small base (foundation, walls, floor, ramp, door, roof); the base provides oxygen/shelter
- [ ] Power + one automated chain keeps running while players are away (within the loaded world)
- [ ] One hostile creature at night that players can fight off or avoid
- [ ] 2–3 data logs at the crash site start the story
- [ ] Host saves; quit; reload; friend rejoins with inventory, position and unlocks restored, and the whole world
- [ ] Tests + headless multiplayer smoke test pass in CI; CI produces a downloadable Windows build
- [ ] All docs exist and are accurate

## Later (proposed)
- Second biome + vehicles; deeper logistics (conveyors, sorting); deformable terrain (ADR 0006);
  more story (other wrecks, the Source); dedicated server; 4-player polish.
