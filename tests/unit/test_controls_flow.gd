extends GutTest
## ControlsFlow: controls page return target and first-run card lifecycle.

const MAIN: PackedScene = preload("res://main.tscn")
const FIRST_RUN_CFG: String = "user://test_settings_controls_flow.cfg"

var _main: GameFlow = null
var _controls: ControlsFlow = null
var _hud: CanvasLayer = null


func before_each() -> void:
	GameState.clear()
	Settings.configure_for_tests(FIRST_RUN_CFG)
	_main = MAIN.instantiate() as GameFlow
	add_child_autofree(_main)
	_controls = _main.get_node("ControlsFlow") as ControlsFlow
	_hud = _main.get_node("HUD") as CanvasLayer


func after_each() -> void:
	_main.free()
	get_tree().paused = false
	GameState.clear()
	Settings.configure_for_tests(Settings.DEFAULT_PATH)
	Settings.discard_test_config(FIRST_RUN_CFG)


func test_close_from_title_returns_to_title() -> void:
	_controls.open_controls(_main, &"title")
	assert_eq(_main.state_name(), &"controls")
	_controls.close_controls(_main)
	assert_eq(_main.state_name(), &"title")


func test_close_from_pause_returns_to_pause() -> void:
	_main.start_new_game()
	_main.pause()
	_controls.open_controls(_main, &"paused")
	_controls.close_controls(_main)
	assert_eq(_main.state_name(), &"paused")


func test_close_outside_controls_is_a_noop() -> void:
	_controls.close_controls(_main)
	assert_eq(_main.state_name(), &"title")


func test_first_run_card_added_once_and_dismissed() -> void:
	_controls.show_first_run_card(_hud, true)
	assert_not_null(_controls.first_run_card(_hud))
	_controls.show_first_run_card(_hud, true)
	assert_eq(_hud.find_children("ControlsCard", "", false, false).size(), 1)
	_controls.dismiss_first_run_card(_hud)
	assert_null(_controls.first_run_card(_hud))


func test_first_run_card_respects_disabled_flag() -> void:
	_controls.show_first_run_card(_hud, false)
	assert_null(_controls.first_run_card(_hud))
