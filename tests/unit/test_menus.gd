extends GutTest
## Every menu has a valid initial focus and a closed loop of focus neighbours,
## so a gamepad can reach and activate every button without a mouse. Disabled
## actions (Continue before a run exists) are absent from that loop.

const MENUS: Array[PackedScene] = [
	preload("res://ui/menus/title.tscn"),
	preload("res://ui/menus/pause.tscn"),
	preload("res://ui/menus/settings.tscn"),
	preload("res://ui/menus/death.tscn"),
	preload("res://ui/menus/victory.tscn"),
]


func before_each() -> void:
	GameState.clear()


func after_each() -> void:
	GameState.clear()


func _focusable(menu: Control) -> Array[Button]:
	var result: Array[Button] = []
	for button: Button in menu.buttons():
		if not button.disabled:
			result.append(button)
	return result


func _button(menu: Control, label: String) -> Button:
	for button: Button in menu.buttons():
		if button.text.to_lower() == label.to_lower():
			return button
	return null


func test_each_menu_grabs_focus_on_first_button() -> void:
	for packed: PackedScene in MENUS:
		var menu: Control = packed.instantiate() as Control
		add_child_autofree(menu)
		var focusable: Array[Button] = _focusable(menu)
		assert_gt(focusable.size(), 0, menu.scene_file_path)
		assert_not_null(get_viewport().gui_get_focus_owner(), menu.scene_file_path)
		assert_eq(get_viewport().gui_get_focus_owner(), focusable[0], menu.scene_file_path)
		menu.free()


func test_each_menu_has_closed_focus_neighbour_loop() -> void:
	for packed: PackedScene in MENUS:
		var menu: Control = packed.instantiate() as Control
		add_child_autofree(menu)
		var buttons: Array[Button] = _focusable(menu)
		assert_gt(buttons.size(), 1, menu.scene_file_path)
		for i: int in range(buttons.size()):
			var current: Button = buttons[i]
			var down: NodePath = current.focus_neighbor_bottom
			assert_ne(
				down,
				NodePath(""),
				"%s %s has a down neighbour" % [menu.scene_file_path, current.text]
			)
			var next: Node = current.get_node_or_null(down)
			assert_not_null(next, "%s resolves %s" % [menu.scene_file_path, down])
			assert_true(next is Button, "%s neighbour is a button" % menu.scene_file_path)
			assert_false(
				(next as Button).disabled, "%s neighbour is enabled" % menu.scene_file_path
			)
		# A full walk visits every focusable button exactly once.
		var visited: Array[Button] = []
		var cursor: Button = buttons[0]
		for _i: int in range(buttons.size()):
			assert_false(visited.has(cursor), "%s focus loop repeats early" % menu.scene_file_path)
			visited.append(cursor)
			cursor = cursor.get_node(cursor.focus_neighbor_bottom) as Button
		assert_eq(cursor, buttons[0], "%s focus loop closes" % menu.scene_file_path)
		menu.free()


func test_title_continue_disabled_on_fresh_boot() -> void:
	var menu: Control = (MENUS[0] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	var continue_button: Button = _button(menu, "Continue")
	assert_not_null(continue_button)
	assert_true(continue_button.disabled, "no run to resume on a fresh boot")
	assert_eq(continue_button.focus_mode, Control.FOCUS_NONE)
	assert_eq(get_viewport().gui_get_focus_owner(), _button(menu, "New Game"))


func test_title_continue_enabled_after_a_run_with_a_checkpoint() -> void:
	var marker := Node3D.new()
	add_child_autofree(marker)
	marker.global_position = Vector3(2, 0, -7)
	GameState.reset_run()
	GameState.set_checkpoint(marker, marker.global_transform)
	var menu: Control = (MENUS[0] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	assert_false(_button(menu, "Continue").disabled, "checkpoint can be resumed")


func test_focus_loop_skips_disabled_continue() -> void:
	var menu: Control = (MENUS[0] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	var continue_button: Button = _button(menu, "Continue")
	var start: Button = _button(menu, "New Game")
	var cursor: Button = start
	var visited: Array[Button] = []
	for _i: int in range(3):
		assert_false(visited.has(cursor), "focus loop repeats early")
		visited.append(cursor)
		assert_ne(cursor, continue_button, "disabled Continue never owns focus")
		cursor = cursor.get_node(cursor.focus_neighbor_bottom) as Button
	assert_eq(cursor, start, "focus wraps past the disabled Continue button")


func test_menu_scrim_is_translucent() -> void:
	for packed: PackedScene in MENUS:
		var menu: Control = packed.instantiate() as Control
		add_child_autofree(menu)
		var scrim: ColorRect = menu.get_node_or_null("Scrim") as ColorRect
		assert_not_null(scrim, "%s scrim exists" % menu.scene_file_path)
		if scrim == null:
			continue
		assert_true(scrim.color.a > 0.0, "%s scrim dims the world" % menu.scene_file_path)
		assert_true(scrim.color.a < 1.0, "%s scrim shows the world" % menu.scene_file_path)
		menu.free()


func test_title_has_continue_new_settings_and_quit() -> void:
	var menu: Control = (MENUS[0] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	var labels: Array[String] = []
	for button: Button in menu.buttons():
		labels.append(button.text.to_lower())
	assert_true(labels.has("continue"))
	assert_true(labels.has("new game"))
	assert_true(labels.has("settings"))
	assert_true(labels.has("quit"))


func test_pause_has_resume_settings_and_quit_to_title() -> void:
	var menu: Control = (MENUS[1] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	var labels: Array[String] = []
	for button: Button in menu.buttons():
		labels.append(button.text.to_lower())
	assert_true(labels.has("resume"))
	assert_true(labels.has("settings"))
	assert_true(labels.has("quit to title"))


func test_death_screen_has_respawn_and_quit() -> void:
	var menu: Control = (MENUS[3] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	assert_eq(menu.title_text().to_lower(), "you were squashed")
	var labels: Array[String] = []
	for button: Button in menu.buttons():
		labels.append(button.text.to_lower())
	assert_true(labels.has("respawn"))
	assert_true(labels.has("quit to title"))


func test_victory_screen_announces_the_win() -> void:
	var menu: Control = (MENUS[4] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	assert_true(menu.title_text().to_lower().contains("victory"))
	assert_gt(menu.buttons().size(), 0)


func test_settings_menu_exposes_all_five_options() -> void:
	var menu: Control = (MENUS[2] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	var labels: String = " ".join(menu.option_labels())
	for token: String in ["Mouse", "Stick", "Invert Y", "FOV", "volume", "Graphics"]:
		assert_true(labels.contains(token), "option %s" % token)


func _labels(menu: Control) -> Array[String]:
	var labels: Array[String] = []
	for button: Button in menu.buttons():
		labels.append(button.text)
	return labels


func test_act_one_victory_offers_briar_hollow_first() -> void:
	var menu: Control = (MENUS[4] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	assert_eq(_labels(menu), ["Enter Briar Hollow", "New Game", "Quit to title"] as Array[String])
	assert_eq(menu.menu_subtitle, "Rootfall Hollow is quiet again — Briar Hollow awaits.")
	watch_signals(menu)
	_button(menu, "Enter Briar Hollow").pressed.emit()
	assert_signal_emitted_with_parameters(menu, "menu_action", [&"next_act"])


func test_act_two_victory_is_final() -> void:
	GameState.begin_act(2)
	var menu: Control = (MENUS[4] as PackedScene).instantiate() as Control
	add_child_autofree(menu)
	assert_eq(_labels(menu), ["New Game", "Quit to title"] as Array[String])
	assert_eq(menu.menu_subtitle, "Briar Hollow and Rootfall Hollow are both quiet.")
