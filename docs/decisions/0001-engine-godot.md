# 0001 — Engine: Godot 4.7.2, typed GDScript, Forward+

**Context.** Two developers (one new to Godot) plus many AI agents need a free, text-based,
diff-friendly engine with built-in high-level multiplayer. Target: mid-range Windows PCs.

**Decision.**
- Godot **4.7.2-stable**, standard build (no .NET/C#), checked as the latest stable on 2026-12-04
  (`git ls-remote --tags https://github.com/godotengine/godot`). Pinned in `.godot-version`, README, AGENTS.
- Statically typed GDScript; `untyped_declaration` warning enabled.
- Forward+ renderer, Jolt physics (default in 4.7), TAA on.

**Consequences.** Everyone must use exactly 4.7.2 (other versions rewrite scene/resource files and UIDs).
Upgrading is a lead-only change with its own ADR, done on a branch with all tests passing.
