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
