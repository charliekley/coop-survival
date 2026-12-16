class_name ToastHost
extends VBoxContainer
## Stack of short-lived messages (top-right). `push(text, kind)` fades each out automatically.

enum Kind { INFO, GOOD, WARN, BAD }

const LIFETIME_S := 4.0
const FADE_S := 0.6
const MAX_TOASTS := 6


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override(&"separation", 6)


func push(text: String, kind: Kind = Kind.INFO) -> void:
	if text == "":
		return
	while get_child_count() >= MAX_TOASTS:
		var old := get_child(0)
		remove_child(old)
		old.queue_free()
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var variation := &"" 
	match kind:
		Kind.GOOD: variation = UiStyle.VARIATION_GOOD
		Kind.WARN: variation = UiStyle.VARIATION_WARN
		Kind.BAD: variation = UiStyle.VARIATION_BAD
	var l := UiStyle.label(text, variation)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(l)
	add_child(panel)
	if is_inside_tree():
		var tw := panel.create_tween()
		tw.tween_interval(LIFETIME_S)
		tw.tween_property(panel, "modulate:a", 0.0, FADE_S)
		tw.tween_callback(panel.queue_free)


func get_texts() -> PackedStringArray:
	var out := PackedStringArray()
	for c: Node in get_children():
		if not c.is_queued_for_deletion():
			var l := c.get_child(0) as Label
			if l != null:
				out.append(l.text)
	return out
