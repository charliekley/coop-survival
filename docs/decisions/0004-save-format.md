# 0004 — Saves: versioned JSON, atomic writes, rotating backups

**Context.** The host owns the world save; it must survive crashes, be debuggable, and evolve.

**Decision.** One JSON document per world at `user://saves/<world>/world.json` (shape in
ARCHITECTURE.md). `schema_version` + `SaveMigrations.migrate()` upgrade old files step by step.
Writes go to `world.json.tmp`, then rename; the previous file rotates into `.bak1..3`. Reads fall back
to the newest valid backup. Autosave every 180 s (configurable) and on host quit/leave.
Per-player data is keyed by `player_key` (Steam id or local id).

**Why not ConfigFile/Resources?** JSON is human-readable, diffable, safe to load (no embedded scripts —
loading a `.tres` from disk can execute code), and trivially versioned.

**Consequences.** Services must serialize to JSON-safe types (`Codec` helpers for vectors/transforms;
numbers come back as floats). Large worlds may need compression later (gzip via `FileAccess.open_compressed`).
