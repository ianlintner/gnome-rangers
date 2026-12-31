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
	&"heal",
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
	assert_eq(ControlsCard.glyphs_for_actions([&"heal"], false), "R")
	assert_eq(ControlsCard.glyphs_for_actions([&"heal"], true), "D-UP")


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


func test_visible_card_dismisses_and_swallows_confirm() -> void:
	var card: Control = CARD.instantiate() as Control
	add_child_autofree(card)
	card._unhandled_input(_confirm_event())
	assert_true(card.is_queued_for_deletion())
	assert_true(get_viewport().is_input_handled(), "the dismissing press is consumed")


func test_dismissal_does_not_also_rest_or_dodge() -> void:
	# Polled gameplay states read InputSwallow.just_pressed on the next physics tick; consuming
	# the event alone would not stop them, so the card must void the presses it consumed.
	var cases: Array[Dictionary] = [
		{"key": KEY_E, "also": &"interact"},
		{"key": KEY_SPACE, "also": &"dodge"},
	]
	for entry: Dictionary in cases:
		var card: Control = CARD.instantiate() as Control
		add_child_autofree(card)
		var event := InputEventKey.new()
		event.keycode = entry["key"]
		event.physical_keycode = entry["key"]
		event.pressed = true
		var also: StringName = entry["also"]
		Input.action_press(also)
		assert_true(Input.is_action_pressed(also), "precondition: %s pressed" % also)
		card._unhandled_input(event)
		assert_true(card.is_queued_for_deletion(), "key %d dismisses" % entry["key"])
		assert_false(Input.is_action_pressed(also), "dismissing must not also %s" % also)
		# The tick on which a player state would see the press.
		await get_tree().physics_frame
		assert_false(InputSwallow.just_pressed(also), "%s not just-pressed" % also)
		Input.action_release(also)


func test_a_press_nothing_swallowed_is_still_just_pressed() -> void:
	await get_tree().physics_frame
	Input.action_press(&"dodge")
	await get_tree().physics_frame
	assert_true(InputSwallow.just_pressed(&"dodge"))
	Input.action_release(&"dodge")


func test_dismissal_leaves_builtin_ui_actions_alone() -> void:
	# Space is both `dodge` and the built-in ui_accept; only the gameplay action
	# may be released, so menu confirm/focus actions keep their state.
	var card: Control = CARD.instantiate() as Control
	add_child_autofree(card)
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.physical_keycode = KEY_SPACE
	event.pressed = true
	assert_true(event.is_action(&"dodge"), "precondition: Space matches dodge")
	assert_true(event.is_action(&"ui_accept"), "precondition: Space matches ui_accept")
	Input.action_press(&"dodge")
	Input.action_press(&"ui_accept")
	card._unhandled_input(event)
	assert_true(card.is_queued_for_deletion(), "Space dismisses")
	assert_false(Input.is_action_pressed(&"dodge"), "dodge released")
	assert_true(Input.is_action_pressed(&"ui_accept"), "ui_accept untouched")
	Input.action_release(&"ui_accept")


func test_every_confirm_action_still_dismisses() -> void:
	for action: StringName in ControlsCard.CONFIRM_ACTIONS:
		var card: Control = CARD.instantiate() as Control
		add_child_autofree(card)
		var event := InputEventAction.new()
		event.action = action
		event.pressed = true
		card._unhandled_input(event)
		assert_true(card.is_queued_for_deletion(), "%s dismisses" % action)


func test_card_text_is_at_least_16_px_with_4_5_contrast_on_its_backing() -> void:
	var card: ControlsCard = CARD.instantiate() as ControlsCard
	add_child_autofree(card)
	var backing: Color = ContrastMath.worst_case_backing(ControlsCard.backing_color())
	var labels: Array[Label] = []
	for node: Node in card.find_children("*", "Label", true, false):
		labels.append(node as Label)
	assert_gt(labels.size(), 30, "title, hint, headers and 13 rows are all labels")
	for label: Label in labels:
		assert_gte(label.get_theme_font_size(&"font_size"), 16, "%s is >= 16 px" % label.text)
		var ratio: float = ContrastMath.ratio(label.get_theme_color(&"font_color"), backing)
		assert_gte(ratio, 4.5, "%s contrast %.2f" % [label.text, ratio])


func test_lock_rest_whistle_and_mount_show_keyboard_and_pad_bindings() -> void:
	var card: ControlsCard = CARD.instantiate() as ControlsCard
	add_child_autofree(card)
	for action: StringName in [&"lock_on", &"interact", &"call_mount"]:
		var row: Dictionary = card.row_for_action(action)
		assert_ne(String(row["keyboard"]), "", "%s keyboard" % action)
		assert_ne(String(row["gamepad"]), "", "%s gamepad" % action)
	var labels: Array[String] = []
	for group: Dictionary in ControlsCard.GROUPS:
		labels.append(String(group["label"]))
	for wanted: String in ["Rest / interact", "Whistle for cat", "Mount / dismount", "Lock on"]:
		assert_has(labels, wanted)


func test_mouse_look_and_aim_fire_are_distinct_from_light_attack() -> void:
	var look: Dictionary = {}
	var aim_fire: Dictionary = {}
	for group: Dictionary in ControlsCard.GROUPS:
		if group["label"] == "Look":
			look = group
		if (group["actions"] as Array).has(&"aim"):
			aim_fire = group
	assert_string_contains(ControlsCard.glyphs_for_group(look, false), "MOUSE")
	assert_eq(ControlsCard.glyphs_for_group(aim_fire, false), "Q + J / LMB")
	assert_eq(ControlsCard.glyphs_for_group(aim_fire, true), "LT + RT")
	assert_eq(ControlsCard.glyphs_for_actions([&"attack_light"], false), "J / LMB")


func test_changed_binding_propagates_to_rows_and_hint() -> void:
	var original: Array[InputEvent] = InputMap.action_get_events(&"interact")
	InputMap.action_erase_events(&"interact")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F
	InputMap.action_add_event(&"interact", key)
	var card: ControlsCard = CARD.instantiate() as ControlsCard
	add_child_autofree(card)
	var row: Dictionary = card.row_for_action(&"interact")
	assert_eq(String(row["keyboard"]), "F")
	assert_string_contains(ControlsCard.dismiss_hint_text(), "F")
	InputMap.action_erase_events(&"interact")
	for event: InputEvent in original:
		InputMap.action_add_event(&"interact", event)
	assert_eq(ControlsCard.glyphs_for_actions([&"interact"], false), "E")


func _confirm_event() -> InputEventAction:
	var event := InputEventAction.new()
	event.action = &"interact"
	event.pressed = true
	return event
