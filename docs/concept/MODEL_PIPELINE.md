# Making 3D models (image → TRELLIS → game)

How the stalker was made, and how to make the next ones. No GPU needed.

## 1. Reference image (Gemini)

Attach the matching concept image from this folder and ask for a clean modelling reference:

> Using the creature in the attached image as the exact design reference, create a clean 3D-modelling
> reference of it. Single subject only, full body fully in frame with space around it, three-quarter
> front view from slightly above, neutral standing pose, all limbs clearly visible and not overlapping,
> mouth closed. Plain flat light-grey studio background, soft even lighting, no dramatic shadows, no fog,
> no scenery, no glow bloom, no text. Highly detailed realistic creature concept art.

For a tool or prop, swap the first sentence for "a clean product shot of this [tool]" and keep the rest.

Check before using it: right number of legs, nothing cut off, plain background, glow only faint.
Save it here as `NN_<name>_reference.jpg`.

## 2. Mesh (TRELLIS on Hugging Face)

1. huggingface.co → Spaces → search **TRELLIS** (trellis-community or JeffreyXiang; TRELLIS.2 asks for
   more GPU time than a free account allows).
2. Upload the reference, **Generate**, then extract/download the **GLB**. Defaults are fine.
3. If the legs come out fused, regenerate (results vary run to run) or ask Gemini for a pose with the
   legs spread further apart.

## 3. Hand it over

Send the `.glb` (or commit it to `assets/models/creatures/source/<name>_trellis.glb`). Claude then
orients and scales it, rigs it (legs are found automatically, see `tools/blender/stalker_rig.py`), adds a
glow map, and wires the animation and AI into the game.

## What to generate next (most impact first)

| # | Model | Reference for TRELLIS | Status |
|---|---|---|---|
| — | **Stalker** | `17_stalker_reference.jpg` | done: rigged and in game |
| 1 | **Drifter** | `20_drifter_reference.jpg` | done: cut into parts by `tools/blender/drifter_parts.py`, in game |
| 2 | **Wreck Crawler** | `21_wreck_crawler_reference.jpg` | done: cut into parts by `tools/blender/crawler_parts.py`, in game |
| 3 | **Spire Mantis** | `23_spire_mantis_reference.jpg` | done: cut into parts by `tools/blender/mantis_parts.py`, in game (hidden it is the real rock spire) |
| 4 | **Lantern Grazer** | `22_lantern_grazer_reference.jpg` (concept `19`) | done: cut into parts by `tools/blender/grazer_parts.py`, in game |
| 5 | **Burrow Maw** | `24_burrow_maw_reference.jpg` (concept `18`) | done: skinned by `tools/blender/maw_parts.py`, in game |
| 6 | **Moss Leviathan** | `25_moss_leviathan_reference.jpg` | done: cut into parts by `tools/blender/leviathan_parts.py`, in game |
| 7 | Tools: pickaxe, scanner, build tool | `06_tools_sheet.jpeg` | one tool per image, product-shot style |
| 8 | Alien monolith / ruin pieces | `01_mood_board.jpeg` or a new one | black stone, teal seams |

Player spacesuit: `26_suit_reference.jpg` -> `assets/models/player/source/suit_trellis.glb`, rigged by
`tools/blender/suit_rig.py` (done, in game as the remote player avatar).

The next free image number is **27**. Glimmer Swarm doesn't need a model (it's particles).
