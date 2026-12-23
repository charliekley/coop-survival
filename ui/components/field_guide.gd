extends HBoxContainer
## Static plates from the in-game models. Only the open page needs an atlas region.
const PLATES := preload("res://assets/icons/fauna.webp")
const PLATE_COLUMNS := 4
const PLATE_COUNT := 8
## Entries past the shared atlas bring their own picture.
const GIANT_PLATE := preload("res://assets/icons/fauna_cradleback.webp")
const IDS := ["lantern_grazer","drifter","moss_leviathan","glimmer_swarm",
	"wreck_crawler","spire_mantis","burrow_maw","stalker","cradleback"]
const HABITATS := ["Meadows","Grove canopy","Glow grove","Barrens and groves",
	"Aft wreck","Badlands","Sand flats","Open ground","Beyond the rim"]
const NOTES := [
	"At dusk the adults called across the nest. The little amber one answered a note higher. By morning they were drinking from the same leaf.",
	"The bell wrinkled and the fins folded in. Then the dust hit. I should have packed up when it did.",
	"There's a whole garden up there. I watched one violet cap travel half a kilometre without leaving its roots.",
	"I shut off my lamp and watched the cloud peel away. My oxygen gauge settled a few seconds later.",
	"The little orange vents match the dying engines. I counted three before I noticed the fourth moving.",
	"Every spire cast a long shadow at dusk. One of the shadows bent at the knee.",
	"The sand was still. Then a ring of little hairs leaned toward my boots.",
	"A drifter squealed. I killed my light and stood still. Six feet went thundering past me after it.",
	"A mountain changed places at dusk. I counted legs until the light went. Everything that lives here had stopped eating to listen."
]
var _world: World
var _index := VBoxContainer.new()
var _page := VBoxContainer.new()
var _selected := -1
var known := PackedStringArray()


func setup(world: World) -> void:
	_world = world
	add_theme_constant_override("separation",18)
	_index.custom_minimum_size.x = 290
	add_child(_index)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(panel)
	panel.add_child(_page)


func open() -> void:
	known.clear()
	for id: String in IDS:
		if _world.unlocks.get_scan_count(_world.local_player_key(),"bio_"+id)>0:
			known.append(id)
	if _selected<0 or not known.has(IDS[_selected]):
		_selected = -1 if known.is_empty() else IDS.find(known[0])
	_show_entry(_selected)


## The Cradleback is no CreatureDef (nothing spawns or fights it): its scan entry describes it.
static func _species(slot: int) -> ContentDef:
	var animal := Content.get_creature(IDS[slot])
	return animal if animal != null else Content.get_scannable("bio_"+IDS[slot])


func _show_entry(slot: int) -> void:
	if slot>=0 and (slot>=IDS.size() or not known.has(IDS[slot])):
		return
	_selected = slot
	UiStyle.clear_children(_index)
	UiStyle.clear_children(_page)
	_index.add_child(UiStyle.label("FAUNA     %02d  /  %02d" % [known.size(),IDS.size()],UiStyle.VARIATION_GOOD))
	for i in IDS.size():
		var unlocked := known.has(IDS[i])
		var label := _species(i).display_name if unlocked else "Unobserved"
		var b := UiStyle.button("%02d     %s" % [i+1,label])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.button_pressed = i==slot
		b.disabled = not unlocked
		b.pressed.connect(_show_entry.bind(i))
		_index.add_child(b)
	if slot<0:
		_page.add_child(UiStyle.spacer())
		_page.add_child(UiStyle.label("No observations yet",UiStyle.VARIATION_TITLE))
		_page.add_child(UiStyle.label("Hold the scanner on a living animal within 14 m. One of them can be read from anywhere.",UiStyle.VARIATION_DIM))
		_page.add_child(UiStyle.spacer())
		return
	var species := _species(slot)
	_page.add_child(UiStyle.label(species.display_name,UiStyle.VARIATION_TITLE))
	_page.add_child(UiStyle.label("FIELD NOTE    /    "+HABITATS[slot],UiStyle.VARIATION_GOOD))
	var photo := TextureRect.new()
	if slot<PLATE_COUNT:
		var tile := AtlasTexture.new()
		tile.atlas = PLATES
		tile.region = Rect2(512*(slot%PLATE_COLUMNS),288*floori(slot/float(PLATE_COLUMNS)),512,288)
		tile.filter_clip = true
		photo.texture = tile
	else:
		photo.texture = GIANT_PLATE
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	photo.size_flags_vertical = SIZE_EXPAND_FILL
	_page.add_child(photo)
	for paragraph: String in [NOTES[slot], species.description]:
		var line := UiStyle.label(paragraph,UiStyle.VARIATION_DIM if paragraph==species.description else &"")
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_page.add_child(line)
