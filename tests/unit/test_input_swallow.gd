extends GutTest
## The press that dismisses the controls card must not reach gameplay, and only that press.
## Driven with real device events through Input and the viewport.

const CARD: PackedScene = preload("res://ui/hud/controls_card.tscn")

var _path: String = ""


func before_each() -> void:
	_path = "user://test_input_swallow_%d.cfg" % randi()
	Settings.configure_for_tests(_path)


func after_each() -> void:
	Settings.configure_for_tests("user://settings.cfg")
	if FileAccess.file_exists(_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_path))


func test_pad_y_dismissal_does_not_also_start_a_heavy_attack() -> void:
	add_child_autofree(PlayerWorld.make_floor())
	var player: Player = PlayerWorld.make_player()
	add_child_autofree(player)
	await wait_physics_frames(3)
	var dismissals: Array[ControlsCard] = []
	(_add_card() as ControlsCard).dismissed.connect(
		func(card: ControlsCard) -> void: dismissals.append(card)
	)
	await _send(_pad(JOY_BUTTON_Y, true))
	assert_eq(dismissals.size(), 1, "Y dismisses")
	assert_ne(player.state_machine.current_state_name, &"AttackHeavy")
	await _send(_pad(JOY_BUTTON_Y, false))
	# Control: with the card gone the very next press of the same button does attack.
	await _send(_pad(JOY_BUTTON_Y, true))
	assert_eq(player.state_machine.current_state_name, &"AttackHeavy")
	await _send(_pad(JOY_BUTTON_Y, false))


func test_key_repeat_of_the_dismissing_press_stays_swallowed() -> void:
	_add_card()
	await _send(_key(KEY_E, true))
	for i: int in 3:
		await get_tree().physics_frame
		Input.parse_input_event(_key(KEY_E, true, true))
		Input.flush_buffered_events()
		await get_tree().physics_frame
		assert_false(InputSwallow.just_pressed(&"interact"), "repeat %d" % i)
		assert_false(Input.is_action_pressed(&"interact"), "repeat %d not held" % i)
	await _send(_key(KEY_E, false))


func test_another_binding_does_not_re_enable_repeats_of_the_dismissing_press() -> void:
	await _assert_overlap_keeps_repeats_swallowed(KEY_E, JOY_BUTTON_A, &"interact")


func test_another_binding_does_not_re_enable_dodge_repeats() -> void:
	await _assert_overlap_keeps_repeats_swallowed(KEY_SPACE, JOY_BUTTON_B, &"dodge")


func test_a_new_press_before_the_next_tick_is_not_swallowed() -> void:
	_add_card()
	await get_tree().physics_frame
	for pressed: bool in [true, false, true]:
		Input.parse_input_event(_key(KEY_E, pressed))
	Input.flush_buffered_events()
	await get_tree().physics_frame
	assert_true(InputSwallow.just_pressed(&"interact"))
	await _send(_key(KEY_E, false))


func test_a_tap_that_dismisses_within_one_tick_is_still_swallowed() -> void:
	_add_card()
	await get_tree().physics_frame
	Input.parse_input_event(_key(KEY_E, true))
	Input.parse_input_event(_key(KEY_E, false))
	Input.flush_buffered_events()
	await get_tree().physics_frame
	assert_false(InputSwallow.just_pressed(&"interact"))


func test_gameplay_never_polls_just_pressed_past_the_swallow_filter() -> void:
	var offenders: Array[String] = []
	var dirs: Array[String] = ["res://actors", "res://camera"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub: String in DirAccess.get_directories_at(dir):
			dirs.append(dir.path_join(sub))
		for file: String in DirAccess.get_files_at(dir):
			var path: String = dir.path_join(file)
			if not file.ends_with(".gd"):
				continue
			if FileAccess.get_file_as_string(path).contains("Input.is_action_just_pressed"):
				offenders.append(path)
	assert_eq(offenders, [] as Array[String])


## Dismiss with `code` and keep it held, then press and release `button`, bound to the same
## action. The pad press is its own press; the held key's repeats stay consumed throughout.
func _assert_overlap_keeps_repeats_swallowed(
	code: Key, button: JoyButton, action: StringName
) -> void:
	_add_card()
	await _send(_key(code, true))
	await get_tree().physics_frame
	Input.parse_input_event(_pad(button, true))
	Input.flush_buffered_events()
	await get_tree().physics_frame
	assert_true(InputSwallow.just_pressed(action), "pad press passes")
	await _send(_key(code, true, true))
	assert_true(Input.is_action_pressed(action), "repeat does not drop the held pad press")
	await _send(_pad(button, false))
	for i: int in 2:
		await get_tree().physics_frame
		Input.parse_input_event(_key(code, true, true))
		Input.flush_buffered_events()
		await get_tree().physics_frame
		assert_false(InputSwallow.just_pressed(action), "repeat %d" % i)
		assert_false(Input.is_action_pressed(action), "repeat %d not held" % i)
	await _send(_key(code, false))
	await get_tree().physics_frame
	Input.parse_input_event(_key(code, true))
	Input.flush_buffered_events()
	await get_tree().physics_frame
	assert_true(InputSwallow.just_pressed(action), "next press of the key passes")
	await _send(_key(code, false))


func _add_card() -> Control:
	var card: Control = CARD.instantiate() as Control
	add_child_autofree(card)
	return card


## Delivers a real device event through Input and the viewport, then lets gameplay poll it.
func _send(event: InputEvent) -> void:
	await get_tree().physics_frame
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await wait_physics_frames(2)


func _key(code: Key, pressed: bool, echo: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	event.echo = echo
	return event


func _pad(button: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	return event
