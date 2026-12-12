# 0007 — Per-session multiplayer, no game state in autoloads

**Context.** Godot projects often keep the network manager and game state in autoload singletons. That
makes it impossible to run a host and a client in one process, so multiplayer tests need several
processes and become slow and flaky.

**Decision.** A `Session` node owns its own `SceneMultiplayer` (`SceneTree.set_multiplayer(mp, path)`),
transport, player registry and `World`. Gameplay services are children of the World and find each other
through it (`World.of(node)`). Autoloads hold only global, read-only or per-PC things (Content, Settings,
Platform, App). RPC node paths are relative to the Session, so they match between host and client.

**Consequences.** Never use `get_tree().root`/autoloads for game state; always use `World.of(self)`.
Tests create several Sessions side by side (`NetTest`). The real game creates exactly one via `App`.
