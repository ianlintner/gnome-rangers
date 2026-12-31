class_name HudBuilder
extends RefCounted
## Shared construction helpers for [Hud]. Keeps the HUD script focused on signal
## reactions; every colour still comes from [Palette].

const BORDER: int = 2
const BAR_WIDTH: float = 240.0
const BAR_HEIGHT: float = 10.0
const LABEL_SIZE: int = 16
const LABEL_WIDTH: float = 84.0
## Opacity of backings that carry text, so contrast holds over any scene.
const TEXT_BACKING_ALPHA: float = 0.94


static func backing_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Palette.PANEL_BACKING
	style.border_color = Palette.LEATHER
	set_border_all(style, BORDER)
	return style


## Backing for panels that hold text: the palette backing, nearly opaque.
static func text_backing_style() -> StyleBoxFlat:
	var style := backing_style()
	style.bg_color.a = TEXT_BACKING_ALPHA
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


static func add_flask_counter(parent: Node) -> void:
	parent.add_child(FlaskCounter.new())


## A row holding a fixed-width caption (named "Label") ahead of a bar.
static func bar_row(parent: Node, row_name: String, caption: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = row_name
	row.add_theme_constant_override(&"separation", 8)
	parent.add_child(row)
	var label := Label.new()
	label.name = "Label"
	label.text = caption
	label.custom_minimum_size = Vector2(LABEL_WIDTH, 0.0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", LABEL_SIZE)
	label.add_theme_color_override(&"font_color", Palette.RIM_LIGHT)
	row.add_child(label)
	return row


static func empty_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Palette.FOREST_SHADOW
	style.border_width_left = 0
	return style


static func fill_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	return style


static func set_border_all(style: StyleBoxFlat, width: int) -> void:
	style.border_width_left = width
	style.border_width_top = width
	style.border_width_right = width
	style.border_width_bottom = width


## Creates a thin bar inside its own bordered backing panel.
static func bar(
	parent: Node, name: String, color: Color, width: float, height: float
) -> ProgressBar:
	var track: PanelContainer = PanelContainer.new()
	track.name = name + "Track"
	track.custom_minimum_size = Vector2(width, height + 2 * BORDER)
	track.add_theme_stylebox_override(&"panel", backing_style())
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(track)
	var bar_node := ProgressBar.new()
	bar_node.name = name
	bar_node.min_value = 0.0
	bar_node.max_value = 100.0
	bar_node.value = 100.0
	bar_node.show_percentage = false
	bar_node.custom_minimum_size = Vector2(width - 2 * BORDER, height)
	bar_node.add_theme_stylebox_override(&"background", empty_style())
	bar_node.add_theme_stylebox_override(&"fill", fill_style(color))
	track.add_child(bar_node)
	return bar_node


## Creates a bar inside an existing parent without an extra backing panel, so two
## bars can occupy the same health track (delayed ghost behind the live fill).
static func overlaid_bar(bar_name: String, color: Color, parent: Node) -> ProgressBar:
	var bar_node := ProgressBar.new()
	bar_node.name = bar_name
	bar_node.min_value = 0.0
	bar_node.max_value = 100.0
	bar_node.value = 100.0
	bar_node.show_percentage = false
	bar_node.custom_minimum_size = Vector2(BAR_WIDTH - 2 * BORDER, BAR_HEIGHT)
	bar_node.add_theme_stylebox_override(&"background", empty_style())
	bar_node.add_theme_stylebox_override(&"fill", fill_style(color))
	parent.add_child(bar_node)
	return bar_node


## In a short window keep both halves of the reticle clear. Stacking the
## bottom panes needs 182 px plus the 52 px radius on either side of centre.
static func stack_panels(view: Vector2) -> bool:
	return view.x < 540 and view.y >= 480


## Arrange in the actual viewport, not a scaled 720p canvas. Keep the middle
## clear for aiming. Reduce track lengths (including the ghost), never text.
static func layout(hud: CanvasLayer, view: Vector2, boss_fill: ProgressBar) -> void:
	var full := view.x >= 1240 and view.y >= 720
	var narrow := stack_panels(view)
	var short := view.x < 540 and not narrow
	var inset := 24.0 if full else 8.0
	var laptop := view.x >= 960 and view.y >= 500
	var status_width := view.x - 16.0 if narrow else floorf(view.x * 0.5) - 12.0
	# Startup and rotation can publish a tiny intermediate viewport. Even then,
	# the shortest track must fit its border and keep the three lengths distinct.
	var track_width := clampf(status_width - 108.0, 32.0, BAR_WIDTH)
	var panel := hud.get_node("BarsPanel") as PanelContainer
	var rows := panel.get_node("Bars")
	for row: String in ["HealthRow", "StaminaRow", "Mount"]:
		var label := rows.get_node(row + "/Label") as Label
		label.add_theme_font_size_override("font_size", 18 if laptop else LABEL_SIZE)
	_fit_track(rows.get_node("HealthRow/HealthTrack") as PanelContainer, track_width)
	_fit_track(rows.get_node("StaminaRow/StaminaTrack") as PanelContainer, track_width * 0.8)
	_fit_track(rows.get_node("Mount/MountHealthTrack") as PanelContainer, track_width * 0.6)
	panel.position = Vector2(inset, inset)
	panel.reset_size()

	var objective := hud.get_node("ObjectiveLine") as Label
	var flask := hud.get_node("FlaskCounter") as Control
	var prompt := hud.get_node("PromptPanel") as PanelContainer
	var text := prompt.get_node("Prompt") as Label
	var count := flask.get_node("Label") as Label
	count.add_theme_font_size_override("font_size", 18 if laptop else LABEL_SIZE)
	objective.add_theme_font_size_override("font_size", 20 if laptop else LABEL_SIZE)
	var line_width := minf(336.0, view.x - 16.0 if narrow else status_width)
	var line_height := 28 if laptop else (48 if short else 24)
	var wrap := TextServer.AUTOWRAP_WORD_SMART if short else TextServer.AUTOWRAP_OFF
	# Keep wrapping enabled even when there is ample room. Switching modes
	# on rotation can leave Label with its old single-line minimum width.
	objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	count.autowrap_mode = wrap
	var boss_name := boss_fill.get_parent().get_parent().get_node("BossName") as Label
	boss_name.autowrap_mode = wrap
	boss_name.add_theme_font_size_override("font_size", LABEL_SIZE if short else 18)
	text.add_theme_font_size_override("font_size", LABEL_SIZE if short else PromptPanel.PROMPT_SIZE)
	_place(
		objective, view.x - line_width - inset, 94.0 if narrow else inset, line_width, line_height
	)
	var bottom_width := floorf((view.x - 24.0) * 0.5)
	var boss_width := minf(572.0, view.x - 16.0 if narrow else bottom_width)
	text.autowrap_mode = TextServer.AUTOWRAP_OFF if full else TextServer.AUTOWRAP_WORD_SMART
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if full:
		_place(flask, 24, view.y - 68, 176, 44)
		_place_prompt(prompt, view.x * 0.5 - 230, view.y - 156, 460, 44)
		_boss(boss_fill, view.x * 0.5 - 286, view.y - 104, 572)
	elif narrow:
		_place(flask, 8, view.y - 52, 184, 44)
		_place_prompt(prompt, 8, view.y - 112, view.x - 16, 52)
		_boss(boss_fill, 8, view.y - 182, boss_width)
	elif short:
		# Two independent rows leave a 104 px clear channel even at 320 px tall.
		var right := view.x - line_width - inset
		_place(flask, right, 58, line_width, 44)
		_place_prompt(prompt, right, view.y - 96, line_width, 88)
		_boss(boss_fill, inset, view.y - 96, boss_width)
	else:
		# Short landscape: the boss and the interaction belong beside one another.
		_place(flask, view.x - 192, 40, 184, 44)
		var note_width := minf(460.0, view.x - 24 - boss_width)
		_place_prompt(prompt, view.x - note_width - 8, view.y - 70, note_width, 62)
		_boss(boss_fill, 8, view.y - 70, boss_width)


static func _place_prompt(
	panel: PanelContainer, x: float, y: float, width: float, height: float
) -> void:
	# When the tutorial owns E the prompt can already contain text, but a hidden
	# container hasn't sized its label. Give wrapping its real width *before*
	# measuring the panel, or the initial one-pixel label demands a row per glyph.
	var label := panel.get_node("Prompt") as Label
	var margins := panel.get_theme_stylebox("panel").get_minimum_size()
	label.size.x = maxf(1.0, width - margins.x)
	_place(panel, x, y, width, height)


static func _place(node: Control, x: float, y: float, width: float, height: float) -> void:
	node.set_anchors_preset(Control.PRESET_TOP_LEFT)
	node.position = Vector2(x, y)
	node.size = Vector2(width, height)


static func _fit_track(track: PanelContainer, width: float) -> void:
	track.custom_minimum_size.x = floorf(width)
	for bar: Node in track.get_children():
		(bar as ProgressBar).custom_minimum_size.x = floorf(width) - 2 * BORDER


static func _boss(fill: ProgressBar, x: float, y: float, width: float) -> void:
	var track := fill.get_parent() as PanelContainer
	var boss := track.get_parent().get_parent() as PanelContainer
	_fit_track(track, width - 16.0)
	boss.custom_minimum_size.x = width
	_place(boss, x, y, width, 62)
