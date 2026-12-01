class_name ControlsCard
extends PanelContainer

## Onboarding controls reference. Rows and glyphs are generated from InputMap at
## runtime, so rebinding an action never requires editing this script.
## The card is a non-modal overlay: gameplay keeps running while it is visible.

signal dismissed(card: ControlsCard)

## One row per concept; all bound actions of a group are shown together.
const GROUPS: Array = [
	{"label": "Move", "actions": [&"move_forward", &"move_back", &"move_left", &"move_right"]},
	{"label": "Look", "actions": [&"look_up", &"look_down", &"look_left", &"look_right"]},
	{"label": "Sprint", "actions": [&"sprint"]},
	{"label": "Dodge", "actions": [&"dodge"]},
	{"label": "Light attack", "actions": [&"attack_light"]},
	{"label": "Heavy attack", "actions": [&"attack_heavy"]},
	{"label": "Aim", "actions": [&"aim"]},
	{"label": "Fire", "actions": [&"fire"]},
	{"label": "Lock on", "actions": [&"lock_on"]},
	{"label": "Interact", "actions": [&"interact"]},
	{"label": "Call mount", "actions": [&"call_mount"]},
	{"label": "Pause", "actions": [&"pause"]},
]

## Confirm-style actions that dismiss the first-run card.
const CONFIRM_ACTIONS: Array[StringName] = [&"ui_accept", &"ui_select", &"interact"]

const PAD_BUTTON_GLYPHS := {
	JOY_BUTTON_A: "A",
	JOY_BUTTON_B: "B",
	JOY_BUTTON_X: "X",
	JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "BACK",
	JOY_BUTTON_START: "START",
	JOY_BUTTON_LEFT_SHOULDER: "LB",
	JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_LEFT_STICK: "L3",
	JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_DPAD_UP: "D-UP",
	JOY_BUTTON_DPAD_DOWN: "D-DOWN",
	JOY_BUTTON_DPAD_LEFT: "D-LEFT",
	JOY_BUTTON_DPAD_RIGHT: "D-RIGHT",
}
const PAD_AXIS_GLYPHS := {
	JOY_AXIS_LEFT_X: "L-STICK",
	JOY_AXIS_LEFT_Y: "L-STICK",
	JOY_AXIS_RIGHT_X: "R-STICK",
	JOY_AXIS_RIGHT_Y: "R-STICK",
	JOY_AXIS_TRIGGER_LEFT: "LT",
	JOY_AXIS_TRIGGER_RIGHT: "RT",
}
const MOUSE_BUTTON_GLYPHS := {
	MOUSE_BUTTON_LEFT: "LMB",
	MOUSE_BUTTON_RIGHT: "RMB",
	MOUSE_BUTTON_MIDDLE: "MMB",
}

@export var dismiss_on_confirm: bool = true
@export var persist_on_dismiss: bool = true
@export var show_dismiss_hint: bool = true

var _rows: Dictionary = {}
var _dismissed: bool = false


func _ready() -> void:
	_build()
	var backing := StyleBoxFlat.new()
	backing.bg_color = Palette.PANEL_BACKING
	backing.border_color = Palette.IRON_EDGE
	backing.set_border_width_all(2)
	backing.set_corner_radius_all(4)
	add_theme_stylebox_override("panel", backing)


func _build() -> void:
	var column := VBoxContainer.new()
	column.name = "Rows"
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 18.0
	column.offset_top = 12.0
	column.offset_right = -18.0
	column.offset_bottom = -12.0
	add_child(column)

	var title := Label.new()
	title.text = "CONTROLS"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Palette.RIM_LIGHT)
	column.add_child(title)

	var grid := GridContainer.new()
	grid.name = "Glyphs"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 2)
	column.add_child(grid)

	for header_text: String in ["ACTION", "KB / MOUSE", "GAMEPAD"]:
		var header := Label.new()
		header.text = header_text
		header.add_theme_font_size_override("font_size", 12)
		header.add_theme_color_override("font_color", Palette.CANOPY_HAZE)
		grid.add_child(header)

	for group: Dictionary in GROUPS:
		var actions: Array = group["actions"]
		var keyboard: String = glyphs_for_actions(actions, false)
		var gamepad: String = glyphs_for_actions(actions, true)
		var label := Label.new()
		label.text = String(group["label"])
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", Palette.CANOPY_HAZE)
		grid.add_child(label)
		var kb := Label.new()
		kb.text = keyboard
		kb.add_theme_font_size_override("font_size", 13)
		kb.add_theme_color_override("font_color", Palette.RIM_LIGHT)
		grid.add_child(kb)
		var pad := Label.new()
		pad.text = gamepad
		pad.add_theme_font_size_override("font_size", 13)
		pad.add_theme_color_override("font_color", Palette.BLANKET_OCHRE)
		grid.add_child(pad)
		for action: StringName in actions:
			_rows[action] = {
				"label": String(group["label"]),
				"keyboard": keyboard,
				"gamepad": gamepad,
				"actions": actions,
			}

	var hint := Label.new()
	hint.name = "DismissHint"
	hint.text = (
		"Press %s  (pad %s) to dismiss"
		% [
			glyphs_for_actions(CONFIRM_ACTIONS, false),
			glyphs_for_actions(CONFIRM_ACTIONS, true),
		]
	)
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Palette.CANOPY_HAZE)
	hint.visible = show_dismiss_hint
	column.add_child(hint)


func row_count() -> int:
	return GROUPS.size()


func row_for_action(action: StringName) -> Dictionary:
	return _rows.get(action, {})


func auto_dismiss_enabled() -> bool:
	return dismiss_on_confirm


static func glyphs_for_actions(actions: Array, gamepad: bool) -> String:
	var glyphs: Array[String] = []
	for action: StringName in actions:
		if not InputMap.has_action(action):
			continue
		for event: InputEvent in InputMap.action_get_events(action):
			var glyph: String = _glyph_for_event(event, gamepad)
			if not glyph.is_empty() and not glyphs.has(glyph):
				glyphs.append(glyph)
	return " / ".join(glyphs)


static func _glyph_for_event(event: InputEvent, gamepad: bool) -> String:
	if gamepad:
		if event is InputEventJoypadButton:
			var button: InputEventJoypadButton = event
			return String(PAD_BUTTON_GLYPHS.get(button.button_index, "BTN%d" % button.button_index))
		if event is InputEventJoypadMotion:
			var motion: InputEventJoypadMotion = event
			return String(PAD_AXIS_GLYPHS.get(motion.axis, "AXIS%d" % motion.axis))
		return ""
	if event is InputEventKey:
		var key: InputEventKey = event
		# Project bindings are stored as physical keycodes; logical keycodes are 0.
		var code: int = key.keycode if key.keycode != KEY_NONE else key.physical_keycode
		if code == KEY_NONE:
			return ""
		return OS.get_keycode_string(code)
	if event is InputEventMouseButton:
		var mouse: InputEventMouseButton = event
		return String(MOUSE_BUTTON_GLYPHS.get(mouse.button_index, "M%d" % mouse.button_index))
	if event is InputEventMouseMotion:
		return "MOUSE"
	return ""


## Places the card as a bottom-left overlay above the HUD.
func layout_as_hud_overlay() -> void:
	anchor_left = 0.0
	anchor_right = 0.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 24.0
	offset_top = -456.0
	offset_right = 436.0
	offset_bottom = -112.0


## Places the card as the right-hand page of a MenuScreen.
func layout_as_page() -> void:
	anchor_left = 0.5
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = 24.0
	offset_right = -48.0
	offset_top = 32.0
	offset_bottom = 548.0


func dismiss() -> void:
	if _dismissed:
		return
	_dismissed = true
	if persist_on_dismiss:
		var settings := Settings.new()
		settings.load()
		settings.seen_tutorial = true
		settings.save()
	dismissed.emit(self)
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not dismiss_on_confirm or not is_visible_in_tree():
		return
	for action: StringName in CONFIRM_ACTIONS:
		if event.is_action_pressed(action):
			# Do not consume the press: gameplay systems using _unhandled_input
			# must still see the same confirm they used to dismiss the card.
			dismiss()
			return
