# 0008 — Global illumination: SDFGI on High only, none elsewhere

**Context.** Landfall is a 640 m open world with a fully dynamic day/night cycle (sun and two moons move,
so any baked lighting would be wrong most of the time), procedural/player-built geometry (bases change
the lighting) and a stylized look that leans on strong light, fog and bioluminescence. Godot 4 offers
three options in Forward+: **SDFGI** (real-time, no bake, cascades follow the camera), **VoxelGI**
(baked, box-shaped, needs a bake step and rebakes for every base the players build) and
**LightmapGI** (static only). The Compatibility renderer has none of them.

**Options considered.**
- *VoxelGI*: cannot cover 640 m at useful resolution, must be baked offline, ignores player-built bases.
  Rejected.
- *LightmapGI*: static scenes only. Rejected (world is procedural and dynamic).
- *SDFGI*: dynamic, works with procedural terrain and player structures, soft bounce light and sky
  occlusion that suits the open terrain and the cave. Cost: GPU time (roughly 1–3 ms on a current mid-range
  GPU at 4 cascades, more on weak GPUs), light leaking on thin geometry, and a visible "pop-in" when
  large geometry changes. It is Forward+ only.
- *None*: ambient color + sky reflections, SSAO for contact shadows, volumetric fog for depth. Cheap and
  stable.

**Decision.**
- **High**: `sdfgi_enabled = true`, 4 cascades (`presets/high.tres`).
- **Medium / Low**: no GI. Medium relies on SSAO + volumetric fog + a day-night driven ambient color;
  Low drops SSAO, glow, volumetric fog and renders at 67 % resolution with FSR2.
- The sky is a custom shader; ambient light comes from a per-time-of-day gradient (`sky_config.tres`) rather
  than the sky radiance, so lighting costs nothing per frame at any preset.

**Benchmark status (honest).** This was decided on reasoning, not on measurements. The development container
only has a software Vulkan device (llvmpipe), which is orders of magnitude slower than a GPU and says
nothing about SDFGI cost. What *was* verified there: the High preset (SDFGI + 4 cascades + volumetric fog +
moon shadows), Medium and Low (FSR2 at 67 %) all render without errors on Forward+ under llvmpipe. Someone with a real GPU should
profile the three presets (target: Medium 60 FPS on a GTX 1060 / RX 580 class card at 1080p; High is
allowed to need a stronger GPU) and move `sdfgi` between presets by editing the `.tres` files only.

**Consequences.** GI is a pure data switch (`GraphicsPresetData.sdfgi`), so re-deciding it needs no
code change. SDFGI requires the Forward+ renderer; on Compatibility the flag is ignored by the engine.
Emissive flora and the cave crystal light the world only through their own `OmniLight3D`s and glow, which
works the same with or without GI.
