# Tech tree, resources and base building

Owner's brief (Dec 2026): more resources in different biomes, rarer ones in harder and more dangerous
places; a fabricator that 3D-prints a small model of what you craft (Subnautica + Astroneer); power,
growbeds, smelters and processors fleshed out into a full base-building tech system; semi-automation
early (like Grounded's water collector), full automation late game.

This file is the shared plan. Ids here are the ids in `data/`. Agents add content to match it; change the
plan here first if something needs to move.

## Danger ladder (where things are found)

| Rank | Place | Threats | Signature resources |
|---|---|---|---|
| 0 | **Meadow** (crash site) | almost none by day | stone, scrap_metal, plant_fiber, resin, water_bulb, quartz |
| 1 | **Grove** (mushroom forest) | stalkers at night, drifters | spore_sac, lumen_cap, mender frond fibre |
| 2 | **Badlands** (mesas, canyons) | spire mantis, burrow maw, heat | iron_ore, copper_ore, sulfur, titanium_ore |
| 2+ | **Thermal vent fields** (badlands hazard zone) | scalding heat (health drains unless heat-shielded), maw | sulfur (rich), magmatite |
| 3 | **Barrens** (grey salt flats, ridges) | thin cold air (oxygen drains faster), crystal geysers, wreck crawlers | lithium_salt, glow_crystal, quartz (rich) |
| 3+ | **Deep cave** (cave POI, below the entrance) | darkness, wreck crawlers | umbral_ore |
| 4 | **Ruins / landmarks** (Tender sites) | the planet itself | alien_alloy (salvage), tender_relic (scan + rare pickup) |

Creature drops: chitin_shard (wreck crawler, spire mantis), drifter_meat (existing), stalker_gland (stalker; chemistry).

Hazard zones are presentation + a survival effect: vent fields add `heat` damage, barrens add an O2 drain
multiplier, the deep cave is dark. Gear counters them later (heat-shield suit mod, O2 tanks, headlamp/flares).

## Raw resources

| id | Found | Tool | Used for |
|---|---|---|---|
| stone | everywhere | hand / pickaxe | foundations, smelter, crusher |
| scrap_metal | crash site, wrecks | hand | early plates, recycling |
| plant_fiber | meadow, grove | hand | rope, biofuel, fabric |
| resin | meadow resin pods | hand | sealant, polymer |
| water_bulb | meadow bulbstalks | hand | water |
| quartz | meadow rock outcrops, barrens (rich) | pickaxe | glass, silicon |
| copper_ore | meadow edge, badlands | pickaxe | copper |
| iron_ore | badlands | pickaxe | iron |
| spore_sac | grove giant mushrooms | hand | biofuel, fertilizer |
| lumen_cap | grove floor, glows at night | hand | bio-lamps, chemistry |
| sulfur | badlands, vent fields (rich) | pickaxe | battery acid, explosives, chemistry |
| titanium_ore | badlands canyon walls | mining drill (tier 2) | titanium (hull, advanced tools) |
| magmatite | vent fields only | mining drill | heat cores, geothermal |
| lithium_salt | barrens salt crusts | pickaxe | batteries, power cells, oxygen candles |
| glow_crystal | barrens, crystal geysers | pickaxe | power cells, lasers, scanner upgrades |
| umbral_ore | deep cave | mining drill (tier 2) | late-game alloys |
| chitin_shard | creature drop | knife | composite plating (heat-shield weave) |
| stalker_gland | creature drop | knife | chemistry (thermal tonic) |
| alien_alloy | ruins salvage (also craftable late) | hand | Tender-tech |
| tender_relic | landmarks, very rare | hand | scan for lore + mantle blueprint; Tender mantle (optional) |

## Processed materials

| id | Made in | From |
|---|---|---|
| iron_ingot | smelter | iron_ore |
| copper_ingot | smelter | copper_ore |
| glass | smelter | quartz |
| silicon | smelter | quartz + stone |
| titanium_ingot | arc furnace | titanium_ore |
| metal_plate | fabricator | iron_ingot (existing) |
| titanium_plate | fabricator | titanium_ingot |
| copper_wire | fabricator | copper_ingot (existing) |
| circuit_board | fabricator | copper_wire + silicon (existing, now needs silicon) |
| biofuel | bioreactor | plant_fiber / spore_sac |
| fertilizer | bioreactor | spore_sac + bio_paste |
| polymer | chem lab | resin + biofuel |
| battery_acid | chem lab | sulfur + water |
| composite_plate | fabricator | chitin_shard + resin |
| battery_cell | fabricator | lithium_salt + copper_wire + battery_acid |
| power_cell | fabricator | glow_crystal + battery_cell |
| heat_core | arc furnace | magmatite |
| umbral_alloy | arc furnace | umbral_ore + titanium_ingot + glow_crystal |

## Machines by tier

Blueprints come from scanning (existing system). Each tier needs the previous tier's materials.

**T0 — Escape pod**

The pod locker and oxygen refill work after the crash. The damaged fabricator can print a scanner
(2 scrap and 1 plant fiber), a pickaxe, a builder and any known hand recipe. A new player starts with
two rations and two water pouches. Scan the crashed fabricator, then use the builder to place the
full unit for 4 scrap and 2 quartz. It prints every basic recipe in 75% of the usual time and adds
precision parts and equipment. Advanced blueprints and specialist stations retain their requirements.

**T1 - first base** (meadow/grove resources)
- smelter (exists): ore to ingots, quartz to glass/silicon. Fuel: power.
- biomass generator (exists): burns plant fibre / biofuel.
- solar panel (exists), power pole (exists), battery (exists).
- **water collector** (rework of water_condenser, Grounded-style): fills slowly on its own, faster at night,
  in rain/humid biomes; walk up and drink or bottle. No power needed. Upgrade adds a filter (more, cleaner).
- **growbed** (rework of hydro_bed): plant seeds/cuttings (bulbstalk, fibre plant, lumen cap, spore
  shroom); crops grow over real time when watered (manual watering or piped water late game) and lit
  (sun, or bio-lamp/powered grow light indoors); harvest when ripe. Fertilizer speeds growth.
- storage crate (exists), field cooker (exists).

**T2 - industry** (badlands resources)
- **bioreactor**: organics to biofuel / fertilizer over time (power).
- **chem lab**: polymer, battery acid, medical (power).
- **arc furnace**: titanium, heat cores (heavy power).
- **wind turbine**: power, more on high ground and in the barrens, swings with weather.
- oxygenator (exists), auto extractor (exists, mines a node it sits on).

**T3 - advanced** (barrens/vents/cave resources)
- **geothermal tap**: placed only on a thermal vent; big steady power.
- **power cell charger** + power cells (portable power for tools/vehicles later).
- **assembler**: auto-crafts one chosen recipe from linked storage into linked storage (automation).
- **item conveyor / transfer pipe**: moves items between machines and storage (late automation).
- **auto sorter**: routes items from a crate into crates by filter.

## Fabrication presentation (Subnautica + Astroneer)

Crafting at either fabricator shows a small hologram-printed model of the output in the
machine's print bed, building up layer by layer over the craft time (scanline, glow), then it solidifies and
pops into your inventory (or into the machine's output tray if full). Uses the item's 3D model
(`assets/models/items/<id>.glb`), falling back to its icon on a card. Every player nearby sees the print.

## Automation curve

1. Early: passive machines that work while you're away (water collector, growbeds, solar + battery).
2. Mid: powered processors with input/output slots you fill by hand; auto extractor on nodes.
3. Late: assembler + conveyors + sorter chain machines together; geothermal and power cells.

## As built (Dec 2026)

- Blueprints: `bp_chemistry` (bioreactor, chem lab; scan `chem_lab_fragment` x2 in the grove),
  `bp_metallurgy` (arc furnace, wind turbine, titanium + composite plate; `arc_furnace_fragment` x2 at the
  badlands ore field), `bp_geothermal` (geothermal tap, power cell charger, heat core, battery/power cells;
  `geothermal_probe` in the badlands), `bp_logistics` (assembler, transfer link, auto sorter, umbral alloy;
  `assembler_fragment` x2 in the cave). Glass and silicon are standard smelter recipes (meadow quartz).
- Power cells: the charger is a battery made of the cells in its slots (`power_cell` / `power_cell_empty`);
  fabricated cells start charged. Tools/vehicles that drain cells are future work.
- The assembler draws from crates within 5 m ("linked storage") and pushes output to the nearest crate;
  transfer links connect any two machines/crates within 8 m (player-picked ends; a new link auto-picks).
- Build menu groups: Structure, Storage, Power, Processing, Life support, Automation, Utility.
- Heat gear (Dec 2026): a third equipment slot, **layer** (after tank and suit, so the thruster pack and heat
  gear don't compete). `heat_shield_weave` (heat_resist 0.6; fabricator, titanium plate x2 + composite plate x2 +
  heat core; `bp_geothermal`, from the badlands survey probe) and its upgrade `tender_mantle` (heat_resist 0.95,
  thin_air_resist 0.5; fabricator, weave + umbral alloy x2 + tender relic; `bp_tender_mantle`, unlocked by
  scanning any Tender relic node). The relic is only ever needed for this optional upgrade.
- Chem lab extras (`bp_chemistry`): `thermal_tonic` (stalker gland + lumen cap x2 + filtered water; 120 s of
  half heat damage, stacks multiplicatively with the layer) and `oxygen_candle` (lithium salt x2 + sulfur;
  +90 O2 at once, for barrens trips). Every raw resource now has at least one recipe use
  (`tests/unit/crafting/test_badlands_gear.gd` also checks every recipe is reachable).
- Gases: `atmospheric_processor` (`bp_geothermal`, 18 W, open sky) fills `gas_canister`s, one per 75 s at 100%.
  Meadow argon 25%, badlands argon 40%, barrens argon 100%, grove methane 100%, vapour 100% within 4.5 m of a
  thermal vent; a dust storm doubles it. The good spots are the dangerous ones. Uses: argon (`argon_titanium`,
  `argon_umbral`), methane (`methane_polymer`), vapour (`vapor_acid`, `vapor_heat_core`). They improve on
  existing recipes and never gate progress. Every one returns the empty canister.
- Genetics: `genetics_lab` (`bp_chemistry`, 12 W). Four traits, levels 0-3. A studied sample teaches one trait up
  to level 2 (spore sac yield, plant fiber growth, water bulb low thirst, lumen cap hardiness, 65% per try);
  level 3 needs a cross. Parents that differ: 65% the better level. Equal parents: 25% to step up (10% from
  wild). One bio-paste per cross, two seedlings, parents kept.
- `logistics_terminal` (`bp_automation`, 6 W): stock of every crate on its network or within 24 m.
- Relic lore: each distinct relic node scanned gives the next of 3 short readouts (`data/logs/relic_readout_*`,
  arc `relic`), shown under Discoveries > Tender relics.
