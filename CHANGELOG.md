# Changelog

All notable changes. Format: [Keep a Changelog](https://keepachangelog.com/). Versions follow
`application/config/version` in project.godot.

## [Unreleased]

### Added
- Project foundation on Godot 4.7.2: Session/World architecture, Offline/ENet transports, data-driven
  content (26 items, 15 recipes, 7 blueprints, 6 scannables, 14 build pieces, 10 resource nodes, 4 logs),
  versioned atomic JSON saves with backups, basic first-person player, procedural terrain, day/night clock.
- GUT test suite with in-process host/client multiplayer harness; CI with headless tests and Windows export.
- Docs: AGENTS, README, CONTRIBUTING, GDD, ARCHITECTURE, ROADMAP, STORY, PLAYTEST, ADRs 0001–0007.
- UI/UX: shared dark-navy/teal theme, animated main menu (solo/host/join via Steam or direct IP, world select/new/delete, settings), HUD (stat bars, hotbar, prompts, clock, scan bar, toasts, damage vignette, death screen, F3 overlay) and modal screens (inventory + equipment + hand crafting, station crafting, build menu, research, logs, container, machine panel, pause) with generated item icons.
