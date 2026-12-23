# 0005 — Testing: GUT 9.7.1

**Context.** Tests must run headless on Linux CI, including real multiplayer.

**Decision.** GUT 9.7.1 (MIT, vendored in `addons/gut`). Chosen over gdUnit4 because it is pure GDScript
(no C# or extra runtime), has a simple CLI (`gut_cmdln.gd`), `wait_until`/`wait_frames` for async tests,
and is widely documented. Multiplayer tests use `NetTest`, which runs a host Session and client
Sessions in one process, each with its own `SceneMultiplayer`, over real ENet on localhost. This makes
the multiplayer smoke test deterministic and fast (no process orchestration).

**Consequences.** Systems must not keep session state in autoloads (ADR 0007). A separate two-process
smoke test can be added later if needed.
