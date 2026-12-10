# 0003 — Content as `.tres` custom Resources

**Context.** Items, recipes, blueprints, scannables, build pieces, machines, creatures, logs and resource
nodes must be addable without code, editable by humans in the editor and by agents as text, and merge well.

**Decision.** Each definition is a `.tres` file of a typed `ContentDef` subclass (`core/data/`), one file per
definition in `data/<kind>/`, id = file name. **References between definitions are string ids, never
resource paths/UIDs**, so files are hand-editable and never break on moves. `Content` loads every file in
those folders at startup (`ResourceLoader.list_directory`, which works in exported builds) and
`Content.validate_all()` checks all references (run by a unit test and by `--selftest`).

**Why not JSON?** `.tres` gives typed fields, inspector editing with dropdowns/ranges for the Godot
newcomer, and engine types (Color, Vector3). The string-id rule removes the main downside (UID churn).

**Consequences.** Adding content: copy a `.tres`, change id/fields, run tests. Renaming an id requires
updating references (the validation test catches misses) and a save migration if ids appear in saves.
