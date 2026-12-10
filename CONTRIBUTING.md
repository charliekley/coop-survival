# Contributing

Two humans (Charlie and friend) plus AI agents work here. The rules below keep us from overwriting each
other. Read [AGENTS.md](AGENTS.md) first.

## Workflow

1. **Pick a task** in [docs/ROADMAP.md](docs/ROADMAP.md); add `(@yourname)` next to it in your first commit.
2. **Branch** from up-to-date `main`: `git switch main && git pull && git switch -c feat/building-doors`
   (`feat/…` for features, `fix/…` for bugs, `docs/…`, `content/…` for data-only changes).
3. **Commit small and often** with clear messages ("Add door wall piece and open/close sync").
4. **Before pushing:** run the tests (`tools/run_tests.sh`) and play the thing you changed once.
5. **Push and open a PR** to `main`. Fill in the template. CI must be green. Ask the other human (or
   the lead agent) to review; merge with *Squash and merge*.
6. Delete the branch after merge. Keep PRs under ~400 lines of non-data changes when you can.

## Avoiding scene merge conflicts

- **One owner per scene.** Ownership is in AGENTS.md's repo map. Don't edit a `.tscn` someone else
  is working on; if you must, coordinate first (a message is enough).
- **Compose small scenes.** Put your stuff in a new scene you own and get the owner to instance it.
- **Lead-owned files:** `project.godot`, autoloads, input map, `export_presets.cfg`,
  `core/world/world.tscn`. Describe what you need in your PR; the lead applies it.
- **Data is conflict-free:** new content = new `.tres` file. Editing a shared one? Keep the edit small.
- If you do get a `.tscn` conflict: don't hand-merge blindly. Take one side (`git checkout --theirs`),
  reopen the scene in Godot and redo your change, then save.
- Godot sometimes rewrites unrelated files when opened (UIDs, import settings). Don't commit those
  unless they belong to your change: `git restore <file>`.

## Tests

- `tools/run_tests.sh` runs everything headless (≈ a few seconds).
- Write a test for each new behaviour in `tests/unit/<system>/test_*.gd`; multiplayer behaviour goes in a
  `NetTest` (see `tests/helpers/net_test.gd`) that runs a host and a client.
- On Windows without bash, see the PowerShell command in README.md.

## Assets

Only CC0/permissive assets with a clear license. Add every asset to [CREDITS.md](CREDITS.md) with URL and
license in the same PR. Binary files go through Git LFS automatically (`.gitattributes`). Keep files small:
compress textures, no raw source files over ~10 MB.

## Changelog

Add a line under **Unreleased** in [CHANGELOG.md](CHANGELOG.md) for anything a player would notice.
