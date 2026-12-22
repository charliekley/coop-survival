# Art language: ours and theirs

A thing on this planet is either **ours** (worn ceramic, dark metal, orange marks, recessed displays) or
**theirs** (dark stone, bronze, hairline seams). You should be able to tell which in daylight, with every light off.

The numbers live in two files that a test keeps equal (`tests/unit/environment/test_livery.gd`):
`tools/blender/livery.py` for models and `game/environment/livery.gd` (`Livery`) for meshes built in code.
Take colours from there. A colour typed into a model script needs a reason (a crop, a flame, a chemical).

## Human

| Part | sRGB | Roughness / metallic | Where |
|---|---|---|---|
| `CERAMIC` | .90 .875 .80 | .50 / .08 | hulls, panels, casings: most of the surface |
| `CERAMIC_SHADE` | .72 .71 .665 | .50 / .08 | second panel tone, liners, wear |
| `DARK_METAL` | .27 .29 .32 | .45 / .15 | frames, plinths, bezels; neutral, never navy |
| `STEEL`, `ALLOY` | .46 .495 .525, .63 .655 .675 | .45 / .15, .36 / .40 | brackets and louvres; bare bolts and rails |
| `ORANGE` | 1.0 .50 .14 | .50 / .08 | safety marks: edges, handles, hazard bars |
| `FREIGHT` | .90 .51 .22 | .50 / .08 | whole crates and containers |
| `RECESS` | .055 .07 .085 | .14 / .05 as glass | panel gaps, vents, display glass |
| `RUBBER` | .095 .105 .115 | .85 / 0 | cables, hoses, tyres, feet |
| `SCREEN`, `AMBER` | .24 .95 .78, 1.0 .66 .24 | .40 / 0 | display marks (glow .34), working lamps (glow .50) |

**Do** set every display into a dark bezel, with thin marks on black glass. Keep orange under about a tenth of the
surface. Show bolts, seams, handles and labels: people have to service it.
**Don't** use pure white, blue paint, yellow, flat lit rectangles, or metallic above .40.

## Alien

| Part | sRGB | Roughness / metallic | Where |
|---|---|---|---|
| `STONE` | .175 .185 .235 | .62 / .05 | one uncut mass |
| `STONE_HI` | .33 .345 .41 | .62 / .05 | faces that look up, pale grain |
| `BRONZE`, `BRONZE_HI` | .52 .42 .31, .69 .56 .41 | .45 / .15 | bands, rails, hinges |
| `SEAM` | .30 .86 .78 | .40 / 0 | hairlines flush in the stone (glow .26) |

**Do** build from single leaning or stacked blocks, wrong for a human hand in size. Let the seam follow the shape.
**Don't** use bolts, panel grids, labels, white, orange, screens or lamps. If it only reads as alien because it glows,
the shape is wrong.

## Light rules for both

- **No real metal.** There is little but dark sky to mirror, so high metallic goes black in shade.
- **Orange needs green in it.** The violet sky light takes green away: at .42 it reads red in shade.
- **Glow is a mark, not a lamp.** Lit parts reflect about a quarter of their colour (`glow_paint_dim`), so they keep
  their hue in direct sun and read as dark glass when the power is off.
- **Weathering of props stays at or below .12** (`WEATHER` is .10). Hulls above that get a daylight shade lift; it
  fades out after dark (`night` in the shaders), so nothing pale lights itself at night.
- **Baked occlusion is light, not paint.** `hardsurface.finish()` applies it in linear light.
- Check every change at noon, in shade, at dusk and at night, with and without power, in the Forward+ renderer on the
  Low preset. The OpenGL renderer shows darker shade and redder orange than most players see.

## Exceptions on purpose

Loot caches keep one colour per kind of loot, item pictures and canisters keep their contents' colour, the player suit
is the player's choice, and power lamps stay red and green.
