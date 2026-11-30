extends GutTest
## Game-flow controller: title → level → pause → death/respawn → victory,
## with a short fade between scenes.

const MAIN: PackedScene = preload("res://main.tscn")
const PLAYER: PackedScene = preload("res://actors/player/player.tscn")
const FIRST_RUN_CFG: String = "user://test_settings_first_run.cfg"

var _main: Node = null


func before_each() -> void:
	GameState.clear()
	_main = MAIN.instantiate() as Node
	add_child_autofree(_main)


func after_each() -> void:
	_main.free()
	get_tree().paused = false
	GameState.clear()
	Settings.configure_for_tests(Settings.DEFAULT_PATH)
	Settings.discard_test_config(FIRST_RUN_CFG)


## A minimal level holding the real player scene, drained so a respawn has work to do.
func _make_level() -> Node3D:
	var level := Node3D.new()
	level.name = "Level"
	var player: Player = PLAYER.instantiate() as Player
	player.name = "Player"
	level.add_child(player)
	_main.install_level(level)
	player.health.take_damage(80.0)
	player.stamina.try_spend(player.stamina.current)
	return level


func test_starts_on_title_with_fade_hidden() -> void:
	assert_eq(_main.state_name(), &"title")
	assert_not_null(_main.current_menu())
	assert_false(_main.fade_rect().visible, "no fade on the first frame")
	assert_false(get_tree().paused)


func test_new_game_loads_level_and_hides_menu() -> void:
	_main.start_new_game()
	assert_eq(_main.state_name(), &"playing")
	assert_null(_main.current_menu())
	assert_not_null(_main.level())


func test_pause_shows_pause_menu_and_pauses_tree() -> void:
	_main.start_new_game()
	_main.pause()
	assert_eq(_main.state_name(), &"paused")
	assert_true(get_tree().paused)
	assert_eq(_main.current_menu().title_text(), "PAUSED")
	assert_eq(
		(_main.get_node("LevelHost") as Node).process_mode,
		Node.PROCESS_MODE_PAUSABLE,
		"level must freeze when the tree is paused"
	)
	assert_eq(
		(_main.get_node("MenuHost") as CanvasLayer).process_mode,
		Node.PROCESS_MODE_ALWAYS,
		"menus must keep running while paused"
	)
	assert_true(get_tree().paused)
	_main.resume()
	assert_eq(_main.state_name(), &"playing")
	assert_false(get_tree().paused)


func test_settings_can_be_opened_from_title_and_pause() -> void:
	_main.open_settings(&"title")
	assert_eq(_main.state_name(), &"settings")
	assert_eq(_main.current_menu().title_text(), "SETTINGS")
	_main.close_settings()
	assert_eq(_main.state_name(), &"title")
	assert_not_null(_main.current_menu(), "title menu must be restored")
	assert_eq(_main.current_menu().title_text(), "GNOME RANGERS")
	_main.start_new_game()
	_main.pause()
	_main.open_settings(&"pause")
	_main.close_settings()
	assert_eq(_main.state_name(), &"paused")
	assert_not_null(_main.current_menu(), "pause menu must be restored")
	assert_eq(_main.current_menu().title_text(), "PAUSED")


func _controls() -> ControlsFlow:
	return _main.get_node("ControlsFlow") as ControlsFlow


func _card() -> ControlsCard:
	return _controls().first_run_card(_main.get_node("HUD") as CanvasLayer)


func test_pause_controls_page_opens_and_returns_to_pause() -> void:
	_main.start_new_game()
	_main.pause()
	_controls().open_controls(_main, &"pause")
	assert_eq(_main.state_name(), &"controls")
	assert_not_null(_main.current_menu().get_node_or_null("Centre/ControlsCard"))
	_controls().close_controls(_main)
	assert_eq(_main.state_name(), &"paused")
	assert_eq(_main.current_menu().title_text(), "PAUSED")


func test_first_run_card_shows_once_and_persists_on_dismiss() -> void:
	Settings.configure_for_tests(FIRST_RUN_CFG)
	_main.start_new_game()
	var card: ControlsCard = _card()
	assert_not_null(card)
	if card == null:
		return
	assert_true(card.auto_dismiss_enabled())
	card.dismiss()
	await get_tree().process_frame
	var loaded := Settings.new()
	assert_true(loaded.load())
	assert_true(loaded.seen_tutorial)
	_main.start_new_game()
	assert_null(_card(), "card must not reappear after dismissal")


func test_death_screen_appears_on_player_died() -> void:
	_main.start_new_game()
	_main.on_player_died()
	assert_eq(_main.state_name(), &"dead")
	assert_eq(_main.current_menu().title_text(), "YOU WERE SQUASHED")


func test_respawn_refills_player_and_emits_boss_reset() -> void:
	_main.start_new_game()
	var level: Node3D = _make_level()
	var player: Player = level.get_node("Player") as Player
	_main.on_player_died()
	watch_signals(EventBus)
	watch_signals(GameState)
	var token_before: int = GameState.reset_token
	_main.respawn()
	assert_eq(_main.state_name(), &"playing")
	assert_eq(player.health.current, player.health.max_health)
	assert_eq(player.stamina.current, player.stamina.max_stamina)
	assert_eq(GameState.reset_token, token_before + 1)
	assert_signal_emitted(GameState, "run_reset")
	assert_signal_emitted(EventBus, "player_respawned")


func test_respawn_revives_player_state_machine() -> void:
	# A real Player has a FSM stuck in Dead after dying; the respawn signal must
	# bring it back to Idle, not just refill its pools.
	var level: Node3D = Node3D.new()
	level.name = "Level"
	var player: Node = PLAYER.instantiate()
	player.name = "Player"
	level.add_child(player)
	_main.install_level(level)
	var health: HealthComponent = player.get_node("Health") as HealthComponent
	var fsm: StateMachine = player.get_node("StateMachine") as StateMachine
	health.take_damage(health.max_health)
	assert_eq(fsm.current_state_name, &"Dead")
	_main.respawn()
	assert_eq(fsm.current_state_name, &"Idle", "player must leave Dead on respawn")
	assert_eq(health.current, health.max_health)


func test_respawn_uses_checkpoint_transform() -> void:
	_main.start_new_game()
	var level: Node3D = _make_level()
	var checkpoint := Node3D.new()
	add_child_autofree(checkpoint)
	checkpoint.global_position = Vector3(4, 0, 9)
	GameState.set_checkpoint(checkpoint, checkpoint.global_transform)
	var player: Node = level.get_node("Player")
	player.global_position = Vector3(99, 0, 99)
	_main.on_player_died()
	_main.respawn()
	assert_eq(player.global_position, Vector3(4, 0, 9))


func test_boss_defeat_shows_victory() -> void:
	_main.start_new_game()
	watch_signals(EventBus)
	EventBus.boss_defeated.emit(null)
	assert_eq(_main.state_name(), &"victory")
	assert_true(GameState.is_won())
	assert_signal_emitted(EventBus, "game_won")


func test_quit_to_title_clears_level_and_unpauses() -> void:
	_main.start_new_game()
	_main.pause()
	_main.quit_to_title()
	assert_eq(_main.state_name(), &"title")
	assert_null(_main.level())
	assert_false(get_tree().paused)


func test_quit_to_title_dismisses_an_undismissed_first_run_card() -> void:
	Settings.configure_for_tests(FIRST_RUN_CFG)
	_main.start_new_game()
	assert_not_null(_card())
	_main.quit_to_title()
	assert_eq(_main.state_name(), &"title")
	assert_null(_card(), "stray confirm on the title must not dismiss a hidden card")

	var settings := Settings.new()
	assert_false(settings.load(), "backing out must not write a tutorial preference")
	assert_false(settings.seen_tutorial, "backing out must not mark the tutorial seen")


func test_fade_transition_runs_and_settles() -> void:
	_main.start_new_game()
	_main._start_fade()
	assert_true(_main.fade_rect().visible)
	await get_tree().create_timer(0.5).timeout
	assert_almost_eq(_main.fade_rect().color.a, 0.0, 0.01)
	assert_false(_main.fade_rect().visible)


func _backdrop() -> Node:
	return _main.get_node_or_null("BackdropHost/MenuBackdrop")


func test_title_shows_backdrop_freed_on_new_game() -> void:
	assert_not_null(_backdrop(), "title opens over the Rootfall flyover")
	_main.start_new_game()
	assert_null(_backdrop(), "the flyover is freed when a run starts")
	_main.quit_to_title()
	assert_not_null(_backdrop(), "returning to the title restores the flyover")


func test_continue_on_fresh_boot_does_not_start_a_run() -> void:
	_main.continue_game()
	assert_null(_main.level(), "Continue must not load a level without a resume point")
	assert_eq(_main.state_name(), &"title")


func test_continue_after_checkpoint_resumes_at_saved_transform() -> void:
	_main.start_new_game()
	var marker := Node3D.new()
	add_child_autofree(marker)
	marker.global_position = Vector3(6, 0, -18)
	GameState.set_checkpoint(marker, marker.global_transform)
	_main.quit_to_title()
	var title: MenuScreen = _main.current_menu() as MenuScreen
	var continue_button: Button = null
	for button: Button in title.buttons():
		if button.text.to_lower() == "continue":
			continue_button = button
	assert_not_null(continue_button)
	assert_false(continue_button.disabled, "a checkpoint makes Continue available")
	_main.continue_game()
	assert_eq(_main.state_name(), &"playing")
	var player: Player = _main.level().get_node("Player") as Player
	assert_not_null(player)
	assert_almost_eq(player.global_position.x, 6.0, 0.1)
	assert_almost_eq(player.global_position.z, -18.0, 0.1)
	assert_null(_backdrop())


func test_death_and_victory_keep_the_frozen_world_no_backdrop() -> void:
	_main.start_new_game()
	_main.on_player_died()
	assert_eq(_main.state_name(), &"dead")
	assert_null(_backdrop(), "death shows the real level behind the scrim")
	EventBus.boss_defeated.emit(null)
	assert_eq(_main.state_name(), &"victory")
	assert_null(_backdrop(), "victory shows the real level behind the scrim")
