# Changelog

All notable changes. Format: [Keep a Changelog](https://keepachangelog.com/). Versions follow
`application/config/version` in project.godot.

## [Unreleased]

### Added
- Project foundation on Godot 4.7.2: Session/World architecture, Offline/ENet transports, data-driven
  content (26 items, 15 recipes, 7 blueprints, 6 scannables, 14 build pieces, 10 resource nodes, 4 logs),
  versioned atomic JSON saves with backups, basic first-person player, procedural terrain, day/night clock.
- World/environment (F): chunked LOD terrain with a stylized 3-ground shader, procedural alien flora (MultiMesh, bioluminescent at night), boulders, Meridian wreck, escape pod, cave grotto and artifact stone ring, alien sky with sun + two moons + stars, Low/Medium/High graphics presets (SDFGI on High, ADR 0008), synthesized SFX/ambient set with `Sfx` helper and `AudioDirector`, TimeService config resource and reliable join sync.
- GUT test suite with in-process host/client multiplayer harness; CI with headless tests and Windows export.
- Docs: AGENTS, README, CONTRIBUTING, GDD, ARCHITECTURE, ROADMAP, STORY, PLAYTEST, ADRs 0001–0007.
