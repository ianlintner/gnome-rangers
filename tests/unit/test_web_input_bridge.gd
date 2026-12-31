extends GutTest
## Mouse capture has one owner (WebInputBridge), losing Pointer Lock only pauses a run that
## is being played, and the page hooks work without telemetry and without script strings.
## Headless has no mouse, so capture is asserted on what the bridge asked for.

const MAIN: PackedScene = preload("res://main.tscn")
const CAMERA: PackedScene = preload("res://camera/third_person_camera.tscn")
const TITLE: PackedScene = preload("res://ui/menus/title.tscn")
const SOURCE_DIRS: Array[String] = [
	"res://actors",
	"res://autoload",
	"res://camera",
	"res://core",
	"res://fx",
	"res://levels",
	"res://tools",
	"res://ui",
]

# The stand-ins carry the page's JavaScript property names.
# gdlint: disable=class-variable-name


class FakeWindow:
	extends RefCounted
	var devicePixelRatio: float = 1.0
	var __grPlaying: Variant = null
	var __grTelemetry: Variant = null
	var __grWarmupDone: Variant = null
	var __grAudioRunning: Variant = null
	var __gr: Variant = null


class FakeTelemetry:
	extends RefCounted
	var state: String = ""
	var act: int = 0
	var px: float = -1.0
	var pz: float = -1.0
	var hp: float = -1.0
	var pointerLocked: bool = true
	var audioRunning: bool = false
	var warmupDone: bool = false


# gdlint: enable=class-variable-name

var _flow: GameFlow = null
var _bridge: WebInputBridge = null
var _window: FakeWindow = null


func before_each() -> void:
	GameState.clear()
	_flow = MAIN.instantiate() as GameFlow
	_flow.show_first_run_tutorial = false
	add_child_autofree(_flow)
	_bridge = _flow.get_node(^"WebInputBridge") as WebInputBridge
	_window = FakeWindow.new()
	_bridge.window = _window
	_bridge.object_factory = func() -> Variant: return FakeTelemetry.new()


func after_each() -> void:
	Input.action_release(&"look_right")
	get_tree().paused = false
	GameState.clear()


## A bare level is enough: these tests are about screens, not the forest.
func _play() -> void:
	_flow.level_scene = null
	_flow.start_new_game()


func _assert_mouse(mode: Input.MouseMode, message: String) -> void:
	assert_eq(_bridge.requested_mouse_mode, mode, message)


func test_playing_flag_follows_every_screen_without_telemetry() -> void:
	_play()
	assert_eq(_window.__grPlaying, true)
	_assert_mouse(Input.MOUSE_MODE_CAPTURED, "new game")
	_flow.pause()
	assert_eq(_window.__grPlaying, false)
	_assert_mouse(Input.MOUSE_MODE_VISIBLE, "pause")
	_flow.resume()
	assert_eq(_window.__grPlaying, true)
	_assert_mouse(Input.MOUSE_MODE_CAPTURED, "resume")
	_flow.quit_to_title()
	assert_eq(_window.__grPlaying, false)
	_assert_mouse(Input.MOUSE_MODE_VISIBLE, "quit to title")
	_bridge.publish()
	assert_null(_window.__gr, "no telemetry unless the page asks for it")


func test_death_and_victory_release_the_mouse() -> void:
	_play()
	_flow.on_player_died()
	_assert_mouse(Input.MOUSE_MODE_VISIBLE, "death")
	assert_eq(_window.__grPlaying, false)
	_play()
	EventBus.boss_defeated.emit(null)
	assert_eq(_flow.state_name(), &"victory")
	_assert_mouse(Input.MOUSE_MODE_VISIBLE, "victory")
	assert_eq(_window.__grPlaying, false)


func test_losing_pointer_lock_pauses_a_run() -> void:
	_play()
	_bridge.on_pointer_lock_change(true)
	assert_eq(_flow.state_name(), &"playing")
	_bridge.on_pointer_lock_change(false)
	assert_eq(_flow.state_name(), &"paused")
	assert_true(get_tree().paused)


func test_an_unlock_report_without_a_held_lock_is_ignored() -> void:
	_play()
	_bridge.on_pointer_lock_change(false)
	assert_eq(_flow.state_name(), &"playing", "nothing was locked yet")
	_bridge.on_pointer_lock_change(true)
	_bridge.on_pointer_lock_change(false)
	_flow.resume()
	_bridge.on_pointer_lock_change(false)
	assert_eq(_flow.state_name(), &"playing", "the lock was not taken back yet")


func test_losing_pointer_lock_elsewhere_changes_nothing() -> void:
	_bridge.on_pointer_lock_change(false)
	assert_eq(_flow.state_name(), &"title")
	_play()
	_flow.pause()
	var menu: Control = _flow.current_menu()
	_bridge.on_pointer_lock_change(false)
	assert_eq(_flow.current_menu(), menu, "the pause menu is not rebuilt")
	_flow.resume()
	_flow.on_player_died()
	_bridge.on_pointer_lock_change(false)
	assert_eq(_flow.state_name(), &"dead")
	_play()
	EventBus.boss_defeated.emit(null)
	_bridge.on_pointer_lock_change(false)
	assert_eq(_flow.state_name(), &"victory")


func test_telemetry_mirrors_the_run_when_asked() -> void:
	_window.__grTelemetry = true
	_window.__grAudioRunning = true
	_play()
	_bridge.publish()
	var seen: FakeTelemetry = _window.__gr
	assert_eq(seen.state, "playing")
	assert_eq(seen.act, 1)
	assert_true(seen.audioRunning)
	assert_true(seen.warmupDone)
	assert_false(seen.pointerLocked, "headless never holds the mouse")
	assert_eq(_window.__grWarmupDone, true)


func test_pause_key_does_not_touch_the_camera_mouse_mode() -> void:
	var camera := CAMERA.instantiate() as ThirdPersonCamera
	add_child_autofree(camera)
	var before: Input.MouseMode = Input.mouse_mode
	var event := InputEventAction.new()
	event.action = &"pause"
	event.pressed = true
	camera._unhandled_input(event)
	assert_eq(Input.mouse_mode, before)
	var source: String = FileAccess.get_file_as_string("res://camera/third_person_camera.gd")
	assert_false(source.contains('&"pause"'), "GameFlow alone handles pause")


func test_stick_look_works_without_a_captured_mouse() -> void:
	var camera := CAMERA.instantiate() as ThirdPersonCamera
	add_child_autofree(camera)
	assert_ne(Input.mouse_mode, Input.MOUSE_MODE_CAPTURED)
	var yaw: float = camera.yaw
	Input.action_press(&"look_right")
	camera._physics_process(0.1)
	assert_ne(camera.yaw, yaw)


func test_malformed_lock_reports_from_the_page_are_ignored() -> void:
	_play()
	for args: Array in [[], [null], [0], ["false"]]:
		_bridge._on_pointer_lock_js(args)
		assert_eq(_flow.state_name(), &"playing", str(args))
	_bridge._on_pointer_lock_js([true])
	_bridge._on_pointer_lock_js([false])
	assert_eq(_flow.state_name(), &"paused")


## Real pad events only, as a controller-only browser player would send them.
func test_a_controller_alone_works_every_menu() -> void:
	_flow.level_scene = null
	var first: Control = get_viewport().gui_get_focus_owner()
	await _press(JOY_BUTTON_DPAD_DOWN)
	assert_ne(get_viewport().gui_get_focus_owner(), first, "d-pad moves down")
	await _press(JOY_BUTTON_DPAD_UP)
	assert_eq(get_viewport().gui_get_focus_owner(), first, "and back up")
	await _press(JOY_BUTTON_A)
	assert_eq(_flow.state_name(), &"playing", "title")
	await _press(JOY_BUTTON_START)
	assert_eq(_flow.state_name(), &"paused")
	await _press(JOY_BUTTON_A)
	assert_eq(_flow.state_name(), &"playing", "resume")
	_flow.on_player_died()
	await _press(JOY_BUTTON_A)
	assert_eq(_flow.state_name(), &"playing", "respawn")


func test_a_menu_confirm_does_not_reach_gameplay() -> void:
	_play()
	_flow.pause()
	await get_tree().physics_frame
	# Press and release in one flush, as a slow browser frame delivers a quick tap.
	for pressed: bool in [true, false]:
		Input.parse_input_event(_pad(JOY_BUTTON_A, pressed))
	Input.flush_buffered_events()
	assert_eq(_flow.state_name(), &"playing")
	await get_tree().physics_frame
	assert_false(InputSwallow.just_pressed(&"interact"))


func _pad(button: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	return event


func _press(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		Input.parse_input_event(_pad(button, pressed))
		Input.flush_buffered_events()
		await wait_physics_frames(2)


func test_web_title_has_no_quit() -> void:
	var menu: MenuScreen = TITLE.instantiate() as MenuScreen
	menu.set(&"web_mode", true)
	add_child_autofree(menu)
	var labels: Array = menu.buttons().map(func(button: Button) -> String: return button.text)
	assert_eq(labels, ["Continue", "New Game", "Settings"])


func test_desktop_title_keeps_quit() -> void:
	var menu: MenuScreen = TITLE.instantiate() as MenuScreen
	add_child_autofree(menu)
	assert_eq(menu.buttons().back().text, "Quit")


func test_no_script_uses_javascript_eval() -> void:
	var paths: Array[String] = ["res://main.gd"]
	for dir: String in SOURCE_DIRS:
		_collect_scripts(dir, paths)
	assert_gt(paths.size(), 20)
	var forbidden: String = "JavaScriptBridge." + "eval"
	for path: String in paths:
		assert_false(FileAccess.get_file_as_string(path).contains(forbidden), path)


func _collect_scripts(dir: String, into: Array[String]) -> void:
	for file: String in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			into.append(dir.path_join(file))
	for child: String in DirAccess.get_directories_at(dir):
		_collect_scripts(dir.path_join(child), into)


func test_browser_density_tracks_logical_ui_size_without_double_scaling() -> void:
	var viewport := get_window()
	var prior := viewport.content_scale_factor
	for density: float in [2.0, 1.5, 0.8, 5.0, 2.0, 1.0]:
		_window.devicePixelRatio = density
		_bridge._process(0.6)
		assert_almost_eq(viewport.content_scale_factor, density, 0.001)
		assert_almost_eq(viewport.get_visible_rect().size.x, float(viewport.size.x) / density, 1.0)
	viewport.content_scale_factor = prior
