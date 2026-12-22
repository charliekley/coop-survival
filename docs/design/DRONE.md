# The Petrel recon drone

A hand-launched drone that looks at a place before you walk into it. **It only looks: it cannot gather, fight, open or
scan anything.** Code: `game/drone/`; every number: `data/config/drone.tres` (defaults in `DroneConfig`).

## The decision

Flying costs you your eyes. Your body stands where you left it, breathing its air and visible to whatever hunts there,
until you press E. So where you launch from matters, and so does when.

| | |
|---|---|
| Unlock | Scan the downed survey drone at the badlands ore field (tier 2, fabricator) |
| Cost | 3 metal plate, 2 circuit board, 4 copper wire, 1 glass, 2 resin |
| Battery | 2400 J: about 5 minutes hovering, a little over 2 minutes at 11 m/s, about 1 minute boosting |
| Link | 160 m in the open, less behind hills, under the cave roof, in static haze and in storms |
| Ceiling | 32 m above the ground below it |
| Recharge | In your pack, within 6 m of any machine on a network with power to spare (30 W), or R with a power cell |

## What it gives

- **Chart**: the ground below it, through the same survey the player's own feet do.
- **Tags** for the whole crew: ore deposits (30 min, or until mined out), creatures (90 s, where they were), and hazards:
  vents, thin air, the cave mouth. A tag needs range, the view cone and a clear line. Shown on the map, the compass
  (nearest four) and as brackets in the drone's picture.
- Creatures you have never scanned are only "Movement". Ambushers in hiding are not tagged at all.
- A lamp, and the ordinary ping at whatever it looks at.

## What can go wrong

- **Heat**: nine seconds low over a vent and the motors cut out. Hot air also costs battery.
- **Wind**: a gale or a planet-wide storm pushes it and costs battery.
- **Teeth**: below 7 m creatures notice it the way they notice a player, from a shorter distance. Grazers shy off, hunters
  come, and anything within 4.5 m of the ground can be knocked down. Above that it is safe.
- **Link**: a warning at 30 %, static in the picture, and at zero it turns round by itself.

## It always comes back

One drone is always one thing: an item in one inventory or one entity in the world.

| What happens | Then |
|---|---|
| E, link lost | Flies back and into the pack; with a full pack it lands beside you |
| Something is in the way | Climbs over it; after four tries it lands where it is |
| Knocked down, overheated, flat | Lies there, marked on map and compass. Pick it up, or Recall it from the map after 90 s |
| Owner dies or leaves | Flies to where they were and waits there, theirs |
| Saved in mid-flight | Loads lying beside its owner |
| Under the ground, outside the map | Put back beside its owner within a second |

Recall works on an empty battery too. That is deliberate: a walk of 160 m into the barrens to fetch it should be a choice.

## Authority

Same split as the vehicles. The pilot's client moves the drone (`DroneMotor`, twenty states a second); the host checks owner,
epoch, numbers, map, ground, ceiling, speed and climb against a budget, and puts a bad one back. Battery, heat, link, tags
and everything unpiloted run on the host. Each state change raises the epoch, so late packets of a former pilot are dropped.

The charge is part of the item id: `recon_drone#35` (`DroneCharge`, the same idea as bred seeds), so slots, crates and
pickups needed no change. Rounded down to 5 %, so landing never gains any.

## The view

There is only ever one camera: the player's own, moved out to the drone with `top_level`. Grass, weather, dust and sound
already follow the active camera, so they follow it out and back, and freeing the drone cannot lose the camera. No roll,
ever; the boost widening of the view follows the Camera motion setting. The static changes eight times a second at partial
strength and does not flash.
