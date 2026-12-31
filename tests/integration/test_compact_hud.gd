extends GutTest
## Measure the actual Controls and HUD nodes, including rotations in the same game.

const HUD := preload("res://ui/hud/hud.tscn")
const CARD := preload("res://ui/hud/controls_card.tscn")
const PAGE := preload("res://ui/menus/controls_page.tscn")
const ROUTE: Array[Vector2i] = [
	Vector2i(390, 844),
	Vector2i(844, 390),
	Vector2i(320, 480),
	Vector2i(320, 420),
	Vector2i(450, 390),
	Vector2i(480, 320),
	Vector2i(539, 320),
	Vector2i(540, 320),
	Vector2i(568, 320),
	Vector2i(360, 640),
	Vector2i(667, 375),
	Vector2i(1024, 600),
	Vector2i(1280, 720),
	Vector2i(390, 844),
]

var _host: SubViewport


func before_each() -> void:
	GameState.clear()
	_host = SubViewport.new()
	_host.size = ROUTE[0]
	_host.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_host)


func after_each() -> void:
	EventBus.boss_defeated.emit(null)
	MusicDirector.boss_player().stop()
	_host.free()
	GameState.clear()
	await get_tree().process_frame
	await get_tree().process_frame


func _settle() -> void:
	for _frame in 5:
		await get_tree().process_frame


func _visible_text(root: Node, screen: Rect2) -> String:
	var lines := PackedStringArray()
	for node in root.find_children("*", "Label", true, false):
		var label := node as Label
		if not label.is_visible_in_tree():
			continue
		var bounds := label.get_global_rect()
		assert_true(screen.encloses(bounds), "%s outside %s: %s" % [label.text, screen, bounds])
		assert_gte(label.get_theme_font_size("font_size"), 16, label.text)
		lines.append(label.text)
	return " ".join(lines)


func test_first_run_leaves_space_for_counters_prompts_boss_and_aim_after_rotation() -> void:
	var hud := HUD.instantiate() as Hud
	_host.add_child(hud)
	var card := CARD.instantiate() as ControlsCard
	card.layout_as_hud_overlay()
	hud.add_child(card)
	var boss := Node.new()
	boss.name = "Grukk"
	_host.add_child(boss)
	EventBus.boss_engaged.emit(boss)
	assert_eq(hud.boss_name_text(), "GRUKK")
	EventBus.mount_mounted.emit()
	EventBus.aim_changed.emit(true)
	for size in ROUTE:
		_host.size = size
		await _settle()
		var screen := Rect2(Vector2.ZERO, Vector2(size))
		var occupied := {"aim": Rect2(screen.get_center() - Vector2(52, 52), Vector2(104, 104))}
		for child: String in [
			"BarsPanel", "ObjectiveLine", "FlaskCounter", "PromptPanel", "Boss", "ControlsCard"
		]:
			var node := hud.get_node(child) as Control
			var bounds := node.get_global_rect()
			assert_true(node.is_visible_in_tree(), "%s visible" % child)
			assert_true(screen.encloses(bounds), "%s %s off-screen at %s" % [child, bounds, size])
			for other: String in occupied:
				assert_false(
					bounds.intersects(occupied[other]),
					"%s overlaps %s at %s" % [child, other, size]
				)
			occupied[child] = bounds
		var copy := _visible_text(card, card.get_global_rect()).to_lower()
		assert_string_contains(copy, "dismiss")
		assert_string_contains(copy, "controls")
		_visible_text(hud, screen)


func test_controller_confirming_new_game_sets_first_lesson_before_another_input() -> void:
	const TEST_CFG := "user://test_first_joy_lesson.cfg"
	Settings.configure_for_tests(TEST_CFG)
	_host.size = Vector2i(480, 320)
	var game := preload("res://main.tscn").instantiate() as GameFlow
	game.level_scene = null
	_host.add_child(game)
	await _settle()
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_A
	for pressed: bool in [true, false]:
		button.pressed = pressed
		_host.push_input(button, true)
	await _settle()
	Settings.configure_for_tests(Settings.DEFAULT_PATH)
	Settings.discard_test_config(TEST_CFG)
	assert_eq(game.state_name(), &"playing")
	var card := game.get_node("HUD/ControlsCard") as ControlsCard
	for size in ROUTE:
		_host.size = size
		await _settle()
		var copy := _visible_text(card, card.get_global_rect())
		if size.x < 540 and size.y <= 420:
			var stacked := "Dismiss A Controls START"
			assert_eq(copy, stacked if size.x < 452 else "A  Dismiss START  Controls", str(size))
		elif size.x < 960:
			assert_string_contains(copy, "A / E  Dismiss")


func test_active_pad_glyphs_follow_real_input_not_stick_drift() -> void:
	var hud := HUD.instantiate() as Hud
	_host.add_child(hud)
	var card := CARD.instantiate() as ControlsCard
	card.layout_as_hud_overlay()
	hud.add_child(card)
	var prompt := hud.get_node("PromptPanel") as PromptPanel
	prompt.set_lock_candidate(true)
	await _settle()
	var counter := hud.get_node("FlaskCounter/Label") as Label
	var joy := InputEventJoypadMotion.new()
	joy.axis = JOY_AXIS_LEFT_X
	joy.axis_value = 0.8
	_host.push_input(joy, true)
	EventBus.player_flask_changed.emit(2, 3)
	assert_eq(counter.text, "FLASK 2/3 [D-UP]")
	await _settle()
	var pad_copy := _visible_text(card, card.get_global_rect())
	assert_string_contains(pad_copy, "A / E  Dismiss")
	assert_true(prompt.displayed_text().begins_with("[RB]"))
	_host.push_input(InputEventMouseMotion.new(), true)
	assert_eq(counter.text, "FLASK 2/3 [D-UP]")
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_W
	_host.push_input(key, true)
	assert_eq(counter.text, "FLASK 2/3 [R]")
	await _settle()
	assert_string_contains(_visible_text(card, card.get_global_rect()), "E / A  Dismiss")
	assert_true(prompt.displayed_text().begins_with("[F / MMB]"))
	joy.axis_value = 0.05
	_host.push_input(joy, true)
	assert_eq(counter.text, "FLASK 2/3 [R]")
	assert_true(prompt.displayed_text().begins_with("[F / MMB]"), "ignore drift")
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_X
	button.pressed = true
	_host.push_input(button, true)
	assert_eq(counter.text, "FLASK 2/3 [D-UP]")


func test_full_reference_includes_cycle_and_mounted_pounce() -> void:
	var card := CARD.instantiate() as ControlsCard
	_host.size = Vector2i(1280, 720)
	_host.add_child(card)
	await _settle()
	var text := _visible_text(card, card.get_global_rect()).to_lower()
	for word: String in ["wheel", "d-left", "d-right", "pounce", "gallop", "lock"]:
		assert_string_contains(text, word)
	for action: StringName in [&"lock_switch_left", &"lock_switch_right"]:
		assert_false(card.row_for_action(action).is_empty())


func test_compact_pause_reference_is_readable_and_back_remains_available() -> void:
	var page := PAGE.instantiate() as MenuScreen
	_host.add_child(page)
	var card := page.get_node("Centre/ControlsCard") as ControlsCard
	for size: Vector2i in [
		Vector2i(390, 844), Vector2i(844, 390), Vector2i(568, 320), Vector2i(320, 480)
	]:
		_host.size = size
		await _settle()
		var screen := Rect2(Vector2.ZERO, Vector2(size))
		var seen := ""
		var anchor := page.first_button().get_global_rect()
		for _turn in 5:
			var back := page.first_button().get_global_rect()
			assert_eq(back, anchor, "Back stays put on the last page")
			assert_true(screen.encloses(back), "Back %s at %s" % [back, size])
			assert_true(
				screen.encloses(card.get_global_rect()),
				"reference %s at %s" % [card.get_global_rect(), size]
			)
			assert_false(back.intersects(card.get_global_rect()))
			seen += _visible_text(card, card.get_global_rect()).to_lower()
			var right := InputEventAction.new()
			right.action = &"ui_right"
			right.pressed = true
			_host.push_input(right, true)
			await _settle()
		for word: String in ["move", "look", "dodge", "mount", "pounce", "flask", "lock", "bow"]:
			assert_string_contains(seen, word, "%s reachable at %s" % [word, size])


func test_compact_menus_fit_with_reachable_focus_after_rotation() -> void:
	for scene: String in ["title", "pause", "death", "victory", "settings"]:
		var menu := load("res://ui/menus/%s.tscn" % scene) as PackedScene
		var page := menu.instantiate() as MenuScreen
		_host.add_child(page)
		for view in ROUTE:
			_host.size = view
			await _settle()
			var screen := Rect2(Vector2.ZERO, Vector2(view))
			var centre := page.get_node("Centre") as VBoxContainer
			var bounds := centre.get_global_rect()
			assert_true(screen.encloses(bounds), "%s %s at %s" % [page.title_text(), bounds, view])
			if scene == "settings":
				assert_true(page.buttons()[0].text.begins_with("Mouse sensitivity:"))
				assert_true(page.buttons()[4].text.begins_with("Master volume:"))
				assert_true(page.buttons()[7].text.begins_with("Graphics:"))
				assert_eq(page.buttons()[8].text, "Back")
			for button: Button in page.buttons():
				assert_true(screen.encloses(button.get_global_rect()), button.text)
				assert_gte(button.size.y, 44.0)
				if button.autowrap_mode == TextServer.AUTOWRAP_WORD:
					var insets := button.get_theme_stylebox("normal").get_minimum_size()
					var inside := button.size - insets
					var font := button.get_theme_font("font")
					var pts := button.get_theme_font_size("font_size")
					var ink := font.get_multiline_string_size(
						button.text, HORIZONTAL_ALIGNMENT_CENTER, inside.x, pts
					)
					assert_lte(ink.x, inside.x, button.text)
					assert_lte(ink.y, inside.y, button.text)
					continue
				var label_width := (
					button
					. get_theme_font("font")
					. get_string_size(
						button.text,
						HORIZONTAL_ALIGNMENT_LEFT,
						-1,
						button.get_theme_font_size("font_size")
					)
					. x
				)
				assert_lte(label_width + 32.0, button.size.x, button.text)
			var first := page.first_button()
			if page.buttons().size() == 9 and view.y <= 390:
				for i: int in 4:
					var left := page.buttons()[i]
					var right := page.buttons()[i + 4]
					assert_true(left.get_node(left.focus_neighbor_right) == right)
					assert_true(right.get_node(right.focus_neighbor_left) == left)
					assert_eq(left.position.y, right.position.y)
					assert_gt(right.position.x, left.position.x)
			if not first.disabled:
				var focused := first
				var visited: Array[Button] = []
				for i: int in page.buttons().size():
					visited.append(focused)
					focused = focused.get_node(focused.focus_neighbor_bottom) as Button
				assert_true(focused == first, "focus wraps to first action")
				for choice: Button in page.buttons():
					assert_true(visited.has(choice), choice.text)
		page.free()


func test_laptop_first_lesson_and_pause_reference_read_at_normal_distance() -> void:
	var card := CARD.instantiate() as ControlsCard
	card.layout_as_hud_overlay()
	_host.add_child(card)
	var page := PAGE.instantiate() as MenuScreen
	_host.add_child(page)
	var reference := page.get_node("Centre/ControlsCard") as ControlsCard
	for size: Vector2i in [
		Vector2i(1440, 830), Vector2i(1280, 720), Vector2i(1040, 520), Vector2i(1512, 900)
	]:
		_host.size = size
		await _settle()
		var screen := Rect2(Vector2.ZERO, Vector2(size))
		var bounds := card.get_global_rect()
		assert_true(screen.encloses(bounds))
		assert_lte(bounds.size.x, size.x * 0.4, "keep the view of the fight")
		var copy := _visible_text(card, bounds).to_lower()
		for word: String in [
			"move", "look", "lock", "light", "heavy", "dodge", "dismiss", "controls"
		]:
			assert_string_contains(copy, word)
		var rendered := 0
		for node in card.find_children("*", "Label", true, false):
			var label := node as Label
			if label.is_visible_in_tree():
				rendered += 1
				assert_gte(label.get_theme_font_size("font_size"), 20, label.text)
		assert_lte(rendered, 24, "start with essentials, not a full reference table")
		assert_true(
			screen.encloses(reference.get_global_rect()),
			"reference %s in %s" % [reference.get_global_rect(), screen]
		)
		_visible_text(reference, reference.get_global_rect())
		assert_true(screen.encloses(page.buttons()[0].get_global_rect()), "Back fits")


func test_objective_stays_readable_against_bright_fog_at_laptop_size() -> void:
	_host.size = Vector2i(1440, 830)
	var hud := HUD.instantiate() as Hud
	_host.add_child(hud)
	await _settle()
	var objective := hud.get_node("ObjectiveLine") as Label
	assert_gte(objective.get_theme_font_size("font_size"), 20)
	assert_true(objective.has_theme_stylebox_override("normal"))
	var paths: Array[String] = [
		"BarsPanel/Bars/HealthRow/Label", "FlaskCounter/Label", "PromptPanel/Prompt"
	]
	for path in paths:
		var label := hud.get_node(path) as Label
		assert_gte(label.get_theme_font_size("font_size"), 18, path)


func test_tracks_stay_positive_while_the_canvas_is_being_sized() -> void:
	var hud := HUD.instantiate() as Hud
	_host.add_child(hud)
	for size: Vector2i in [Vector2i(64, 64), Vector2i(320, 480), Vector2i(1440, 830)]:
		_host.size = size
		await _settle()
		var previous := INF
		for key: String in ["HealthTrack", "StaminaTrack", "MountHealthTrack"]:
			var track := hud.find_child(key, true, false) as PanelContainer
			var width := track.custom_minimum_size.x
			assert_gt(width, 2.0 * HudBuilder.BORDER, key)
			assert_lt(width, previous, key)
			previous = width


func test_first_prompt_is_not_pushed_below_the_window_after_a_hidden_rotation() -> void:
	var hud := HUD.instantiate() as Hud
	_host.add_child(hud)
	var panel := hud.get_node("PromptPanel") as PromptPanel
	var label := panel.get_node("Prompt") as Label
	for size: Vector2i in ROUTE:
		panel.set_gameplay_active(false)
		EventBus.mount_prompt_changed.emit(false, false)
		_host.size = Vector2i(size.y, size.x)
		await _settle()
		_host.size = size
		await _settle()
		panel.set_gameplay_active(true)
		EventBus.mount_prompt_changed.emit(true, false)
		await _settle()
		var screen := Rect2(Vector2.ZERO, Vector2(size))
		var bounds := panel.get_global_rect()
		assert_true(label.is_visible_in_tree())
		assert_string_contains(label.text, "Whistle")
		assert_true(screen.encloses(bounds), "first visible prompt %s at %s" % [bounds, size])
		assert_true(bounds.encloses(label.get_global_rect()), "text inside prompt")
		assert_lte(label.get_line_count(), 2, "no pile of individually wrapped letters")


func test_hidden_camp_prompt_uses_its_slot_width_before_the_first_rotation() -> void:
	# The first lesson owns E. Cache Rest without offering it until dismissal.
	# The panel has never allocated its hidden label any width.
	var camp := Interactable.new()
	camp.prompt_text = "Rest"
	_host.add_child(camp)
	for initial: Vector2i in [Vector2i(390, 844), Vector2i(844, 390), Vector2i(320, 568)]:
		_host.size = initial
		var hud := HUD.instantiate() as Hud
		_host.add_child(hud)
		var panel := hud.get_node("PromptPanel") as PromptPanel
		var label := panel.get_node("Prompt") as Label
		panel.set_lesson_owns_interact(true)
		panel.set_interactable(camp)
		await _settle()
		assert_false(panel.visible)
		assert_false(label.text.contains("Rest"), "no blocked interaction during the lesson")
		_host.size = Vector2i(initial.y, initial.x)
		await _settle()
		panel.set_lesson_owns_interact(false)
		await _settle()
		var screen := Rect2(Vector2.ZERO, Vector2(_host.size))
		for step in range(2):
			if step == 1:
				panel.set_interactable(null)
				panel.set_mount_state(true, false)
				await _settle()
			assert_string_contains(label.text, "Rest" if step == 0 else "Whistle")
			assert_true(label.is_visible_in_tree())
			assert_true(screen.encloses(panel.get_global_rect()), "panel after %s" % initial)
			assert_true(screen.encloses(label.get_global_rect()), "text after %s" % initial)
			assert_lte(label.get_line_count(), 2)
		hud.free()
