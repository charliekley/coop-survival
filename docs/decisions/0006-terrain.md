# 0006 — Terrain: custom heightmap for the slice, voxel terrain deferred

**Context.** The slice needs one ~640 m biome with good-looking terrain and collision, generated from the
world seed on every peer. Options: Terrain3D (GDExtension, sculpted/painted heightmaps), a custom
procedural heightmap mesh, or Zylann's godot_voxel (deformable, Astroneer-like).

**Decision.** A **custom procedural heightmap** (`GameEnvironment`): FastNoiseLite heights,
`HeightMapShape3D` collision and a generated mesh with a custom shader. No extra binary dependency
(every GDExtension must be rebuilt per engine version and platform), deterministic from the seed,
nothing to download for the friend. Terrain3D is the upgrade path if we want hand-sculpted terrain later.

**Voxel terrain (stretch).** godot_voxel requires a custom engine build or its GDExtension; deformable
terrain also needs server-authoritative edit replication and saving edits. Revisit after the slice with a
spike: (1) GDExtension availability for our pinned version, (2) network sync of edits, (3) performance on
mid-range PCs. Not adopted now.

**Consequences.** Terrain is not deformable; mining happens on resource nodes. Terrain visuals and
collision are built locally from the seed; only gameplay state is replicated.
