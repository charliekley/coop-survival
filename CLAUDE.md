@AGENTS.md

## Claude-specific notes

- Start each new session by reading `docs/HANDOFF.md` (owner's preferences, art pipeline, current status) and keep it updated.

- Godot 4.7.2 is the only engine version allowed. In a fresh cloud container, install it with
  `tools/install_godot.sh` (puts `godot` on PATH and the export templates in place).
- Always run the full suite before committing: `tools/run_tests_parallel.sh` (much faster) or
  `tools/run_tests.sh`. Both refresh the class cache first.
- Make slow commands finish sooner. Still run every test and check you normally would, just as often,
  including the slow ones. Split slow commands, such as test suites, into parts that don't depend on each
  other and run them at the same time in one tool call. When you write a script to check or measure
  something, make it finish in about a minute, unless you need a longer run to get a reliable answer. Don't
  save time in a way that could overload the computer, damage the user's project, or make the results less
  reliable. Before deleting something you didn't create, look at what it contains, and ask first if it holds
  anything the user didn't mention. Still ask for authorization when you normally would, and keep working if
  the user asked you to.
- For visual work (models, effects, screens): Make visuals look better. Stay inside the performance budget
  and creative direction in `docs/HANDOFF.md`.
- When working as a parallel sub-agent you are in a git worktree on your own branch: only edit the
  paths your task assigns you, commit on your branch, and list any lead-owned changes you need
  (input actions, autoloads, `world.tscn`, `project.godot`) in your final report instead of making them.
- Use `NetTest` (tests/helpers/net_test.gd) for anything multiplayer; it runs host + clients in-process.
