class_name FakeSteam
extends RefCounted
## Stand-in for the GodotSteam singleton: same method/signal names, records calls, no network.

signal lobby_created(connect: int, lobby_id: int)
signal lobby_joined(lobby_id: int, permissions: int, locked: bool, response: int)
signal join_requested(lobby_id: int, steam_id: int)
signal lobby_match_list(lobbies: Array)

var init_status: int = 0
var steam_id: int = 76561198000000001
var persona: String = "Alice"
var logged_on: bool = true
var calls: Array = []
var lobby_data: Dictionary = {}   ## lobby_id -> {key: value}
var lobby_owner: int = 76561198000000002
var next_lobby_id: int = 109775241000000001
var auto_respond: bool = true     ## createLobby / joinLobby answer immediately
var join_response: int = 1
var callbacks_run: int = 0


func steamInitEx(retrieve_stats: bool = false, app_id: int = 0, _embed: bool = false) -> Dictionary:
	calls.append(["steamInitEx", retrieve_stats, app_id])
	return {"status": init_status, "verbal": "ok" if init_status == 0 else "Steam is not running"}


func run_callbacks() -> void:
	callbacks_run += 1


func getSteamID() -> int:
	return steam_id


func getPersonaName() -> String:
	return persona


func loggedOn() -> bool:
	return logged_on


func createLobby(type: int, max_members: int) -> void:
	calls.append(["createLobby", type, max_members])
	if auto_respond:
		lobby_created.emit(1, next_lobby_id)


func setLobbyData(lobby_id: int, key: String, value: String) -> bool:
	calls.append(["setLobbyData", lobby_id, key, value])
	if not lobby_data.has(lobby_id):
		lobby_data[lobby_id] = {}
	lobby_data[lobby_id][key] = value
	return true


func setLobbyJoinable(lobby_id: int, joinable: bool) -> bool:
	calls.append(["setLobbyJoinable", lobby_id, joinable])
	return true


func joinLobby(lobby_id: int) -> void:
	calls.append(["joinLobby", lobby_id])
	if auto_respond:
		lobby_joined.emit(lobby_id, 0, false, join_response)


func getLobbyOwner(_lobby_id: int) -> int:
	return lobby_owner


func getLobbyData(lobby_id: int, key: String) -> String:
	return str(lobby_data.get(lobby_id, {}).get(key, ""))


func getNumLobbyMembers(_lobby_id: int) -> int:
	return 1


func getLobbyMemberLimit(_lobby_id: int) -> int:
	return 4


func leaveLobby(lobby_id: int) -> void:
	calls.append(["leaveLobby", lobby_id])


func activateGameOverlayInviteDialog(lobby_id: int) -> void:
	calls.append(["activateGameOverlayInviteDialog", lobby_id])


func addRequestLobbyListStringFilter(key: String, value: String, cmp: int) -> void:
	calls.append(["addRequestLobbyListStringFilter", key, value, cmp])


func addRequestLobbyListDistanceFilter(d: int) -> void:
	calls.append(["addRequestLobbyListDistanceFilter", d])


func requestLobbyList() -> void:
	calls.append(["requestLobbyList"])


func call_names() -> Array:
	return calls.map(func(c: Array) -> String: return c[0])


func find_call(name: String) -> Array:
	for c: Array in calls:
		if c[0] == name:
			return c
	return []
