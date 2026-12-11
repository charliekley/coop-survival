@AGENTS.md

## Claude-specific notes

- Start each new session by reading `docs/HANDOFF.md` (owner's preferences, art pipeline, current status) and keep it updated.

- Godot 4.7.2 is the only engine version allowed. In a fresh cloud container, install it with
  `tools/install_godot.sh` (puts `godot` on PATH and the export templates in place).
- Always run `tools/run_tests.sh` before committing; it refreshes the class cache first.
- When working as a parallel sub-agent you are in a git worktree on your own branch: only edit the
  paths your task assigns you, commit on your branch, and list any lead-owned changes you need
  (input actions, autoloads, `world.tscn`, `project.godot`) in your final report instead of making them.
- Use `NetTest` (tests/helpers/net_test.gd) for anything multiplayer; it runs host + clients in-process.
