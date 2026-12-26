extends GutTest
## Act I -> Act II flow through the real game controller. Kept apart from `test_main_flow.gd`,
## which is at the 20-method lint cap.

const MAIN: PackedScene = preload("res://main.tscn")

var _main: Node = null


func before_each() -> void:
	GameState.clear()
	_main = MAIN.instantiate() as Node
	add_child_autofree(_main)


func after_each() -> void:
	_main.free()
	get_tree().paused = false
	GameState.clear()


## Rests at Act I's forward camp, beats Grukk and takes the victory screen's next-act path.
func _enter_act_two() -> void:
	_main.start_new_game()
	(_main.level().get_node("ForwardCheckpoint") as Checkpoint).rest(null)
	EventBus.boss_defeated.emit(null)
	_main.current_menu().menu_action.emit(&"next_act")


func _player_position() -> Vector3:
	return (_main.level().get_node("Player") as Player).global_position


func _assert_at(position: Vector3, expected: Vector3, message: String) -> void:
	var flat := Vector2(position.x - expected.x, position.z - expected.z)
	assert_lt(flat.length(), 0.5, message)


func test_next_act_loads_briar_hollow_and_death_returns_to_its_start() -> void:
	_enter_act_two()
	assert_eq(_main.state_name(), &"playing")
	assert_eq(GameState.current_act, 2)
	assert_true(_main.level() is BriarHollow)
	assert_null(GameState.checkpoint, "Act I's camp is forgotten")
	(_main.level().get_node("Player") as Player).global_position = Vector3(0, 0, -100)
	_main.on_player_died()
	_main.respawn()
	_assert_at(_player_position(), BriarLayout.PLAYER_START_POS, "Briar start, not Act I")


func test_defeating_skarn_wins_the_run() -> void:
	_enter_act_two()
	watch_signals(EventBus)
	var gate: FogGate = _main.level().get_node("FogGate") as FogGate
	gate.boss.health.take_damage(gate.boss.health.max_health)
	assert_signal_emitted(EventBus, "game_won")
	assert_eq(_main.state_name(), &"victory")


func test_continue_in_act_two_reloads_briar_hollow() -> void:
	_enter_act_two()
	(_main.level().get_node("ForwardCheckpoint") as Checkpoint).rest(null)
	_main.quit_to_title()
	_main.continue_game()
	assert_true(_main.level() is BriarHollow)
	_assert_at(_player_position(), BriarLayout.FORWARD_CHECKPOINT_POS, "resumes at camp")


func test_new_game_after_act_two_returns_to_act_one() -> void:
	_enter_act_two()
	_main.start_new_game()
	assert_eq(GameState.current_act, 1)
	assert_false(_main.level() is BriarHollow)
