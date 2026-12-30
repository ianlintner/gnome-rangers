extends GutTest
## Exercise the real menu, save file, and active player rig together.

const MAIN: PackedScene = preload("res://main.tscn")
const TEST_PATH: String = "user://test_menu_camera.cfg"
const STEP: float = 1.0 / 60.0

var _main: Node
var _mouse_mode: Input.MouseMode


## Model a successful write whose tail was lost on close. Use the actual file
## path and serializer so the protection covers both stages of a repair.
class ShortWriteSettings:
	extends Settings

	var truncate_backup := false

	func _write_file(path: String, data: PackedByteArray) -> bool:
		if path.ends_with(".corrupt") == truncate_backup:
			return super._write_file(path, data.slice(0, 16))
		return super._write_file(path, data)


func before_each() -> void:
	_mouse_mode = Input.mouse_mode
	GameState.clear()
	Settings.discard_test_config(TEST_PATH)
	Settings.discard_test_config(TEST_PATH + ".corrupt")
	Settings.discard_test_config(TEST_PATH + ".corrupt.1")
	Settings.configure_for_tests(TEST_PATH)
	_main = MAIN.instantiate()
	_main.show_first_run_tutorial = false
	add_child(_main)


func after_each() -> void:
	Input.action_release(&"look_right")
	Input.action_release(&"look_down")
	_main.free()
	get_tree().paused = false
	GameState.clear()
	Settings.configure_for_tests(Settings.DEFAULT_PATH)
	Settings.discard_test_config(TEST_PATH)
	Settings.discard_test_config(TEST_PATH + ".corrupt")
	Settings.discard_test_config(TEST_PATH + ".corrupt.1")
	Input.mouse_mode = _mouse_mode
	# GameFlow queues detached menus for deletion. Let Godot finish freeing them.
	await get_tree().process_frame
	await get_tree().process_frame


func _press(action: StringName) -> void:
	var menu := _main.current_menu() as MenuScreen
	var actions: Array = menu.menu_actions()
	for i: int in actions.size():
		if actions[i][&"action"] == action:
			var button: Button = menu.buttons()[i]
			assert_false(button.disabled)
			button.pressed.emit()
			return
	fail_test("No menu action: %s" % action)


func _rig() -> ThirdPersonCamera:
	var player := _main.level().get_node(^"Player") as Player
	return player.camera


func _check_look(rig: ThirdPersonCamera, mouse: float, stick: float, inverted: bool) -> void:
	var vertical: float = 1.0 if inverted else -1.0
	assert_eq(rig.invert_y, inverted)
	assert_almost_eq(rig.look_sensitivity, mouse, 0.001, "mouse speed")
	# The dummy headless display cannot capture the pointer. On X11 exercise
	# the same motion that the desktop game receives, not just its multiplier.
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		rig.yaw = 0.0
		rig.pitch = 0.0
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(40, 20)
		rig._unhandled_input(motion)
		var scale: float = rig.tuning.mouse_radians_per_pixel * mouse
		assert_almost_eq(rig.yaw, -40.0 * scale, 0.0001, "mouse yaw")
		assert_almost_eq(rig.pitch, vertical * 20.0 * scale, 0.0001, "mouse pitch")
	rig.yaw = 0.0
	rig.pitch = 0.0
	Input.action_press(&"look_right")
	Input.action_press(&"look_down")
	rig._physics_process(STEP)
	Input.action_release(&"look_down")
	Input.action_release(&"look_right")
	var angle: float = rig.tuning.stick_radians_per_second * stick * STEP / sqrt(2.0)
	assert_almost_eq(rig.yaw, -angle, 0.0001, "stick yaw")
	assert_almost_eq(rig.pitch, vertical * angle, 0.0001, "stick pitch")


func test_title_and_pause_controls_reach_the_live_camera_and_survive_reload() -> void:
	_press(&"settings")
	_press(&"mouse_sensitivity")
	_press(&"invert_y")
	_press(&"fov")
	_press(&"back")
	_press(&"new_game")
	var rig: ThirdPersonCamera = _rig()
	_check_look(rig, 1.25, 1.0, true)
	assert_almost_eq(rig.camera.fov, 75.0, 0.01, "saved title FOV")
	var heading := Vector2(rig.yaw, rig.pitch)
	_main.pause()
	var hud := _main.get_node(^"HUD") as CanvasLayer
	assert_true(hud.visible)
	_press(&"settings")
	assert_false(hud.visible, "Rest prompt must not show through Back")
	_press(&"stick_sensitivity")
	_press(&"stick_sensitivity")
	_press(&"invert_y")
	_press(&"fov")
	assert_true(get_tree().paused)
	assert_eq(Vector2(rig.yaw, rig.pitch), heading, "leave the player facing the same way")
	assert_almost_eq(rig.camera.fov, 80.0, 0.01, "paused rig updated immediately")
	_press(&"back")
	assert_true(hud.visible, "restore the HUD on return to pause")
	_press(&"resume")
	assert_same(_rig(), rig)
	_check_look(rig, 1.25, 1.5, false)
	rig.set_aim_mode(true)
	rig._physics_process(2.0)
	assert_almost_eq(rig.camera.fov, rig.tuning.aim_fov, 0.1)
	_main.pause()
	_press(&"settings")
	_press(&"fov")
	assert_almost_eq(rig.camera.fov, rig.tuning.aim_fov, 0.1, "keep bow framing")
	_press(&"back")
	_press(&"resume")
	rig.set_aim_mode(false)
	rig._physics_process(2.0)
	assert_almost_eq(rig.camera.fov, 85.0, 0.1, "return to new FOV")
	_main.quit_to_title()
	_press(&"new_game")
	_check_look(_rig(), 1.25, 1.5, false)
	assert_almost_eq(_rig().camera.fov, 85.0, 0.1, "reload")


func test_legacy_keys_fill_only_missing_settings_and_survive_a_menu_edit() -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "look_sensitivity", 1.75)
	config.set_value("controls", "invert_y", true)
	config.set_value("controls", "custom_binding", 4)
	config.set_value("input", "mouse_sensitivity", 0.5)
	config.set_value("video", "fov", 90.0)
	assert_eq(config.save(TEST_PATH), OK)
	_press(&"new_game")
	_check_look(_rig(), 0.5, 1.75, true)
	_main.pause()
	_press(&"settings")
	_press(&"invert_y")
	_press(&"back")
	_press(&"resume")
	_check_look(_rig(), 0.5, 1.75, false)
	var saved := ConfigFile.new()
	assert_eq(saved.load(TEST_PATH), OK)
	assert_eq(saved.get_value("controls", "custom_binding", -1), 4)
	assert_almost_eq(_rig().camera.fov, 90.0, 0.01)


func test_invalid_look_values_dont_poison_the_camera() -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "look_sensitivity", 1.75)
	config.set_value("controls", "invert_y", true)
	config.set_value("input", "mouse_sensitivity", NAN)
	config.set_value("input", "stick_sensitivity", "fast")
	config.set_value("input", "invert_y", "no")
	config.set_value("video", "fov", INF)
	assert_eq(config.save(TEST_PATH), OK)
	var settings := Settings.new()
	assert_true(settings.load())
	assert_eq(settings.mouse_sensitivity, 1.0)
	assert_eq(settings.stick_sensitivity, 1.0)
	assert_false(settings.invert_y)
	assert_eq(settings.fov, 70.0)


func test_nonpositive_legacy_speed_uses_the_original_camera_default() -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "look_sensitivity", -1.0)
	assert_eq(config.save(TEST_PATH), OK)
	_press(&"new_game")
	_check_look(_rig(), 1.0, 1.0, false)


func test_legacy_gain_outside_menu_range_survives_audio_and_one_device_edits() -> void:
	for gain: float in [0.1, 2.5]:
		var config := ConfigFile.new()
		config.set_value("controls", "look_sensitivity", gain)
		config.set_value("controls", "custom_binding", "X")
		assert_eq(config.save(TEST_PATH), OK)
		_press(&"settings")
		_press(&"music_volume")
		_press(&"back")
		_press(&"new_game")
		_check_look(_rig(), gain, gain, false)
		_main.pause()
		_press(&"settings")
		_press(&"mouse_sensitivity")
		_press(&"back")
		_press(&"resume")
		var changed: float = _rig().look_sensitivity
		assert_true(changed >= 0.25 and changed <= 2.0)
		_check_look(_rig(), changed, gain, false)
		var saved := ConfigFile.new()
		assert_eq(saved.load(TEST_PATH), OK)
		assert_eq(saved.get_value("controls", "custom_binding"), "X")
		_main.quit_to_title()


func test_a_bad_tail_does_not_permanently_lock_settings_or_tutorial() -> void:
	var raw := "[controls]\ncustom_binding=42\n[video]\nfov=85.0\n[broken\n"
	var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	file.store_string(raw)
	file.close()
	_press(&"settings")
	_press(&"invert_y")
	_press(&"back")
	var saved := ConfigFile.new()
	# ConfigFile reports the bad line on menu load and again on the repair read.
	for _read in 2:
		assert_engine_error("ConfigFile parse error at " + TEST_PATH)
	var result := saved.load(TEST_PATH)
	assert_eq(result, OK, "the menu repaired the broken file")
	if result != OK:
		return
	assert_eq(saved.get_value("controls", "custom_binding", -1), 42)
	assert_eq(FileAccess.get_file_as_string(TEST_PATH + ".corrupt"), raw)
	_press(&"new_game")
	assert_true(_rig().invert_y)
	assert_eq(_rig().camera.fov, 85.0)
	# A second damaged file can be repaired directly on tutorial dismissal.
	# Its backup must not replace the original, even on the same session.
	var second := FileAccess.get_file_as_string(TEST_PATH) + "\n[another_bad_tail\n"
	file = FileAccess.open(TEST_PATH, FileAccess.WRITE)
	file.store_string(second)
	file.close()
	var card := ControlsCard.new()
	add_child(card)
	card.dismiss()
	for _read in 2:
		assert_engine_error("ConfigFile parse error at " + TEST_PATH)
	assert_eq(FileAccess.get_file_as_string(TEST_PATH + ".corrupt"), raw)
	assert_eq(FileAccess.get_file_as_string(TEST_PATH + ".corrupt.1"), second)
	var settings := Settings.new()
	assert_true(settings.load())
	assert_true(settings.seen_tutorial)
	assert_true(settings.invert_y)


func test_rejected_save_does_not_signal_success_or_change_the_camera() -> void:
	_press(&"new_game")
	_main.pause()
	_press(&"settings")
	var menu := _main.current_menu() as MenuScreen
	var original := menu.option_labels()
	# Force an actual write failure. Missing parent path is never created by Settings.
	Settings.configure_for_tests(TEST_PATH.path_join("unwritable.cfg"))
	watch_signals(menu)
	watch_signals(EventBus)
	_press(&"fov")
	assert_signal_not_emitted(menu, "menu_action")
	assert_signal_not_emitted(EventBus, "ui_sound")
	assert_eq(menu.option_labels(), original)
	assert_eq(_rig().camera.fov, 70.0)
	var heading := menu.get_node(^"Centre/Title") as Label
	assert_true(heading.text.contains("NOT SAVED"))
	Settings.configure_for_tests(TEST_PATH)
	_press(&"fov")
	assert_eq(heading.text, "SETTINGS")
	assert_eq(_rig().camera.fov, 75.0, "one step on retry, not two")


func test_wrong_typed_non_camera_preferences_do_not_abort_restoration() -> void:
	var cfg := ConfigFile.new()
	for key: String in ["master_volume", "music_volume", "sfx_volume"]:
		cfg.set_value("audio", key, [1.0])
	cfg.set_value("video", "quality_tier", [2])
	cfg.set_value("video", "fov", 85.0)
	cfg.set_value("tutorial", "seen_tutorial", [false])
	assert_eq(cfg.save(TEST_PATH), OK)
	var loaded := Settings.new()
	assert_true(loaded.load())
	assert_eq(loaded.master_volume, 1.0)
	assert_eq(loaded.music_volume, 0.8)
	assert_eq(loaded.sfx_volume, 0.9)
	assert_eq(loaded.quality_tier, Settings.DEFAULT_TIER)
	assert_false(loaded.seen_tutorial)
	assert_eq(loaded.fov, 85.0)


func test_truncated_containers_retain_the_readable_settings_and_raw_file() -> void:
	for tail: String in ["[1, 2", '{"name":4']:
		var raw := "[controls]\ncustom_binding=42\n[video]\nfov=85.0\ntail=" + tail
		var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
		file.store_string(raw)
		file.close()
		var loaded := Settings.new()
		assert_true(loaded.load(), tail)
		assert_eq(loaded.fov, 85.0)
		loaded.seen_tutorial = true
		var saved := loaded.save()
		for _read in 2:
			assert_engine_error("ConfigFile parse error at " + TEST_PATH)
		assert_true(saved, tail)
		if not saved:
			continue
		var repaired := ConfigFile.new()
		assert_eq(repaired.load(TEST_PATH), OK)
		assert_eq(repaired.get_value("controls", "custom_binding", -1), 42)
		assert_eq(repaired.get_value("video", "fov", 0.0), 85.0)
		assert_true(repaired.get_value("tutorial", "seen_tutorial", false))
		var suffix := ".corrupt" if tail.begins_with("[") else ".corrupt.1"
		assert_eq(FileAccess.get_file_as_string(TEST_PATH + suffix), raw)


func test_partial_write_preserves_profile_and_permits_a_clean_retry() -> void:
	for backup: bool in [false, true]:
		var raw := "[controls]\ncustom_binding=42\n[video]\nfov=85.0\n"
		if backup:
			raw += "[broken"
		var file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
		file.store_string(raw)
		file.close()
		var loaded := ShortWriteSettings.new()
		loaded.truncate_backup = backup
		assert_true(loaded.load())
		loaded.invert_y = true
		assert_false(loaded.save())
		assert_eq(FileAccess.get_file_as_string(TEST_PATH), raw)
		assert_false(FileAccess.file_exists(TEST_PATH + ".corrupt"))
		for sibling: String in DirAccess.get_files_at(TEST_PATH.get_base_dir()):
			assert_false(sibling.begins_with(TEST_PATH.get_file() + ".writing."))
		var retry := Settings.new()
		assert_true(retry.load())
		assert_false(retry.invert_y)
		retry.invert_y = true
		assert_true(retry.save())
		if backup:
			for _read in 4:
				assert_engine_error("ConfigFile parse error at " + TEST_PATH)
			assert_eq(FileAccess.get_file_as_string(TEST_PATH + ".corrupt"), raw)
		var saved := ConfigFile.new()
		assert_eq(saved.load(TEST_PATH), OK)
		assert_eq(saved.get_value("controls", "custom_binding", -1), 42)
		assert_true(saved.get_value("input", "invert_y", false))
		assert_eq(saved.get_value("video", "fov", 0.0), 85.0)
