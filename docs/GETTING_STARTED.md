# Getting started: run the latest build in Godot and play around

Written for a Windows laptop. The newest work is on the branch **`claude/clever-mccarthy-6fff6j`**
(not `main` yet). About 20 minutes the first time.

## 1. Install the tools (once)

1. **GitHub Desktop** (easiest): <https://desktop.github.com>. Sign in with your GitHub account.
   It includes Git LFS, which the game's models and textures need.
2. **Godot 4.7.2, standard version** (not .NET):
   <https://godotengine.org/download/archive/4.7.2-stable/> → *Windows 64-bit*. It's a zip with one
   `.exe` inside. Unzip it somewhere like `C:\Tools\Godot\`. No installer. Use exactly 4.7.2: other
   versions rewrite project files.

## 2. Get the project (once)

1. GitHub Desktop → **File → Clone repository** → `charliekley/coop-survival` → pick a folder that is
   **not** inside OneDrive (e.g. `C:\Dev\coop-survival`; OneDrive fights with Godot's cache) → **Clone**.
2. Top bar: **Current branch** → choose **`claude/clever-mccarthy-6fff6j`**.
3. If it asks to download LFS files, say yes. Check: `assets\models\creatures\stalker.glb` should be
   about 1.5 MB, not a tiny text file. (If it is tiny: *Repository → Open in Command Prompt* →
   `git lfs pull`.)

Later, to get new work: open GitHub Desktop → **Fetch origin** → **Pull**.

## 3. Open it in Godot (once)

1. Run `Godot_v4.7.2-stable_win64.exe` → **Import** → select `coop-survival\project.godot` →
   **Import & Edit**. The first import takes a few minutes (models, textures). Some yellow warnings
   in the Output panel during the first import are normal.
2. Nothing else to set up: the project already starts with `--solo --cheats` when you press F5
   (it's saved in the project as **Project Settings → Editor → Run → Main Run Args**, visible with
   **Advanced Settings** ticked). `--solo` skips the menu and drops you straight into a world.
   Want the main menu instead? Clear that field. Pulling new versions keeps it.

## 4. Play

Press **F5** (or the ▶ button top right).

**Graphics:** on your laptop the game starts on **Low** by itself (integrated graphics detected). If
it runs smoothly, try **Esc → Settings → Graphics preset: Medium**, which looks much nicer. Every 41
seconds you'll hear and see the planet's heartbeat: a deep thump and a wave of glow.

Controls: **WASD** move · **Shift** sprint · **Space** jump · **mouse** look · **E** interact ·
**left click** use tool (hold on things to scan) · **1–8** hotbar · **F** flashlight · **Tab** inventory/crafting · **B** build · **M** map · **L** logs · **Esc** pause.

Cheats (host only, with `--cheats`):

| Key | Does |
|---|---|
| **F6** | unlock every blueprint + a late-game kit |
| **F7** | next dust-storm phase |
| **F8** | skip 6 hours |
| **F9** | refill health / oxygen / food / water |
| **F10** | spawn the next creature kind in front of you (press again for the next one) |
| **F11** | jump straight to night |
| **F12** | freeze / unfreeze creature AI (to look at them up close) |

## 5. Things to try

- **Meet a stalker:** F11 (night), then F10 until it says *Stalker*. Walk away into the dark and
  turn your flashlight on and off. It circles out of your light, flinches when you catch it in the
  beam, and tries to get behind you. Two of them work together. F9 if it gets you; F12 to freeze it
  and walk around it.
- **Every creature:** keep pressing F10: lantern grazers, drifters, wreck crawlers, the spire mantis
  (looks like a rock: walk up to it…), the burrow maw (only feelers show: keep moving), the glimmer
  swarm (night, drawn to your flashlight, drains oxygen), the moss leviathan (don't stand under it).
- **The biomes:** press **M** for the map: Teal Meadows around the crash, Glow Grove (purple, giant
  mushrooms), Rust Badlands (orange, ore), Crystal Barrens (pale, crystals). A toast tells you when
  you cross into one. Go at night too: the grove and barrens glow.
- **Landmarks** (on the map): Black monolith, Stone ring, Giant bones, Crystal geysers, Glowing pool,
  Lost pod (the compass points at its beacon).
- **Storms:** F7 a couple of times.
- **Co-op on one PC:** set 2 instances with `-- --host --profile=p1 --cheats` and
  `-- --join=127.0.0.1 --profile=p2`.

## If something goes wrong

- **Pink/black textures or missing models:** LFS files weren't downloaded (step 2.3), then in Godot
  **Project → Reload Current Project**.
- **"Godot version" warnings or lots of changed files:** wrong Godot version; use 4.7.2.
- **Very slow:** graphics preset Low, smaller window, close other apps.
- Send Claude a screenshot of the error (Godot's **Output** / **Debugger** panel at the bottom).
