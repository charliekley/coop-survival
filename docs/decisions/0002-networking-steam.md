# 0002 — Networking: listen server, transport abstraction, Steam via GodotSteam

**Context.** Two players on different home networks (NAT). Need: host-authoritative world, LAN/dev
play without Steam, automated tests on Linux CI, and real play over Steam relay with friend invites.

**Decision.**
1. **Listen server.** The host's game is the authoritative server (`Session` in HOST mode); the host owns
   the save. Godot high-level multiplayer (RPCs, MultiplayerSpawner, MultiplayerSynchronizer).
2. **Transport abstraction** (`core/net/transport.gd`): `OfflineTransport` (solo), `EnetTransport`
   (direct IP, tests, LAN), `SteamTransport` (`net/steam/`). Gameplay code never knows which is used.
3. **Steam = GodotSteam GDExtension** (the "GDExtension / plugin" flavour, not the precompiled custom
   editor), because it works with the **stock Godot 4.7.2 editor**. Recent GodotSteam 4.x GDExtension
   releases ship the `SteamMultiplayerPeer` class inside the same extension (the old separate
   MultiplayerPeer plugin is no longer needed). Latest release seen: **v4.24 (Steamworks SDK 1.65)**.
4. **App ID 480** (Spacewar test app) for development. Because every developer shares 480, lobbies are
   tagged with metadata `landfall_lobby = "1"` and `landfall_proto = <NET_PROTOCOL>` and searches filter
   on them. Joining: Steam friend invite / overlay "Join Game" (`join_requested` callback and the
   `+connect_lobby <id>` launch argument), plus a **lobby code** fallback (the lobby id, shown in the
   pause menu, typed in "Join by code").
5. **Optional at runtime.** All Steam access goes through `Engine.has_singleton("Steam")` /
   `ClassDB.class_exists("SteamMultiplayerPeer")`. Without the addon or a running Steam client the game
   runs solo/ENet and the Steam buttons are disabled with an explanation.
6. **Binaries are not committed.** `addons/godotsteam/` is git-ignored and installed by
   `tools/install_godotsteam.(sh|ps1)` from the GodotSteam release archive. CI downloads it too
   (URL in the `GODOTSTEAM_URL` repository variable) so the Windows build can include it.

**Open points for Charlie.**
- The GodotSteam project moved from GitHub to **Codeberg** (`codeberg.org/godotsteam/godotsteam`) in
  Nov 2026; the GitHub repos are archived and emptied. The build container used to bootstrap this
  repo could not reach Codeberg or the Godot Asset Library (network policy), so the exact release
  asset name was not verified and the Steam path is **untested on real Steam**. Install steps in README
  use the Asset Library entry "GodotSteam GDExtension 4.x", which is the simplest route for the editor.
- **Licensing:** GodotSteam is MIT. `steam_api64.dll` is part of the Steamworks SDK; Valve's Steamworks
  SDK Access Agreement permits redistributing the redistributable binaries with your game. Shipping the
  DLL in our CI build zip for private testing between two developers is within that; confirm before any
  public distribution. `steam_appid.txt` (containing `480`) is only for development builds.

**Consequences.** Steam logic is isolated in `net/steam/` + `autoload/platform.gd`; tests cover the
ENet path only. Real Steam play must be verified on two Windows PCs (docs/PLAYTEST.md).
