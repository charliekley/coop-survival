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

## Implementation notes (agent I)

**Code:** `autoload/platform.gd` (init, identity, `+connect_lobby`, `join_requested`), `net/steam/steam_transport.gd`,
`net/steam/lobby_code.gd`, `net/steam/steam_constants.gd`. Nothing references the `Steam` class by name; the
singleton is fetched with `Engine.get_singleton("Steam")` and called dynamically, so the project parses and
runs without the addon. Tests use `FakeSteam` / `FakeSteamPeer` (`tests/unit/steam/`) and need no addon.

**GodotSteam API used (verify on a real install).** Methods: `steamInitEx(false, app_id)` (fallback
`steamInit(false, app_id)`), `run_callbacks`, `getSteamID`, `getPersonaName`, `loggedOn`, `createLobby(type, max)`,
`setLobbyData`, `setLobbyJoinable`, `joinLobby`, `getLobbyOwner`, `getLobbyData`, `leaveLobby`,
`activateGameOverlayInviteDialog`, `addRequestLobbyListStringFilter(key, value, 0)`,
`addRequestLobbyListDistanceFilter(3)`, `requestLobbyList`, `getNumLobbyMembers`, `getLobbyMemberLimit`.
Signals: `lobby_created(connect, lobby_id)`, `lobby_joined(lobby_id, permissions, locked, response)`,
`join_requested(lobby_id, steam_id)`, `lobby_match_list(lobbies)`. Peer: `ClassDB.instantiate("SteamMultiplayerPeer")`,
`create_host(0)`, `create_client(owner_steam_id, 0)`. Enum ints are copied into `SteamConstants`
(lobby types 1/2, distance worldwide 3, enter-success 1, init OK 0).

**Assumptions.**
- `steamInitEx` returns `{status, verbal}` with status 0 = OK; legacy `steamInit` is accepted with status 0 or 1, and
  in every case `getSteamID() > 0` and `loggedOn()` must hold.
- Host creates the `create_host(0)` peer first, then the lobby; clients connect to the lobby owner's SteamID
  (the owner is the host and stays so; no host migration). If your GodotSteam version has a different peer API
  (older `create_host(port, options)` / lobby-based peers) `SteamTransport.host/join` need adjusting; they return
  `ERR_UNAVAILABLE` / emit `join_failed` rather than crash.
- The overlay "Join Game" callback is `join_requested`; if the build exposes it under another name the
  Platform connects nothing (the `+connect_lobby` argument still works).
- With App ID 480 other developers' lobbies exist, so lobbies carry `landfall_lobby=1` + `landfall_proto`; a
  join to a lobby without the tag or with another protocol fails with a readable message.
- Lobby codes: `LF-XXXXXXX-C` (low 32 bits of the lobby id, Crockford base32, odd-weighted check char); `LG-...`
  long form for unusual ids; plain decimal ids also accepted.
- A `steam_appid.txt` next to the exe (or in the project dir) overrides App ID 480.

**Install / test procedure (Charlie).**
1. Get GodotSteam GDExtension 4.x (Steamworks SDK 1.65) from Codeberg (`codeberg.org/godotsteam/godotsteam`,
   releases) or the Godot Asset Library; run `tools/install_godotsteam.(sh|ps1)` or unpack into `addons/godotsteam/`.
2. Put `steam_appid.txt` containing `480` next to `Landfall.exe` (and in the project dir for the editor).
3. Two PCs, two different Steam accounts (App 480 needs no purchase), both logged in and friends with each other.
   The host chooses Host (Steam) and shares the lobby code or uses Invite; the friend uses Join by code or accepts
   the Steam invite.
4. Windows Firewall may prompt for the game on first run; allow it. Steam relay needs only outbound traffic.
5. Check the status text (`Platform.get_steam_status_text()`) first: it must read "Steam: connected as <name>".
