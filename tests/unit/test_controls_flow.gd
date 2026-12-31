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
	add_child(_main)
	_controls = _main.get_node("ControlsFlow") as ControlsFlow
	_hud = _main.get_node("HUD") as CanvasLayer


func after_each() -> void:
	_main.free()
	get_tree().paused = false
	GameState.clear()
	Settings.configure_for_tests(Settings.DEFAULT_PATH)
	Settings.discard_test_config(FIRST_RUN_CFG)
	# GameFlow detaches the previous menu before queueing it for deletion.
	await get_tree().process_frame
	await get_tree().process_frame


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


func test_pause_and_reference_hide_gameplay_prompts_without_consuming_tutorial() -> void:
	_main.start_new_game()
	var first := _controls.first_run_card(_hud)
	var prompt := _hud.get_node("PromptPanel") as PromptPanel
	prompt.set_mount_state(true, false)
	assert_true(first.is_visible_in_tree())
	assert_true(prompt.is_visible_in_tree())
	_main.pause()
	assert_false(first.is_visible_in_tree(), "tutorial is not a pause control")
	assert_false(prompt.is_visible_in_tree(), "no interaction under the pause choices")
	_controls.open_controls(_main, &"paused")
	assert_false(first.is_visible_in_tree(), "only one controls card at a time")
	_controls.close_controls(_main)
	_main.resume()
	assert_true(first.is_visible_in_tree(), "must still be able to dismiss tutorial")
	assert_true(prompt.is_visible_in_tree(), "restore the interaction on resume")


func test_interact_is_offered_only_once_the_first_lesson_releases_it() -> void:
	_main.start_new_game()
	var card := _controls.first_run_card(_hud)
	var prompt := _hud.get_node("PromptPanel") as PromptPanel
	var rest := Interactable.new()
	rest.prompt_text = "Rest"
	add_child_autofree(rest)
	prompt.set_interactable(rest)
	assert_false(prompt.displayed_text().contains("Rest"), "E dismisses instead of resting")
	prompt.set_lock_candidate(true)
	assert_true(prompt.is_visible_in_tree(), "Rest cannot hide F")
	assert_eq(prompt.current_prompt(), PromptPanel.LOCK)
	prompt.set_interactable(null)
	prompt.set_mount_state(true, true)
	assert_true(prompt.is_visible_in_tree(), "Mount cannot hide F")
	assert_eq(prompt.current_prompt(), PromptPanel.LOCK)
	prompt.set_lock_candidate(false)
	assert_true(prompt.is_visible_in_tree(), "Mount cannot hide C")
	assert_eq(prompt.current_prompt(), PromptPanel.WHISTLE)
	prompt.set_mount_state(false, false)
	prompt.set_interactable(rest)
	_main.pause()
	_main.resume()
	assert_false(prompt.is_visible_in_tree(), "pause did not dismiss the lesson")
	card.dismiss()
	await get_tree().process_frame
	assert_true(prompt.is_visible_in_tree(), "restore the same interaction without moving")
	assert_string_contains(prompt.displayed_text(), "Rest")
