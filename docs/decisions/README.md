# Architecture Decision Records

Short records of decisions that are expensive to reverse. Format: Context → Decision → Consequences.
Add a new numbered file for a new decision; supersede old ones instead of rewriting history.

| # | Decision | Status |
|---|---|---|
| [0001](0001-engine-godot.md) | Godot 4.7.2 standard build, typed GDScript, Forward+ | Accepted |
| [0002](0002-networking-steam.md) | Listen server, transport abstraction, GodotSteam GDExtension + App ID 480 | Accepted (needs Charlie's confirmation on addon install) |
| [0003](0003-data-format.md) | Content as `.tres` custom Resources with string-id references | Accepted |
| [0004](0004-save-format.md) | Versioned JSON saves, atomic write + rotating backups | Accepted |
| [0005](0005-testing-gut.md) | GUT 9.7.1, in-process multiplayer tests | Accepted |
| [0006](0006-terrain.md) | Custom heightmap terrain for the slice; voxel terrain deferred | Accepted |
| [0007](0007-session-architecture.md) | Per-session SceneMultiplayer, no game state in autoloads | Accepted |
