class_name ObjectiveLine
extends Label

## Top-right objective. A single line of state: it is up unless the act's boss is
## beaten, and `GameState.reset_run()` puts it back for a new run.

const OBJECTIVE := "Defeat Grukk the Ironjaw"
const ACT_TWO_OBJECTIVE := "Hunt Skarn the Briar-Hunter"


func _ready() -> void:
	_refresh_text()
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var backing := HudBuilder.text_backing_style()
	backing.content_margin_top = 0
	backing.content_margin_bottom = 0
	add_theme_stylebox_override("normal", backing)
	add_theme_font_size_override("font_size", 16)
	add_theme_color_override("font_color", Palette.RIM_LIGHT)
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -360.0
	offset_right = -24.0
	offset_top = 24.0
	offset_bottom = 48.0
	EventBus.boss_defeated.connect(_on_boss_defeated)
	GameState.run_reset.connect(_on_run_reset)


func is_objective_visible() -> bool:
	return visible


func objective_text() -> String:
	return text


func _on_boss_defeated(_boss: Node) -> void:
	visible = false


func _on_run_reset() -> void:
	_refresh_text()
	visible = true


func _refresh_text() -> void:
	text = ACT_TWO_OBJECTIVE if GameState.current_act >= 2 else OBJECTIVE
