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
	EventBus.boss_defeated.connect(_on_boss_defeated)
	EventBus.player_died.connect(_forget_boss)
	GameState.run_reset.connect(_forget_boss)


func _on_boss_engaged(boss: Node) -> void:
	_active_boss = boss
	value = 0.0
	if boss == null:
		return
	var poise := boss.get_node_or_null("Poise") as PoiseComponent
	if poise != null:
		_show_poise(poise.current, poise.max_poise)


func _on_boss_poise_changed(actor: Node, current: float, maximum: float) -> void:
	if is_instance_valid(_active_boss) and actor == _active_boss:
		_show_poise(current, maximum)


func _on_boss_defeated(boss: Node) -> void:
	if boss == _active_boss:
		_forget_boss()


func _forget_boss() -> void:
	_active_boss = null
	value = 0.0


func _show_poise(current: float, maximum: float) -> void:
	value = clampf(current / maxf(maximum, 0.0001), 0.0, 1.0) * max_value
