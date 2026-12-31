class_name ControlsCard
extends PanelContainer

## Onboarding controls reference. Rows and glyphs are generated from InputMap at
## runtime, so rebinding an action never requires editing this script.
## The card is a non-modal overlay: gameplay keeps running while it is visible.

signal dismissed(card: ControlsCard)

## One row per concept; all bound actions of a group are shown together.
## `extra_keyboard` prefixes input that has no InputMap action (mouse motion);
## `sequence` shows "A + B" (hold the first, press the second) instead of "A / B".
const GROUPS: Array = [
	{"label": "Move", "actions": [&"move_forward", &"move_back", &"move_left", &"move_right"]},
	{
		"label": "Look",
		"actions": [&"look_up", &"look_down", &"look_left", &"look_right"],
		"extra_keyboard": "MOUSE",
	},
	{"label": "Sprint", "actions": [&"sprint"]},
	{"label": "Dodge", "actions": [&"dodge"]},
	{"label": "Light attack (melee)", "actions": [&"attack_light"]},
	{"label": "Heavy attack", "actions": [&"attack_heavy"]},
	{"label": "Aim, then fire (bow)", "actions": [&"aim", &"fire"], "sequence": true},
	{"label": "Lock on", "actions": [&"lock_on"]},
	{"label": "Cycle target", "actions": [&"lock_switch_left", &"lock_switch_right"]},
	{"label": "Rest / interact", "actions": [&"interact"]},
	{"label": "Whistle for cat", "actions": [&"call_mount"]},
	{"label": "Mount / dismount", "actions": [&"interact"]},
	{"label": "Pounce (gallop + lock)", "actions": [&"attack_heavy"]},
	{"label": "Pause", "actions": [&"pause"]},
	{"label": "Drink flask", "actions": [&"heal"]},
]

## Text sizes at the 1280x720 design size; nothing the player must read is below 16.
const TITLE_SIZE: int = 22
const BODY_SIZE: int = 16
const HINT_SIZE: int = 18
## Card backing opacity: near-opaque so text contrast holds over any scene behind it.
const BACKING_ALPHA: float = 0.94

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
	MOUSE_BUTTON_WHEEL_UP: "Wheel up",
	MOUSE_BUTTON_WHEEL_DOWN: "Wheel down",
}

@export var dismiss_on_confirm: bool = true
@export var persist_on_dismiss: bool = true
@export var show_dismiss_hint: bool = true

var _rows: Dictionary = {}
var _overlay := false
var _pad_first := false
var _compact: CompactControls
var _dismissed: bool = false


func _ready() -> void:
	_build()
	var backing := StyleBoxFlat.new()
	backing.bg_color = backing_color()
	backing.border_color = Palette.IRON_EDGE
	backing.set_border_width_all(2)
	backing.set_corner_radius_all(4)
	backing.content_margin_left = 8
	backing.content_margin_right = 8
	backing.content_margin_top = 5
	backing.content_margin_bottom = 5
	add_theme_stylebox_override("panel", backing)
	if _overlay or not dismiss_on_confirm:
		_compact = CompactControls.new(_pad_first)
		add_child(_compact)
		get_viewport().size_changed.connect(_reflow)
		_reflow()


## Keep the most recent intentional input. A captured pointer may warp and a
## resting analog stick may drift while the player is using the keyboard.
static func prefers_pad(event: InputEvent, was_pad: bool) -> bool:
	if event is InputEventJoypadMotion and absf(event.axis_value) > 0.4:
		return true
	if event is InputEventJoypadButton and event.pressed:
		return true
	if event is InputEventKey or event is InputEventMouseButton:
		if event.is_pressed():
			return false
	return was_pad


## Palette backing at card opacity; tests measure text contrast against this.
static func backing_color() -> Color:
	var color: Color = Palette.PANEL_BACKING
	color.a = BACKING_ALPHA
	return color


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _build() -> void:
	var column := VBoxContainer.new()
	column.name = "Rows"
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 18.0
	column.offset_top = 12.0
	column.offset_right = -18.0
	column.offset_bottom = -12.0
	column.add_theme_constant_override("separation", 4)
	add_child(column)

	column.add_child(_label("CONTROLS", TITLE_SIZE, Palette.RIM_LIGHT))

	var hint := _label(dismiss_hint_text(), HINT_SIZE, Palette.RIM_LIGHT)
	hint.name = "DismissHint"
	hint.visible = show_dismiss_hint
	column.add_child(hint)

	var grid := GridContainer.new()
	grid.name = "Glyphs"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 1)
	column.add_child(grid)

	for header_text: String in ["ACTION", "KB / MOUSE", "GAMEPAD"]:
		grid.add_child(_label(header_text, BODY_SIZE, Palette.CANOPY_HAZE))

	for group: Dictionary in GROUPS:
		var actions: Array = group["actions"]
		var keyboard: String = glyphs_for_group(group, false)
		var gamepad: String = glyphs_for_group(group, true)
		grid.add_child(_label(String(group["label"]), BODY_SIZE, Palette.CANOPY_HAZE))
		grid.add_child(_label(short_bindings(keyboard), BODY_SIZE, Palette.RIM_LIGHT))
		grid.add_child(_label(gamepad, BODY_SIZE, Palette.BLANKET_OCHRE))
		for action: StringName in actions:
			# Actions shared by two rows (interact: rest and mount) keep the first row.
			if _rows.has(action):
				continue
			_rows[action] = {
				"label": String(group["label"]),
				"keyboard": keyboard,
				"gamepad": gamepad,
				"actions": actions,
			}


## Short dismiss line built from the live `interact` bindings (every CONFIRM_ACTIONS
## input still dismisses; this names the primary one on each device).
static func dismiss_hint_text() -> String:
	return (
		"Press %s or %s to dismiss"
		% [
			glyphs_for_actions([&"interact"], false),
			glyphs_for_actions([&"interact"], true),
		]
	)


func row_count() -> int:
	return GROUPS.size()


func row_for_action(action: StringName) -> Dictionary:
	return _rows.get(action, {})


func auto_dismiss_enabled() -> bool:
	return dismiss_on_confirm


static func glyphs_for_group(group: Dictionary, gamepad: bool) -> String:
	var actions: Array = group["actions"]
	if group.get("sequence", false):
		var parts: Array[String] = []
		for action: StringName in actions:
			var glyph: String = glyphs_for_actions([action], gamepad)
			if not glyph.is_empty():
				parts.append(glyph)
		return " + ".join(parts)
	var text: String = glyphs_for_actions(actions, gamepad)
	var extra: String = String(group.get("extra_keyboard", ""))
	if not gamepad and not extra.is_empty() and not text.is_empty():
		return "%s / %s" % [extra, text]
	return text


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


## Collapse only these exact default combinations; never mask a remapped key.
static func short_bindings(keys: String) -> String:
	match keys:
		"MOUSE / Up / Down / Left / Right":
			return "MOUSE / Arrows"
		"Z / Wheel up / X / Wheel down":
			return "Z / X or Wheel"
		"Wheel up / Wheel down":
			return "Wheel up/down"
		"W / S / A / D":
			return "WASD"
	return keys


func layout_as_hud_overlay(pad_first := false) -> void:
	_overlay = true
	_pad_first = pad_first
	set_anchors_preset(Control.PRESET_TOP_LEFT)


func _reflow() -> void:
	var view := get_viewport_rect().size
	var small := _overlay or view.x < 720 or view.y < 620
	var rows := get_node("Rows") as Control
	rows.visible = not small
	_compact.visible = small
	if _overlay:
		var bounds := _compact.quick_help(view)
		position = bounds.position
		size = bounds.size
	elif small:
		_compact.reference(view)
	else:
		var points := 20 if view.y >= 700 else 18
		for child: Label in rows.get_node("Glyphs").get_children():
			child.add_theme_font_size_override("font_size", points)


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
	# A dismissed card lingers until the frame ends; it must not eat the next press.
	if _dismissed or not dismiss_on_confirm or not is_visible_in_tree():
		return
	for action: StringName in CONFIRM_ACTIONS:
		if event.is_action_pressed(action):
			# The press only dismisses: swallow it so it cannot also dodge (Space),
			# rest or mount (E) through the polling gameplay states.
			_swallow(event)
			dismiss()
			return


## Marks `event` handled and releases the gameplay actions it presses, so polled
## `Input.is_action_just_pressed` checks do not see the dismissing press. Built-in
## `ui_*` actions are left alone: they drive menu focus and gameplay never polls them.
func _swallow(event: InputEvent) -> void:
	var viewport: Viewport = get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue
		if event.is_action(action):
			InputSwallow.swallow(action, event)
