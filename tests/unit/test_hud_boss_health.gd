extends GutTest
## The boss bar shows the engaged boss's real health for the whole fight.

const HUD: PackedScene = preload("res://ui/hud/hud.tscn")
const GRUKK: PackedScene = preload("res://actors/bosses/orc_brute/grukk.tscn")

var _hud: CanvasLayer = null


func before_each() -> void:
	GameState.clear()
	_hud = HUD.instantiate() as CanvasLayer
	add_child_autofree(_hud)


func after_each() -> void:
	GameState.clear()


func _boss_bar() -> ProgressBar:
	return _hud.find_child("BossHealth", true, false) as ProgressBar


func test_boss_health_bar_follows_the_fight() -> void:
	var grukk: BossBase = GRUKK.instantiate() as BossBase
	add_child_autofree(grukk)
	var bar: ProgressBar = _boss_bar()
	grukk.engage(null)
	EventBus.boss_engaged.emit(grukk)
	assert_almost_eq(bar.value, 100.0, 0.01, "full at the start")
	grukk.health.take_damage(grukk.health.max_health * 0.25)
	assert_almost_eq(bar.value, 75.0, 0.01, "drops with damage")
	grukk.health.take_damage(grukk.health.max_health * 0.5)
	assert_almost_eq(bar.value, 25.0, 0.01, "keeps dropping")


func test_boss_health_bar_ignores_actors_outside_the_fight() -> void:
	var bar: ProgressBar = _boss_bar()
	var boss: Node = autofree(Node.new())
	var other: Node = autofree(Node.new())
	EventBus.boss_engaged.emit(boss)
	EventBus.boss_health_changed.emit(boss, 30.0, 60.0)
	assert_almost_eq(bar.value, 50.0, 0.01)
	EventBus.boss_health_changed.emit(other, 6.0, 60.0)
	assert_almost_eq(bar.value, 50.0, 0.01, "other actors are ignored")
	EventBus.player_died.emit()
	EventBus.boss_health_changed.emit(boss, 6.0, 60.0)
	assert_almost_eq(bar.value, 50.0, 0.01, "a boss from a finished fight is ignored")


func test_boss_hurt_before_the_gate_shows_its_real_health() -> void:
	var hurt: BossBase = GRUKK.instantiate() as BossBase
	add_child_autofree(hurt)
	hurt.health.take_damage(hurt.health.max_health * 0.5)
	EventBus.boss_engaged.emit(hurt)
	assert_almost_eq(_boss_bar().value, 50.0, 0.01)
