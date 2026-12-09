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

| # | Model | Reference to start from | Notes |
|---|---|---|---|
| 1 | **Drifter** | `11_creature_drifter.jpeg` | floats, no legs: easy, very visible at the crash site |
| 2 | **Wreck Crawler** | `13_creature_wreck_crawler.jpeg` | crab-like, many legs: ask for legs spread wide |
| 3 | **Spire Mantis** | `16_creature_spire_mantis.jpeg` | tall and thin; arms folded |
| 4 | **Lantern Grazer** | (no concept yet: generate one) | small, six legs, glowing bulb on the head |
| 5 | **Moss Leviathan** | `14_creature_moss_leviathan.jpeg` | huge; the forest on its back can be simple |
| 6 | Tools: pickaxe, scanner, build tool | `06_tools_sheet.jpeg` | one tool per image, product-shot style |
| 7 | Alien monolith / ruin pieces | `01_mood_board.jpeg` or a new one | black stone, teal seams |

Glimmer Swarm doesn't need a model (it's particles), and the Burrow Maw needs its #18 concept image first.
