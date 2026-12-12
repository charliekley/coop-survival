# Story bible

> Story direction (mysteries, hidden truth, layered beats, endings): see [story/STORY_BEATS.md](story/STORY_BEATS.md).

## Premise
The colony ship **Meridian** was jumping between stars when something reached into the jump and pulled
it off course, three light-years from any lane, into orbit around an uncharted world. The ship broke up
on descent. You and one other crew member made it down in an escape pod beside the largest piece of
the wreck. Everyone else is missing.

## The mystery
The planet has a **heartbeat**: a gravimetric pulse every 41 seconds, coming from deep under the
surface. It is a signal, and the Meridian is not the first ship it has caught. Alien monoliths
(the **Receivers**) are scattered across the surface. They are not ruins. They are still working, and
they respond to whoever scans them. Why were you pulled down, and who built a machine that catches ships?

## Beats
1. **Landfall (slice).** Survive at the crash site. Logs reveal the ship was *pulled*, not lost, and the
   navigation system logged a signal from grid 7-Kappa.
2. **The Receiver (slice hook).** Scanning the alien artifact turns your scanner's display into a star
   map that pulses with the heartbeat. The artifact was waiting for you.
3. **Other wrecks.** Older crash sites from other species and eras show you are one of many catches.
   Their logs tell how they tried to leave, and failed.
4. **The Source.** Under the surface is an ancient machine: half beacon, half trap, built by a
   civilization that needed someone to answer. The missing crew went to it.
5. **The Choice.** Repair the Meridian's beacon to call for rescue (and lure more ships), or shut the
   heartbeat down for good (and maybe strand yourselves).

## Characters (via logs)
- **Capt. Ines Okafor:** steady. Her last log is the first thing you read.
- **Chief Engineer Tomás Reyes:** the first to notice the pulse. Missing; his trail leads to the cave.
- **NAV (ship AI fragment):** clipped, automated, and honest about what it measured.
- **Pilot Dev Halloran:** flew the separated aft section down; points survivors at its life support.
- **Botanist Sun Wei:** ran the hydro deck; dry notes about paste-culture.

## Delivery
- **Data logs** (`data/logs/*.tres`): `DataLogDef` with author, timestamp, body, arc and order. Placed
  in the world by `spawn_poi` + `spawn_offset`, or granted by scans (`ScannableDef.grants_log`).
- **Signal beacons** (future): a scannable or machine that triggers a log and reveals a POI.
- **Alien ruins / Receivers:** scannables whose scans unlock blueprints and grant logs.
- **Environmental storytelling:** wreck layout, scorch trails pointing to the cave, bioluminescent
  flora pulsing in time with the heartbeat at night.

Adding story content is data only: add a `.tres` to `data/logs/`, set `spawn_poi` (or reference it from
a scannable), done. New POIs are added in `GameEnvironment` (agent F).

## Slice content
At the crash site: *Captain's Log: Final Entry*, *Engineering: Gravity Anomaly*, *Navigation Data
Fragment*. Scanning the artifact grants *Artifact Resonance*.
At the aft section wreck (~200 m north, arc `aft`): *Aft Section: Separation* on the ground; scanning
both life-support condensers grants *Hydroponics: Maintenance Note*.
**Reyes's trail (arc `trail`):** *Field Note: The Lights Breathe* (glow grove), *Survey Stake 7-K* (ore
field: the deposits line up on 7-Kappa) and *Reyes: Last Entry* (inside the crystal cave: the tunnel goes
down; "get a signal out first"), which points players at the Act 1 ending.
**Act 1 ending (arc `finale`):** alien alloy from the artifact's blueprint rebuilds the beacon as a Signal
Array. Powered long enough, it transmits; everyone receives *Signal Sent* (auto-opens): the reply comes
from 7-Kappa, 2 km down, and the heartbeat speeds up. Sets up beats 3-5.
