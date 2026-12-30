extends GutTest
## Drive the shipping physical bindings, not Input.action_press: a trackpad lacks MMB.

const BOSS := preload("res://actors/bosses/orc_brute/grukk.tscn")
const MOB := preload("res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn")
const HUD := preload("res://ui/hud/hud.tscn")
const PANEL := preload("res://ui/hud/prompt_panel.tscn")

var _player: Player
var _arena: Node3D


func before_each() -> void:
	GameState.clear()
	_arena = Node3D.new()
	add_child_autofree(_arena)
	_arena.add_child(PlayerWorld.make_floor())
	_player = PlayerWorld.make_player()
	_arena.add_child(_player)
	await wait_physics_frames(3)


func after_each() -> void:
	PlayerWorld.release_all_actions()
	Input.action_release(&"fire")
	EventBus.lock_on_changed.emit(null)
	GameState.clear()


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await wait_physics_frames(2)


func _tap(code: Key) -> void:
	await _key(code, true)
	await _key(code, false)


func test_f_toggles_and_z_x_switch_between_real_actors() -> void:
	var mob := MOB.instantiate() as MobBase
	var boss := BOSS.instantiate() as Grukk
	mob.position = Vector3(1, 0, -5)
	boss.position = Vector3(-3, 0, -8)
	_arena.add_child(mob)
	_arena.add_child(boss)
	var camera := PlayerWorld.CAMERA_SCENE.instantiate() as ThirdPersonCamera
	_arena.add_child(camera)
	camera.set_target(_player)
	_player.camera = camera
	await wait_physics_frames(3)
	await _tap(KEY_F)
	assert_eq(_player.lock_selector.current_target, mob)
	assert_eq(camera.lock_target, mob)
	await _tap(KEY_Z)
	assert_eq(camera.lock_target, boss)
	assert_true(boss.lock_target.is_locked)
	assert_false(mob.lock_target.is_locked)
	await _tap(KEY_X)
	assert_eq(camera.lock_target, mob)
	await _tap(KEY_F)
	assert_null(camera.lock_target)
	await _tap(KEY_F)
	assert_true(mob.lock_target.is_locked)
	var hit := DamageInfo.new()
	hit.amount = 1000.0
	mob.get_node("HurtboxBody").receive_damage(hit)
	await wait_physics_frames(2)
	assert_null(camera.lock_target)
	assert_false(mob.lock_target.is_locked)
	await _tap(KEY_F)
	assert_eq(camera.lock_target, boss)


func test_diamond_projects_to_chest_and_vanishes_when_actor_leaves_tree() -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(0, 1, 2)
	_arena.add_child(camera)
	camera.current = true
	var hud := HUD.instantiate() as Hud
	_arena.add_child(hud)
	var dummy := PlayerWorld.make_dummy(Vector3(0, 0, -6))
	_arena.add_child(dummy)
	var point := dummy.get_child(0) as LockOnTarget
	point.position.y = 1.5
	await wait_physics_frames(2)
	_player.lock_selector.toggle()
	hud.project_lock_on(camera)
	var marker := hud.lock_on_root()
	assert_true(marker.visible)
	assert_almost_eq(marker.position, camera.unproject_position(point.global_position), Vector2.ONE)
	watch_signals(EventBus)
	_arena.remove_child(dummy)
	await wait_physics_frames(2)
	assert_signal_emit_count(EventBus, "lock_on_changed", 1)
	assert_false(marker.visible, "No stale marker after unloading the locked actor")
	assert_null(_player.lock_selector.current_target)
	dummy.free()


func test_failed_lock_explains_what_to_do_and_target_prompt_beats_distant_whistle() -> void:
	var panel := PANEL.instantiate() as PromptPanel
	_arena.add_child(panel)
	EventBus.mount_prompt_changed.emit(true, false)
	await _tap(KEY_F)
	assert_string_contains(panel.current_prompt(), "closer")
	var dummy := PlayerWorld.make_dummy(Vector3(0, 0, 5))
	_arena.add_child(dummy)
	await _tap(KEY_F)
	assert_string_contains(panel.current_prompt(), "Face")
	dummy.position.z = -5
	var wall := PlayerWorld.make_box(Vector3(4, 5, 0.5), Vector3(0, 2, -2))
	_arena.add_child(wall)
	await wait_physics_frames(2)
	await _tap(KEY_F)
	assert_string_contains(panel.current_prompt(), "view")
	wall.queue_free()
	await wait_physics_frames(3)
	assert_eq(panel.current_prompt(), PromptPanel.LOCK)
	assert_string_contains(panel.displayed_text(), "F")
	await _tap(KEY_F)
	assert_eq(_player.lock_selector.current_target, dummy)
	assert_ne(panel.current_prompt(), PromptPanel.LOCK)
	EventBus.player_died.emit()
	assert_null(_player.lock_selector.current_target)
	assert_false(panel.visible)


func test_keyboard_light_attack_starts_without_a_mouse_and_can_fire_while_aiming() -> void:
	await _key(KEY_J, true)
	assert_eq(_player.state_machine.current_state_name, &"AttackLight")
	assert_true(Input.is_action_pressed(&"fire"))
	await _key(KEY_J, false)
	assert_false(Input.is_action_pressed(&"fire"))


func test_keyboard_heavy_charges_then_swings_on_release_without_a_mouse() -> void:
	await _key(KEY_K, true)
	assert_eq(_player.state_machine.current_state_name, &"AttackHeavy")
	await wait_physics_frames(8)
	assert_false(_player.melee.is_busy(), "holding K only charges")
	await _key(KEY_K, false)
	assert_true(_player.melee.is_busy(), "release starts the swing")
	assert_eq(_player.melee.current, _player.moveset.heavy)
	await wait_physics_frames(100)
	assert_false(_player.melee.is_busy())
	assert_eq(_player.state_machine.current_state_name, &"Idle")


func test_aim_uses_the_same_key_to_fire_a_real_arrow_instead_of_a_sword_strike() -> void:
	var fired: Array[Arrow] = []
	_player.bow.fired.connect(func(arrow: Arrow, _ratio: float) -> void: fired.append(arrow))
	await _key(KEY_Q, true)
	assert_eq(_player.state_machine.current_state_name, &"Aim")
	assert_true(_player.bow.drawing)
	await _key(KEY_J, true)
	assert_false(_player.bow.drawing)
	assert_eq(fired.size(), 1, "J looses one arrow")
	if not fired.is_empty():
		assert_eq(fired[0].mode, Arrow.Mode.FLYING)
		assert_gt(fired[0].velocity.length(), 0.0)
	assert_false(_player.melee.is_busy())
	assert_eq(_player.state_machine.current_state_name, &"Aim")
	await _key(KEY_J, false)
	await _key(KEY_Q, false)


func test_controller_and_middle_click_remain_bound() -> void:
	var middle := InputEventMouseButton.new()
	middle.button_index = MOUSE_BUTTON_MIDDLE
	var bumper := InputEventJoypadButton.new()
	bumper.button_index = JOY_BUTTON_RIGHT_SHOULDER
	assert_true(InputMap.event_is_action(middle, &"lock_on"))
	assert_true(InputMap.event_is_action(bumper, &"lock_on"))
	for command: StringName in [
		&"lock_on",
		&"attack_light",
		&"attack_heavy",
		&"fire",
		&"lock_switch_left",
		&"lock_switch_right"
	]:
		var kinds: Array[String] = []
		for event in InputMap.action_get_events(command):
			kinds.append(event.get_class())
		assert_has(kinds, "InputEventKey")
		assert_has(kinds, "InputEventMouseButton")
		assert_true(kinds.has("InputEventJoypadButton") or kinds.has("InputEventJoypadMotion"))
