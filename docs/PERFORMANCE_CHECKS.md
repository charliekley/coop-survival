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
