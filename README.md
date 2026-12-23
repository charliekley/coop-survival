# Landfall

First-person solo and co-op survival on an alien planet. Crash-land, scavenge, scan wreckage to learn
blueprints, build a base, power it, automate production, and survive the night.

> **Engine: Godot 4.7.2-stable (standard, not .NET).** Use exactly this version.

---

> **New here / testing the latest work?** Follow [docs/GETTING_STARTED.md](docs/GETTING_STARTED.md).

## Just want to play? (no Godot needed)

1. Go to the repo's **Actions** tab on GitHub → the latest green **CI** run on `main` →
   **Artifacts** → download `Landfall-windows.zip`. Other branches build Windows only when started by
   hand: **Actions → CI → Run workflow** → pick the branch (the zip appears on that run after ~5 min).
2. Unzip anywhere (e.g. `Documents\Landfall`) and run `Landfall.exe`.
   - Windows SmartScreen may warn about an unknown app: **More info → Run anyway**.
   - The first time you host, Windows Firewall asks about network access: allow **Private networks**
     (needed for Direct IP/LAN; Steam play works through Steam's relay).
3. For Steam play, have Steam running and logged in before starting the game.

## Set up the project (first time, Windows)

1. **Install Git** with **Git LFS**: <https://git-scm.com/download/win> (LFS is included; keep the
   defaults). Open *Git Bash* once and run `git lfs install`.
2. **Install Godot 4.7.2**: download *Godot Engine 4.7.2 – Windows 64-bit* (standard, **not** .NET)
   from <https://godotengine.org/download/archive/4.7.2-stable/>. It's a single `.exe`; put it
   somewhere like `C:\Tools\Godot\` (no installer).
3. **Clone:**
   ```bash
   git clone https://github.com/charliekley/coop-survival.git
   cd coop-survival
   git lfs pull
   ```
4. **Open:** start Godot → **Import** → pick `coop-survival/project.godot` → **Import & Edit**. The first
   import takes a minute.
5. **Steam support (optional but needed for online play):** install the GodotSteam addon — see
   [Steam setup](#steam-setup). Without it the game still runs (solo + Direct IP).

## Play from the editor

- Press **F5** (Play). Main menu → **Play Solo** → pick/enter a world name → you're in.
- Controls: **WASD** move, **Shift** sprint, **Space** jump (hold in the air with a Thruster Pack to fly), **mouse** look, **E** interact,
  **Left click** use tool (hold to repeat, hold the scanner on things to scan), **1–8 / wheel** hotbar,
  **Tab** inventory & crafting (Shift-click Craft for up to 5), **B** build menu, **R** rotate piece, **X** deconstruct, **J** research,
  **L** logs, **M** map, **T** ping a spot for your friend, **Q** eat/drink selected item, **Esc** pause.
- **Playtest cheats:** launch with `-- --solo --cheats` (editor: *Debug > Customize Run Instances*, or
  *Project Settings > Editor > Run > Main Run Args*). On the host: **F6** unlock everything + late-game kit,
  **F7** next dust-storm phase, **F8** skip 6 hours, **F9** refill stats, **F10** spawn the next creature kind in front of you,
  **F11** jump to night, **F12** freeze/unfreeze creature AI. Handy for trying storms and the
  Signal Array ending without hours of progression.

## Refit update

Look for damaged relays in hull debris. The broken solar array scan unlocks the Modification Bench under Processing. It draws 8 W. If you already picked the wreck clean, two metal plates and resin give you a replacement relay.

Restore the wiring for a Reserve module or strip the relay for parts. Equip one module at a time in the backpack. To specialize, move Reserve back to your pack and choose Prism for scanning, Torque for the mining drill or Gill for thin air. Reset sacrifices the rare parts. Swapping intact modules is free. Everything is available in solo play.

## Touch update

The left glove reaches for plants and crates, then returns to the tool. Try the drill at a terminal. Aiming with a heavy tool takes a little longer for the hands to follow. Camera control and hit timing stay immediate.

Processors now go quiet when idle. Listen for a double beat at the smelter, a fan at the oxygenator and a motor at the extractor. A descending alert signals lost power under load or a full output. Works in existing solo worlds.

## Echo update

Listen for a clipped, high call just before a herd scatters. A drifter can pick up the warning from a lantern grazer ten metres away. Keep still in the dark and a stalker may turn after nearby prey. It commits when it charges and gives up for a few seconds after two misses.

Try walking from the meadow onto a metal deck, then into shelter. The ring dies away inside. The badlands and barrens have their own crunch underfoot. Existing saves work without conversion.

## Hearth update

Look for a low ring of woven grass in the meadow. Lantern grazer families drink at the central dew cup around sunrise, walk out to forage and gather again at dusk. A storm warning can send them home early. Approach quietly with the flashlight off to watch. Juveniles have a warm coat, a higher call and a smaller silhouette.

New families appear in existing solo and co-op worlds. Older animals keep their original wandering routine until the population turns over. The nest is scenery. Following the animals is optional.

## Wildlight update

Equip a crafted scanner, aim at a living creature within 14 m and hold primary use for just over a second. Open the PDA with Tab and choose Field guide. The eight species each have a portrait, habitat, field note and behavior entry. This collection is optional and can be completed alone. The small ribbonwings over the grass are ambient wildlife.

Watch for regional markings and light beneath the canopy after dusk. Up to two nearby instruments cast light onto the base at night. Light from the diagnostic console remains during blackouts.

## Relay update

Scan the broken solar array to unlock the Base Console. Build one using two metal plates, one quartz and one copper ore. The console works without power. Check production on its grid, the air at the console and supplies in built crates within 24 m. Under Hull finishes, choose a preset or mix two colors and a surface finish. Applying or restoring paint affects your structures within 24 m.

Scan two extractor fragments to unlock the Weather Station. Connect it to 3 W for outdoor hazards and a countdown to the next storm or clearing. Read it at the mast or on a connected console. If multiple stations share a network, the console shows the nearest powered reading.

## Haven update

Open Build → Decor for a writing desk, supply rack, grove planter, quartz showcase or framed print. These are decorative. The existing sleeping cot still sets your respawn point and lets you sleep through the night.

Scan two auto-extractor fragments to unlock Automation. Sensor Door opens as you approach. Press E from outside the threshold to hold it closed until everyone leaves the approach. Place two Airlock Gates on opposite walls of the same floor tile. Open the first, step to the middle, then use the far gate. The first closes before the second opens. Clear any occupied doorway before trying again. These are interlocking doors. They use the existing base shelter and oxygen rules.

## Homeward update

With the builder equipped, aim at a freestanding machine or storage crate you built. Press **Shift+X** to move it, **R** to rotate, left click to confirm or right click to cancel. If you changed the dismantle key, hold Shift with that binding. Stay within reach of both ends. The source stays in service until the server accepts the move. Machines keep their inventory and settings. Power and transport links depend on the new location. A change of ore restarts automatic extraction.

Open Structures for Panoramic Wall and Glass Ceiling. They use normal wall and roof slots. Glass ceilings let daylight reach growbeds while keeping the room sheltered. Night, storms and opaque roofing can still limit light.

Look for the sunset print near the bunk and the loose ceiling panel over the pod printer. These details need no interaction.

## Afterglow update

Play solo or host a shared world. Existing worlds keep their scan discoveries. Visit the torn bow, take a second look at late wrecks and check the new mineral seams. Six production machines move with the current batch.

The builder marks edges with diamonds and changes the direction marker to an X when blocked. Downhill foundations extend their feet automatically. Press **Ctrl+Z** (Command+Z on macOS) with the builder equipped within **12 seconds** to undo your last paid placement for a full refund. Stay in dismantling range. Reloading clears the undo window. Normal dismantling still has a material cost.

## Traverse update

The scanner and wreck core still unlock navigation. Open **M** and right-click a point for horizontal distance and compass bearing. **Pin pod** replaces the current waypoint. **Clear pin** removes it. The map fills in near your location first. Zooming changes the grid spacing and scale.

Run the following from a Godot 4.7.2 project after import.

- `godot --headless res://tools/pose_audit.tscn` checks held mesh bounds against the near plane. Review fingers and sleeve seams separately.
- `godot --headless res://tools/equip_bench.tscn -- --cold` starts switching without warm-up. Selection CPU time excludes later model creation and GPU work.
- `godot --headless res://tools/field_bench.tscn -- --stress --samples=60` reports map open time, fill frames, longest slice and factory timings.

## Research update

Press **J** to browse five research groups. Pick a blueprint to see the scan or study it needs. Hover over a result for its costs. Where available, the footer links to a related blueprint.

Scan the solar array for Power Systems and two extractor fragments for Automation. Use the full fabricator and smelter to make two metal plates, one glass and one copper wire. Build the **Research Terminal** under Processing. Connect it to 10 W and interact with it to spend a specimen on a permanent personal recipe. All studies are optional in solo play.

| Study sample | Crafting ingredients after analysis | Result | Station |
|---|---|---|---|
| Chitin shard | One more shard and a water bulb | 2 filtered waters | By hand |
| Spore sac | One more sac and a plant fiber | 1 medkit | By hand |
| Lumen cap | One more cap and a plant fiber | 3 resin | Full fabricator |

## Reclaim update

- Before unlocking the compass, a distress readout points to the closest dropped backpack. Extra items stay in the pack until you make space.
- Choose **Track recipe** to pin one design for this session. It shows backpack contents only. At a station, **Craft with parts** includes nearby crate stock. Review the total before clicking. The station can only make components it knows how to print. Extra batch outputs return with the final item.
- Open **Queue** for estimated job times. **Make next** moves a later job behind the active one. Canceling a combined job refunds the materials you actually spent.
- Scan the solar wreck for the **Salvage Recycler** under **Processing**. Scan two extractor fragments to unlock the automation recipes for copper wire. Build with three metal plates, two stone and one copper wire. Supply 15 W. Insert three scrap metal for one iron ore, or dismantle spare gear. The press starts automatically. Removing the input stops it. Transfer links cannot feed the press.
- The builder reserves space at the pod hatch, log pickups and scan props. Existing structures stay intact.

## Foundation update

See [the 80-item tracker](docs/LANDFALL_BACKLOG.md) for progress.

- Choose **Backups** beside a saved world to make a separate recovered copy. If the primary save is missing or damaged, choose **Recover**. The original folder stays intact.
- In the crafting book, use **Find a recipe** to search known designs by name. **Star** saves a favorite for this profile. **Favorites** filters the current station.
- Open **Queue** during fabrication to cancel one job. Materials return to the backpack even if some came from nearby storage. If they will not fit, the job stays in the queue. Free space before retrying.
- Keep holding the scanner through a brief aim slip. Progress pauses for up to 0.22 seconds. Releasing the button or switching targets resets the scan.

## The Last Crossing

Choose **Play Solo** for the entire campaign, including every blueprint, clue and ending. No server or Steam installation is required. Use a new world for the opening. Your first transmission arrives through the scanner. **L** reopens the channel. In solo, the map, logs and pause menu stop the clock. Crafting screens keep machines running.

Clear surface air slowly refills the suit. Storms, spores, thin air and hot vents interrupt the filter. The pod, air tethers and sealed bases give rapid refills. A full tank stays out of the way on clear ground.

In build mode, aim at an edge to extend the deck. Hold left click while sweeping across grid cells. Shift aligns free pieces to quarter metres, Shift + R rotates backward and Esc cancels the preview. Construction uses backpack stock. See the PDA for detailed tasks.

## First expedition

Start a new world to see the whole opening. Gather two scrap metal from hull debris and one plant
fiber from Fiberleaf. Return to the escape pod and use **E** on the damaged fabricator to print
your scanner. Select it and hold the left mouse button on the wreck's fabricator core.

Twist fiber into rope in the backpack or at the printer. Make your pickaxe and builder at the pod.
Mine quartz, then use **B** with the builder equipped to place a full fabricator under **Processing**.
It costs four scrap and two quartz. It keeps every basic recipe, prints basics in 25% less time
and adds precision parts and equipment. Further scans reveal more designs.

Printing a scanner restores the compass. The wreck's fabricator core unlocks **M**. The survey records
your path from the start, including the walk to the wreck. Use **Near me** or **Whole map** to switch
scales. Right-click to pin a destination and click the pin again to clear it. A world saved before
this update starts recording terrain when you return. A recovered fabricator blueprint keeps both
navigation systems online. Survey landmarks for suit upgrades.

### Powered field equipment

Find both pieces in **Build → Utility** after scanning their source.

- **Ore Relay** · Scan the Solar Array Wreck. Supply 12 W and open the map to pin the nearest deposit of each mineral on surveyed ground within 125 m of the relay.
- **Recovery Pod** · Scan a Mender Frond. Supply 16 W and stand within 3.5 m to regain 4 health per second up to 80. Keep a medkit for the last 20 or for travel.


The crafting book has category tabs and up to nine recipes per page. Follow a marked ingredient to
its recipe and use the return button to work back through the chain. The backpack shows known designs
across stations. Each printer shows the recipes it supports. In construction, select a model to
inspect its costs and unlock requirements before starting placement.

See [Performance checks](docs/PERFORMANCE_CHECKS.md) for the two benchmark scenes.

## Play together

### Over Steam (different networks: the normal way)
1. Both: Steam running and logged in, GodotSteam installed (or both use the CI build).
2. Host: main menu → **Host (Steam)** → choose or create a world. The pause menu shows a **lobby code**
   and an **Invite friends** button (opens the Steam overlay; Shift+Tab also works).
3. Friend: accept the Steam invite (or right-click the host in the Steam friends list → **Join Game**),
   or main menu → **Join by code (Steam)** → paste the lobby code (looks like `LF-7K2Q9XD-4`; dashes
   and letter case don't matter).
4. You need **two different Steam accounts** on two PCs, and you must be Steam friends (lobbies are
   friends-only). One account can't be in its own lobby twice.
5. Steam traffic goes through Valve's relay: no port forwarding. If the host quits, everyone is
   disconnected; the world stays on the host's PC.

### Direct IP (same house / LAN / testing)
- Host: **Host (Direct IP)**. The pause menu shows your LAN address (port **24565**, UDP).
- Friend: **Join (Direct IP)** → type `192.168.x.y` (or `192.168.x.y:24565`).
- Over the internet this needs port forwarding of UDP 24565 on the host's router; use Steam instead.

### Two instances on one PC (development)
- Double-click `tools\run_two_instances.bat` (set `GODOT` inside it to your Godot exe path), or in the
  editor: *Debug → Customize Run Instances…* → enable multiple instances → 2 instances with arguments
  `-- --host --profile=p1` and `-- --join=127.0.0.1 --profile=p2`.

## Saves

The **host** keeps the world. Files are in
`%APPDATA%\Godot\app_userdata\Landfall\saves\<world name>\world.json` (exported build:
`%APPDATA%\Landfall\saves\...`), with `world.json.bak1-3` backups. The game autosaves every 3 minutes and
when the host leaves or quits. Your friend's inventory, position and unlocks are stored in the host's save
under their Steam ID, so they're restored when they rejoin.

## Steam setup

Development uses Valve's public test **App ID 480** ("Spacewar"). In Steam the game shows as Spacewar.

1. Install the **GodotSteam GDExtension** (version 4.x, built for Godot 4.7) into `addons/godotsteam/`:
   - In Godot: **AssetLib** tab → search **GodotSteam GDExtension** → Download → Install (keep the
     `addons/godotsteam` path), then restart the editor. *or*
   - From the release page (<https://codeberg.org/godotsteam/godotsteam/releases>) download the
     *GDExtension* zip and run `tools\install_godotsteam.ps1 path\to\the.zip` (or
     `tools/install_godotsteam.sh` on Linux).
2. Create `steam_appid.txt` containing `480` next to `project.godot` (for editor runs) and next to
   `Landfall.exe` (for exported builds). It's git-ignored; the CI zip already includes it.
3. Run with Steam open. The main menu shows "Steam: connected" when it works.


## Run the tests

```bash
tools/run_tests.sh                     # Linux/macOS/Git Bash, needs `godot` on PATH (or GODOT=...)
```
Windows (PowerShell): `& "C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json`

**In the editor:** open the **GUT** tab at the bottom → **Run All**. The test folders are filled in
automatically the first time you open the project (by the small `addons/landfall_editor` plugin; if the
panel still says "You do not have any directories set", add `res://tests/unit` and
`res://tests/integration` in its settings and tick *Include Subdirectories*). A full run takes a few
minutes: the multiplayer tests start real hosts and clients on your PC (on 127.0.0.1 only, so no
firewall prompt). Expect "run in progress" for a while; the slow part is `tests/integration`.

## More docs
[AGENTS.md](AGENTS.md) (how the code is organised; start here to contribute) ·
[CONTRIBUTING.md](CONTRIBUTING.md) · [docs/GDD.md](docs/GDD.md) · [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) ·
[docs/ROADMAP.md](docs/ROADMAP.md) · [docs/PLAYTEST.md](docs/PLAYTEST.md) · [docs/STORY.md](docs/STORY.md) ·
[docs/decisions/](docs/decisions/) · [CREDITS.md](CREDITS.md)
