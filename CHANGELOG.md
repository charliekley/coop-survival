# Changelog

All notable changes. Format: [Keep a Changelog](https://keepachangelog.com/). Versions follow
`application/config/version` in project.godot.

## [Unreleased]

### Added
- Project foundation on Godot 4.7.2: Session/World architecture, Offline/ENet transports, data-driven
  content (26 items, 15 recipes, 7 blueprints, 6 scannables, 14 build pieces, 10 resource nodes, 4 logs),
  versioned atomic JSON saves with backups, basic first-person player, procedural terrain, day/night clock.
- Building (D): snap-grid piece scenes (foundation, floor, wall, door wall, ramp, roof), BuildService placement/deconstruct/refund, ghost placement mode, enclosed-hut air/shelter, replicated doors, save/load, tests.
- GUT test suite with in-process host/client multiplayer harness; CI with headless tests and Windows export.
- Docs: AGENTS, README, CONTRIBUTING, GDD, ARCHITECTURE, ROADMAP, STORY, PLAYTEST, ADRs 0001–0007.
