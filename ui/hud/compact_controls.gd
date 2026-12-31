class_name CompactControls
extends VBoxContainer
## A short, non-blocking first-run hint and a complete paged pause reference.
## Both keyboards and pads remain discoverable even before the first input.

var _page := 0
var _pages := 0
var _per_page := 0
var _pad := false
var _overlay := false


func _init(pad_first := false) -> void:
	_pad = pad_first


func _ready() -> void:
	name = "Compact"
	add_theme_constant_override("separation", 2)


func _clear() -> void:
	for line: Node in get_children():
		line.free()


func _text(copy: String, color: Color, pixels: int) -> Label:
	var label := Label.new()
	label.text = copy
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	return label


func _line(copy: String, color: Color) -> void:
	add_child(_text(copy, color, ControlsCard.BODY_SIZE))


func _pair(action: StringName) -> String:
	var keys := ControlsCard.glyphs_for_actions([action], false)
	var pad := ControlsCard.glyphs_for_actions([action], true)
	return _ordered(keys, pad)


func _ordered(keys: String, pad: String) -> String:
	return "%s / %s" % ([pad, keys] if _pad else [keys, pad])


func _desktop_row(title: String, keys: String, accent: bool = false) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	add_child(row)
	var caption := _text(title, Palette.CANOPY_HAZE, 20)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	row.add_child(_text(keys, Palette.BLANKET_OCHRE if accent else Palette.RIM_LIGHT, 20))


func _shortcut(action: StringName) -> String:
	var group := (
		(
			ControlsCard
			. GROUPS
			. filter(func(item: Dictionary) -> bool: return action in item["actions"])
			. front()
		)
		as Dictionary
	)
	return ControlsCard.short_bindings(ControlsCard.glyphs_for_group(group, _pad))


func _lesson(view: Vector2) -> Rect2:
	var full := view.y >= 640
	var inset := 24.0 if view.x >= 1240 and view.y >= 720 else 8.0
	add_theme_constant_override("separation", 5 if full else 2)
	add_child(_text("RANGER BASICS", Palette.BLANKET_OCHRE, 24))
	_desktop_row("Move", _shortcut(&"move_forward"))
	_desktop_row("Look", _shortcut(&"look_up"))
	_desktop_row("Lock on", _shortcut(&"lock_on"), true)
	if full:
		_desktop_row("Switch target", _shortcut(&"lock_switch_left"))
	_desktop_row("Light attack", _shortcut(&"attack_light"))
	_desktop_row("Heavy attack", _shortcut(&"attack_heavy"))
	_desktop_row("Dodge", _shortcut(&"dodge"))
	if full:
		_desktop_row("Call cat", _shortcut(&"call_mount"))
	add_child(HSeparator.new())
	_desktop_row("All controls", _shortcut(&"pause"))
	_desktop_row("Dismiss", _shortcut(&"interact"), true)
	return Rect2(inset, 112.0 if inset > 8 else 94.0, minf(360, view.x * 0.36), 0.0)


func quick_help(view: Vector2) -> Rect2:
	_clear()
	_overlay = true
	if view.x >= 960 and view.y >= 500:
		return _lesson(view)
	add_theme_constant_override("separation", 2)
	var narrow := HudBuilder.stack_panels(view)
	var top := 126.0 if narrow else 94.0
	var stop := view.y * 0.5 - 56.0 if narrow else view.y - 78.0
	var width := minf(220, view.x - 16 if narrow else floorf(view.x * 0.5) - 68)
	if not narrow and view.x < 540:
		# Read down the side of the aiming channel on small, short displays.
		for action: StringName in [&"interact", &"pause"]:
			var key := ControlsCard.glyphs_for_actions([action], _pad)
			var title := "Dismiss" if action == &"interact" else "Controls"
			var ink := Palette.RIM_LIGHT if action == &"interact" else Palette.BLANKET_OCHRE
			if width < 158:
				_line(title, ink)
				_line(key, Palette.CANOPY_HAZE)
			else:
				_line("%s  %s" % [key, title], ink)
		return Rect2(8.0, top, width, 0.0)
	_line("%s  Dismiss" % _pair(&"interact"), Palette.RIM_LIGHT)
	_line("%s  Controls" % _pair(&"pause"), Palette.BLANKET_OCHRE)
	var slots := clampi(floori((stop - top - 10) / 26.0) - 2, 0, 5)
	if slots > 0:
		var move: Dictionary = ControlsCard.GROUPS[0]
		var keys := ControlsCard.short_bindings(ControlsCard.glyphs_for_group(move, false))
		var stick := ControlsCard.glyphs_for_group(move, true)
		_line("%s  Move" % _ordered(keys, stick), Palette.CANOPY_HAZE)
	for i: int in maxi(0, slots - 1):
		var action: StringName = [&"attack_light", &"dodge", &"heal", &"call_mount"][i]
		var label: String = ["Light", "Dodge", "Flask", "Call cat"][i]
		_line("%s  %s" % [_pair(action), label], Palette.CANOPY_HAZE)
	return Rect2(8.0, top, width, 0.0)


func reference(view: Vector2) -> void:
	# Each action gets a caption and a full line for its live bindings.
	_per_page = clampi(floori((view.y - 150) / 52), 3, ControlsCard.GROUPS.size())
	_pages = ceili(float(ControlsCard.GROUPS.size()) / _per_page)
	_per_page = ceili(float(ControlsCard.GROUPS.size()) / _pages)
	_page = mini(_page, _pages - 1)
	_show_page()


func _show_page() -> void:
	_clear()
	if _pages > 1:
		_line("Left / Right   ·   %d / %d" % [_page + 1, _pages], Palette.BLANKET_OCHRE)
	var start := _page * _per_page
	for i: int in range(start, start + _per_page):
		# Reserve both lines on short last pages so Back never moves under the cursor.
		if i >= ControlsCard.GROUPS.size():
			_line(" ", Palette.CANOPY_HAZE)
			_line(" ", Palette.RIM_LIGHT)
			continue
		var group: Dictionary = ControlsCard.GROUPS[i]
		var keyboard := ControlsCard.short_bindings(ControlsCard.glyphs_for_group(group, false))
		var pad := ControlsCard.glyphs_for_group(group, true)
		_line(group["label"], Palette.CANOPY_HAZE)
		_line("%s   ·   %s" % [keyboard, pad], Palette.RIM_LIGHT)


func _input(event: InputEvent) -> void:
	if _overlay:
		var pad := ControlsCard.prefers_pad(event, _pad)
		if pad != _pad:
			_pad = pad
			quick_help(get_viewport_rect().size)
		return
	if not is_visible_in_tree() or _pages < 2 or event is InputEventJoypadMotion:
		return
	var direction := (
		int(event.is_action_pressed(&"ui_right")) - int(event.is_action_pressed(&"ui_left"))
	)
	if direction != 0:
		get_viewport().set_input_as_handled()
		_page = posmod(_page + direction, _pages)
		_show_page()
