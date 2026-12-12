class_name GameConstants
extends RefCounted
## Project-wide constants. Tunable gameplay numbers do NOT belong here: put them in data/config/*.tres.

## Bump when the RPC/replication protocol changes incompatibly. Host and client must match.
const NET_PROTOCOL: int = 2
## Bump when the save format changes, and add a migration step in core/save/save_migrations.gd.
const SAVE_SCHEMA_VERSION: int = 2
## Name of the World node under a Session. Must be identical on host and clients (RPC paths).
const WORLD_NODE_NAME: String = "World"
## Group used to find the Session root from any node.
const SESSION_GROUP: StringName = &"session"


static func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
