extends GutTest
## The objective line stays up for the whole run and hides once Grukk is beaten.

const LINE: PackedScene = preload("res://ui/hud/objective_line.tscn")

var _line: ObjectiveLine = null


func after_each() -> void:
	if is_instance_valid(_line):
		_line.free()
	_line = null


func test_objective_line_shows_target_until_boss_defeated() -> void:
	_line = LINE.instantiate() as ObjectiveLine
	add_child(_line)
	assert_true(_line.is_objective_visible())
	assert_eq(_line.objective_text(), "Defeat Grukk the Ironjaw")

	EventBus.boss_defeated.emit(null)
	assert_false(_line.is_objective_visible())


func test_objective_line_returns_after_run_reset() -> void:
	_line = LINE.instantiate() as ObjectiveLine
	add_child(_line)
	EventBus.boss_defeated.emit(null)
	assert_false(_line.is_objective_visible())

	GameState.reset_run()
	assert_true(_line.is_objective_visible())
