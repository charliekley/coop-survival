# Vehicles: Pika scout and Mule crawler

Owner's brief (backlog 45): a personal scout to get around faster, then a larger mobile base. Both are ours in
shape and name; the feel of a small friendly field vehicle is the only thing borrowed.

## Roles

| | **Pika** (scout) | **Mule** (crawler) |
|---|---|---|
| Fantasy | a crew runabout: hop in, go, hop out | a slow field station you move once or twice a day |
| Seats | 1 (rider in the open, suit on) | 4 (one drives) |
| Stage | T2, first iron and circuits | T3+, titanium, umbral alloy, power cells |
| Cruise / boost | 14 / 19 m/s (sprint is 8.5 and tires) | 6.5 m/s, no boost |
| Slope: full grip / none | 30 / 43 degrees | 27 / 38 degrees |
| Cargo | 6 slots | 24 slots |
| Battery | 6 kJ, one power cell | 24 kJ |
| Use | 4 J/m, x2 boosting, light 2 W | 12 J/m, light 3 W |
| Range | about 1.5 km (0.75 boosting) | about 2 km, more with sun |
| Air and shelter | none: you breathe your tank | sealed cabin: air and shelter while the battery is above 0 |
| Other | headlight, power cell swap | bunk (respawn, sleep), fabricator, 30 W roof solar, charges scouts |

## Cost and blueprints

- **Pika**: 8 metal plate, 3 circuit board, 6 copper wire, 2 glass, 6 resin, 10 scrap metal. Blueprint
  `bp_scout` from the *wrecked runabout* beside the ship's lost aft section (one scan). No titanium, no
  barrens trip, no power cell needed: it charges from any powered base.
- **Mule**: 14 titanium plate, 6 composite plate, 8 circuit board, 4 power cell, 6 glass, 6 polymer,
  1 heat core, 2 umbral alloy. Blueprint `bp_crawler` needs two scans of *survey crawler hulks*: one at the badlands ore
  field, one by the barrens cave.
- Both are build pieces (Build menu, Vehicles), placed like a machine, refunded like one when dismantled.

## Energy

A parked vehicle within 8 m of a machine joins its power network as a battery. It takes the surplus (up to
60 W), and if there is none it sips from battery banks above 25 %. A dead Pika is full in about two minutes on a
healthy base. The Pika never feeds a base. A parked Mule does, down to a 20 % reserve, so it can run a camp of
a few machines; its roof panel makes 30 W in full sun, moving or parked. A Pika parked beside a Mule charges
from it. **Flat battery means limp mode (2.5 m/s), never stranded.** A power cell swap fills the Pika at once and returns
the empty cell.

## What they deliberately cannot do

- The Pika gives no air, no shelter and no storm cover, and hunters hear it from much further than footsteps.
- The Mule has a bed and one fabricator, but no smelter, furnace, chem lab, growbeds or oxygen refill faster
  than breathing cabin air. It is slow, cannot take steep ground and stops at anything as wide as itself.
  Its shelter does not stop vent heat. It costs more than a good base and burns more than its own sun makes.
- Neither climbs cliffs, swims through rock, fights, or leaves the map. Neither can be lost.

## Inside the Mule: parked only

Players walk around the cabin **only while it is parked**; while it moves everybody sits. Walking on a moving floor would
mean a second frame of reference for every player, creature, dropped item and collision, on every peer, at every ping.
When that goes wrong people fall through floors, and the owner asked for a robust thing. So:

- The driver's client holds the brake while anyone stands in the cabin ("Someone is still standing" on the readout). The
  host does not check this one itself: a modified driver could set off, and the person standing would end up on the ground.
- A passenger who asks to get up while it moves gets up when it stops, on their feet in the aisle.
- The ramp folds up as the hatch when it leaves and comes down to the ground when it parks. The panel beside the hatch
  steps you in or out on any ground, so nobody is ever shut in.
- It cannot be dismantled or recalled with anyone inside. "Set on clear ground" takes whoever stands in it along.
- Whoever respawns at the bunk while it is on the move wakes up in a free seat, or beside it when all are taken.

## Handling

Kinematic, no rigid bodies. Each physics tick the motor probes the ground under four wheels (terrain, rocks
and structures), follows or falls to it, applies grip by slope, then sweeps the hull box and slides along what it hits. Long
frames are cut in short substeps. The height field is a hard floor and the world edge a hard limit.
Grip fades with slope: past the limit uphill speed is taken away and gravity slides the vehicle down.
Players block it softly (it stops); small animals are nudged for a scratch; big ones stop it.

| Seated key | Does |
|---|---|
| Move | throttle, brake/reverse, steer |
| Sprint | boost (Pika) |
| Jump | handbrake |
| Flashlight | headlight |
| Secondary (right mouse) | first person / chase view |
| Rotate piece (R) | vehicle panel: cargo, energy, cell swap, repair, free it |
| Interact | brake to a stop and get out |

## Authority

- **Host**: existence, seats, cargo, energy, hull, dock, saves, and the motion of any vehicle nobody drives.
- **Driver's client**: the motion of the vehicle it drives, sent 20 times a second. The host rejects non-finite
  values, positions outside the map or under the ground, and movement beyond a speed allowance, and sends the driver
  back to the last good state. A correction number stops old packets from undoing it. Everyone else sees the host's relay, smoothed.
- Seats are given by the host in the order asked. The seat list is sent whole, so any peer can apply it twice or late.
- A driver who dies, leaves or is teleported loses the seat on the host first; the host then rolls the vehicle to a stop.
- Getting out: sides, then rear and front, then a wider ring, then on top, then the last clear place it drove through.
- Saves hold position, charge, hull and dock, never seats. A player saved while riding is saved beside the vehicle.

## Never lost

- The host checks every vehicle: under ground, outside the map or invalid means it is set down at the nearest good spot.
- **Free it** (panel) moves a stuck vehicle to the nearest clear, level ground.
- **Recall** (map screen) brings an empty vehicle back to its dock: where it was built, or last charged from a base. It costs a quarter of
  the battery.
- Left in the pod's doorway, the wreck's passage or on a scan site, it is moved aside.
- Hull damage slows a vehicle, and a repair (metal plates) restores it. Nothing destroys one.
