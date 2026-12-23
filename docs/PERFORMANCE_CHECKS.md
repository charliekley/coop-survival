# Performance checks

Use Godot 4.7.2 standard from the project directory. These scenes create temporary solo worlds in
the benchmark save directory. Keep the graphics preset, renderer, resolution and window state the
same when comparing revisions. Import each clean copy before measuring.

```sh
godot --headless --import
godot --headless res://tools/equip_bench.tscn
godot --disable-vsync --resolution 1280x720 res://tools/equip_bench.tscn
godot --disable-vsync --resolution 1280x720 res://tools/field_bench.tscn -- --samples=180 --quality=medium --shots=user://bench
```

To compare against the older project, copy the two benchmark scenes and matching scripts from
`tools/` into that project first. The final command optionally writes screenshots inside the Godot
user directory. Disable other tests and heavy apps when comparing frame times. Check both a
cold launch and a second run so driver shader compilation is visible separately.

## Switching tools

The test fills all eight hotbar slots, waits 24 frames and rotates through the slots five times.
Each first selection is printed separately. The remaining 32 selections give a median, 95th
percentile and worst CPU time. The timed section includes the selection event and the held model
update. The frame column also includes the wait for the next process frame. Headless frame
intervals do not measure graphics performance.

The viewmodel keeps a prepared model for each distinct hotbar item. On inventory changes it
requests missing scenes on a loader thread. The main thread prepares at most one speculative
model per frame. Switching normally hides one and reveals another. Moving a stack out of the
hotbar releases it once it is no longer equipped. A selection ahead of preparation still loads
on demand. GPU compilation and driver costs can also affect the first visible frame.

For a manual check, equip food and several different tools, flick the scroll wheel, use number
keys, empty a slot, move items into storage and repeat. Check the selected icon, hands and remote
avatar. A pending delayed action should cancel when the held item changes.

## Outdoor scene

The field benchmark holds the camera beside the pod in a world with seed 1234. It disables
survival time and creature AI, equips a scanner for a matching foreground, samples day and night,
and times the synchronous first map open. Draw calls and primitive counts are from the last sample
of each run. The camera is stationary, so also test sprinting and travelling in a populated world.

The grass budget test samples three camera offsets per preset. On Medium the maximum across those
samples fell from 356,805 to 315,333 triangles while retaining 7,929 clumps. This is a geometry
budget. Actual visible geometry changes with position, culling and the scene.

## Verification environment

The automated run used Godot 4.7.2 on Linux with local ENet multiplayer tests. The visual smoke
test used the Compatibility renderer with Mesa llvmpipe at 1280 × 720. To repeat that path add
`--rendering-method gl_compatibility` before the scene path. The normal project renderer is unchanged.
Both original and revised scenes reported two OpenGL texture leaks at shutdown on that driver.
TAA and volumetric fog require Forward+. Run the windowed tests on the target GPU for frame rates.

## Long play and nightfall

`tools/soak_test.tscn` hops between points of interest through many day/night cycles, opens screens and
prints objects, memory, draw calls and the worst frame of each stop. It fails when objects keep growing.

```sh
godot --headless --path . res://tools/soak_test.tscn -- --seconds=55
godot --rendering-method gl_compatibility --path . res://tools/soak_test.tscn -- --seconds=60 --quality=low
```

Dec 21 2026, headless: 327 stops (36 days), objects 10,810 to 11,455, no orphans, worst frame 25 ms,
save 2 to 9 ms. Video memory on Forward+ at 1600x900 near the pod: Low 174 MB, Medium 248 MB.

### First-use compile stalls (software renderers, busy machine; compare ratios, not milliseconds)

| First appearance, Forward+ Low | Without warm-up | After `ShaderWarmup` |
|---|---|---|
| Stalker | 14,475 ms | 261 ms |
| Drifter | 8,074 ms | 287 ms |
| Lantern grazer | 6,144 ms | 174 ms |

`ShaderWarmup` draws every creature and each sun/moon combination behind the loading screen, for solo,
hosted and Dev Mode games. Joining clients do not warm up yet. Nightfall itself adds only two pipelines on
Forward+. On the OpenGL renderer every sun, moon or shadowed-lamp combination is a new version of each
material, so there `SkyDirector.single_light` lets the sun node play the moon too and hides nothing.

`tools/stall_bench.tscn` steps the clock through a day, then uses the flashlight, a lamp and a storm, and prints
every slow frame (`--limit=250` ms, `--no-warm`, `--fps`). On the owner's Iris Plus, OpenGL, Low:

| | Warm-up | Stalls over 250 ms |
|---|---|---|
| Two lights | 24 s | 3 (31.6 s in total: 17:22, 18:12, 06:02) |
| One light, shaders cached | 19 s | none |

The very first run compiles everything (about 80 s), so OpenGL has a longer warm-up budget (`OPENGL_BUDGET_MS`).

```sh
godot --rendering-method gl_compatibility --resolution 1600x900 res://tools/stall_bench.tscn -- --profile=bench --quality=low
```
