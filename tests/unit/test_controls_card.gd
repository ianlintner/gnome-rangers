extends GutTest
## First-run controls card: every listed action gets a glyph from InputMap, and
## dismissing it records the tutorial as seen through Settings.

const CARD: PackedScene = preload("res://ui/hud/controls_card.tscn")

## Every control named by the onboarding ticket must be represented.
const REQUIRED_ACTIONS: Array[StringName] = [
	&"move_forward",
	&"move_back",
	&"move_left",
	&"move_right",
	&"look_up",
	&"look_down",
	&"look_left",
	&"look_right",
	&"sprint",
	&"dodge",
	&"attack_light",
	&"attack_heavy",
	&"aim",
	&"fire",
	&"lock_on",
	&"interact",
	&"call_mount",
	&"pause",
]

var _path: String = ""


func before_each() -> void:
	_path = "user://test_controls_card_%d.cfg" % randi()
	Settings.configure_for_tests(_path)


func after_each() -> void:
	Settings.configure_for_tests("user://settings.cfg")
	if FileAccess.file_exists(_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_path))


func test_card_lists_every_action_with_a_non_empty_glyph() -> void:
	var card: Control = CARD.instantiate() as Control
	add_child_autofree(card)
	for action: StringName in REQUIRED_ACTIONS:
		var row: Dictionary = card.row_for_action(action)
		assert_false(row.is_empty(), "row for %s" % action)
		assert_ne(String(row.get("keyboard", "")), "", "keyboard glyph for %s" % action)
		assert_ne(String(row.get("gamepad", "")), "", "gamepad glyph for %s" % action)
	assert_eq(card.row_count(), ControlsCard.GROUPS.size())


func test_glyphs_are_derived_from_input_map() -> void:
	assert_eq(ControlsCard.glyphs_for_actions([&"call_mount"], false), "C")
	assert_eq(ControlsCard.glyphs_for_actions([&"call_mount"], true), "D-DOWN")
	assert_eq(ControlsCard.glyphs_for_actions([&"attack_light"], true), "X")
	assert_eq(ControlsCard.glyphs_for_actions([&"pause"], false), "Escape")


func test_dismiss_persists_seen_tutorial_and_emits_once() -> void:
	var settings := Settings.new()
	settings.load()
	assert_false(settings.seen_tutorial)

	var card: Control = CARD.instantiate() as Control
	add_child_autofree(card)
	watch_signals(card)
	card.dismiss()

	assert_signal_emitted(card, "dismissed")
	assert_signal_emit_count(card, "dismissed", 1)

	var reloaded := Settings.new()
	reloaded.load()
	assert_true(reloaded.seen_tutorial)


func test_page_mode_neither_persists_nor_auto_dismisses() -> void:
	var card: Control = CARD.instantiate() as Control
	add_child_autofree(card)
	card.persist_on_dismiss = false
	card.dismiss_on_confirm = false
	assert_false(card.auto_dismiss_enabled())
	card.dismiss()

	var reloaded := Settings.new()
	reloaded.load()
	assert_false(reloaded.seen_tutorial)


func test_hidden_card_ignores_stray_confirm() -> void:
	var card: Control = CARD.instantiate() as Control
	add_child_autofree(card)
	card.hide()
	card._unhandled_input(_confirm_event())
	assert_false(card.is_queued_for_deletion(), "a hidden card must not save seen_tutorial")

	var reloaded := Settings.new()
	reloaded.load()
	assert_false(reloaded.seen_tutorial)


func test_visible_card_dismisses_without_consuming_confirm() -> void:
	var card: Control = CARD.instantiate() as Control
	add_child_autofree(card)
	card._unhandled_input(_confirm_event())
	assert_true(card.is_queued_for_deletion())
	assert_false(
		get_viewport().is_input_handled(), "_unhandled_input consumers need the same press"
	)


func _confirm_event() -> InputEventAction:
	var event := InputEventAction.new()
	event.action = &"interact"
	event.pressed = true
	return event
