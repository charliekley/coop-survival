class_name CraftingService
extends WorldService
## Recipes: personal ("hand") crafting and station crafting (fabricator).
## OWNER: agent C (crafting/unlocks). STUB: implement the contract below.
##
## Server validates: recipe exists, unlocked for the player (world.unlocks.is_recipe_unlocked),
## station matches (hand, or a station entity within reach whose MachineDef.station == recipe.station),
## inputs present -> take inputs, wait craft_time, give outputs (overflow is dropped/kept queued).

signal craft_started(player_key: String, recipe_id: String, duration: float)
signal craft_finished(player_key: String, recipe_id: String)
signal craft_failed(player_key: String, recipe_id: String, reason: String)


## Client: craft a recipe. station_entity_id = 0 for hand crafting.
func request_craft(_recipe_id: String, _station_entity_id: int = 0) -> void:
	pass


## Works on server and on the owning client (uses mirrors). "" = OK, else a reason.
func check_craft(_player_key: String, _recipe_id: String, _station: String = "hand") -> String:
	return "not implemented"


## Recipes for a station that this player has unlocked.
func get_available_recipes(player_key: String, station: String) -> Array[RecipeDef]:
	var out: Array[RecipeDef] = []
	for r: RecipeDef in Content.recipes_for_station(station):
		if world.unlocks.is_recipe_unlocked(player_key, r.id):
			out.append(r)
	return out


## Server: craft without a request (tests, bots). Returns "" on success.
func server_craft(_player_key: String, _recipe_id: String, _station: String = "hand") -> String:
	return "not implemented"
