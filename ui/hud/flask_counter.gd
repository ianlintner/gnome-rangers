class_name FlaskCounter
extends PanelContainer
## Bottom-left Acorn Flask charge counter. Listens to EventBus only.

var _label: Label
var _gamepad := false
var _charges: int
var _capacity: int


func _init() -> void:
	name = "FlaskCounter"
	anchor_left = 0.0
	anchor_right = 0.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 24.0
	offset_top = -68.0
	offset_right = 200.0
	offset_bottom = -24.0


func _ready() -> void:
	add_theme_stylebox_override(&"panel", HudBuilder.text_backing_style())
	_label = Label.new()
	_label.name = "Label"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override(&"font_size", HudBuilder.LABEL_SIZE)
	_label.add_theme_color_override(&"font_color", Palette.RIM_LIGHT)
	add_child(_label)
	EventBus.player_flask_changed.connect(_on_flask_changed)
	_on_flask_changed(FlaskComponent.MAX_CHARGES, FlaskComponent.MAX_CHARGES)


func _on_flask_changed(charges: int, max_charges: int) -> void:
	_charges = charges
	_capacity = max_charges
	_refresh()


func _input(event: InputEvent) -> void:
	# Ignore analog drift and mouse movement from capture/warping.
	var pad := _gamepad
	if event is InputEventJoypadMotion and absf(event.axis_value) > 0.4:
		pad = true
	elif event is InputEventJoypadButton and event.pressed:
		pad = true
	elif (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed():
		pad = false
	if pad != _gamepad:
		_gamepad = pad
		_refresh()


func _refresh() -> void:
	var glyph := ControlsCard.glyphs_for_actions([&"heal"], _gamepad)
	_label.text = "FLASK %d/%d [%s]" % [_charges, _capacity, glyph]
