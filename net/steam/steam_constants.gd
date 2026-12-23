class_name SteamConstants
extends RefCounted
## Values mirrored from the Steamworks / GodotSteam enums. We never reference the `Steam` class
## directly (it does not exist without the addon), so the few ints we need live here.

## Spacewar test app, shared by every developer. Lobbies are therefore tagged with our own metadata.
const DEV_APP_ID: int = 480
const APPID_FILE := "steam_appid.txt"
const SINGLETON_NAME := "Steam"
const PEER_CLASS := "SteamMultiplayerPeer"

# ELobbyType
const LOBBY_TYPE_PRIVATE: int = 0
const LOBBY_TYPE_FRIENDS_ONLY: int = 1
const LOBBY_TYPE_PUBLIC: int = 2
# ELobbyComparison
const LOBBY_COMPARISON_EQUAL: int = 0
# ELobbyDistanceFilter
const LOBBY_DISTANCE_WORLDWIDE: int = 3
# EResult / lobby lifecycle
const RESULT_OK: int = 1
const LOBBY_CREATED_OK: int = 1
const CHAT_ROOM_ENTER_SUCCESS: int = 1
const CHAT_ROOM_ENTER_NOT_ALLOWED: int = 3
const CHAT_ROOM_ENTER_FULL: int = 4
const CHAT_ROOM_ENTER_BANNED: int = 6
## steamInitEx status 0 = OK (k_ESteamAPIInitResult_OK); legacy steamInit uses 1 for OK.
const INIT_STATUS_OK: int = 0
const INIT_STATUS_OK_LEGACY: int = 1

# Lobby metadata
const KEY_LOBBY_TAG := "landfall_lobby"
const KEY_PROTO := "landfall_proto"
const KEY_WORLD := "world_name"
const KEY_HOST := "host_name"
const TAG_VALUE := "1"

const CONNECT_LOBBY_ARG := "+connect_lobby"
## Delay before announcing a launch-argument lobby so the main menu is up and App is connected.
const STARTUP_JOIN_DELAY_S: float = 1.0
const JOIN_TIMEOUT_MS: int = 15000
