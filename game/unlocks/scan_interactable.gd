class_name ScanInteractable
extends Interactable
## Interactable for scannable props: shows "Scan <name>" or "<name> (already scanned)" for the
## local player. Sits next to a Scannable node under the same StaticBody3D.

var scannable: Scannable


func get_use_prompt(_player: Player, _item_id: String) -> String:
	if scannable == null:
		return use_prompt
	var def := Content.get_scannable(scannable.scannable_id)
	var label := def.display_name if def else scannable.scannable_id
	var world := World.of(self)
	if world and world.unlocks.has_scanned_instance(world.local_player_key(), scannable.instance_key):
		return "%s (already scanned)" % label
	return "%s %s" % [use_prompt, label]
