class_name BossPoiseBar
extends ProgressBar
## Thin stagger sub-bar under the boss health bar: fills as poise damage accumulates,
## empties when poise breaks. Follows the boss from `EventBus.boss_engaged` only.

const BAR_HEIGHT: float = 6.0

var _active_boss: Node = null


func _init() -> void:
	name = "BossPoiseBar"
	max_value = 100.0
	show_percentage = false
	custom_minimum_size = Vector2(0.0, BAR_HEIGHT)
	add_theme_stylebox_override(&"background", HudBuilder.empty_style())
	add_theme_stylebox_override(&"fill", HudBuilder.fill_style(Palette.STAMINA))


func _ready() -> void:
	EventBus.boss_engaged.connect(_on_boss_engaged)
	EventBus.boss_poise_changed.connect(_on_boss_poise_changed)


func _on_boss_engaged(boss: Node) -> void:
	_active_boss = boss
	value = 0.0
	if boss == null:
		return
	var poise := boss.get_node_or_null("Poise") as PoiseComponent
	if poise != null:
		_show_poise(poise.current, poise.max_poise)


func _on_boss_poise_changed(actor: Node, current: float, maximum: float) -> void:
	if actor == _active_boss:
		_show_poise(current, maximum)


func _show_poise(current: float, maximum: float) -> void:
	value = clampf(current / maxf(maximum, 0.0001), 0.0, 1.0) * max_value
