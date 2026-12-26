extends GutTest
## Player FSM transitions, driven with scripted input actions on a real floor.

var _player: Player


func before_each() -> void:
	add_child_autofree(PlayerWorld.make_floor())
	_player = PlayerWorld.make_player()
	add_child_autofree(_player)
	await wait_physics_frames(3)


func after_each() -> void:
	PlayerWorld.release_all_actions()


func _state() -> StringName:
	return _player.state_machine.current_state_name


func test_idle_on_the_floor_at_start() -> void:
	assert_eq(_state(), &"Idle")


func test_idle_to_move_to_sprint_to_dodge_to_idle() -> void:
	Input.action_press(&"move_forward")
	await wait_physics_frames(3)
	assert_eq(_state(), &"Move")

	Input.action_press(&"sprint")
	await wait_physics_frames(3)
	assert_eq(_state(), &"Sprint")

	Input.action_press(&"dodge")
	await wait_physics_frames(2)
	Input.action_release(&"dodge")
	assert_eq(_state(), &"Dodge")

	Input.action_release(&"move_forward")
	Input.action_release(&"sprint")
	await wait_seconds(0.9)
	assert_eq(_state(), &"Idle")


func test_dodge_with_no_input_is_a_backstep_away_from_facing() -> void:
	var start: Vector3 = _player.global_position
	Input.action_press(&"dodge")
	await wait_physics_frames(2)
	Input.action_release(&"dodge")
	assert_eq(_state(), &"Dodge")
	await wait_seconds(0.8)
	assert_gt(_player.global_position.z - start.z, 1.0, "backstep moves towards +Z (backwards)")


func test_dodge_spends_stamina() -> void:
	Input.action_press(&"dodge")
	await wait_physics_frames(2)
	Input.action_release(&"dodge")
	assert_almost_eq(_player.stamina.current, 80.0, 1.0)


func test_dodge_refused_without_stamina() -> void:
	_player.stamina.current = 5.0
	Input.action_press(&"dodge")
	await wait_physics_frames(3)
	Input.action_release(&"dodge")
	assert_eq(_state(), &"Idle")


func test_sprint_ends_when_stamina_runs_out() -> void:
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	await wait_physics_frames(3)
	_player.stamina.current = 0.1
	await wait_physics_frames(4)
	assert_ne(_state(), &"Sprint")
	assert_true(_player.stamina.is_winded())


func test_stagger_stub_returns_to_idle() -> void:
	_player.stagger()
	assert_eq(_state(), &"Stagger")
	await wait_seconds(0.7)
	assert_eq(_state(), &"Idle")


func test_falls_when_there_is_no_ground() -> void:
	_player.global_position = Vector3(100, 5, 100)
	await wait_physics_frames(4)
	assert_eq(_state(), &"Fall")


# --- Acorn Flask --------------------------------------------------------------


func _tap(action: StringName) -> void:
	Input.action_press(action)
	await wait_physics_frames(2)
	Input.action_release(action)


func _horizontal_speed(body: CharacterBody3D) -> float:
	return Vector2(body.velocity.x, body.velocity.z).length()


func _hurt() -> void:
	_player.health.take_damage(60.0)


func _mount_cat() -> CatMount:
	var cat: CatMount = MountWorld.make_cat(Vector3(1.2, 0.0, 0.0))
	add_child_autofree(cat)
	await wait_physics_frames(3)
	await _tap(&"interact")
	await wait_seconds(0.8)
	assert_eq(_state(), &"Mounted", "precondition: in the saddle")
	return cat


func test_on_foot_sip_walks_at_55_percent() -> void:
	_hurt()
	Input.action_press(&"move_forward")
	await wait_physics_frames(10)
	await _tap(&"heal")
	await wait_physics_frames(15)
	assert_true(_player.flask.is_sipping())
	assert_almost_eq(_horizontal_speed(_player), _player.stats.move_speed * 0.55, 0.05)


func test_sip_refuses_dodge_attack_aim_and_sprint() -> void:
	_hurt()
	await _tap(&"heal")
	for action: StringName in [&"dodge", &"attack_light", &"attack_heavy", &"aim"]:
		await _tap(action)
		assert_eq(_state(), &"Idle", "%s refused while sipping" % action)
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	await wait_physics_frames(3)
	assert_eq(_state(), &"Move", "sprint refused while sipping")
	assert_true(_player.flask.is_sipping())


func test_heal_is_refused_while_sprinting_dodging_and_attacking() -> void:
	_hurt()
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	await wait_physics_frames(3)
	await _tap(&"heal")
	assert_false(_player.flask.is_sipping(), "sprint")
	PlayerWorld.release_all_actions()
	await wait_physics_frames(3)
	await _tap(&"dodge")
	await _tap(&"heal")
	assert_false(_player.flask.is_sipping(), "dodge")
	await wait_seconds(0.9)
	await _tap(&"attack_light")
	assert_eq(_state(), &"AttackLight")
	await _tap(&"heal")
	assert_false(_player.flask.is_sipping(), "attack")


func test_heal_is_refused_while_aiming() -> void:
	_hurt()
	Input.action_press(&"aim")
	await wait_physics_frames(3)
	await _tap(&"heal")
	assert_false(_player.flask.is_sipping())


func test_dodge_speed_ignores_the_flask() -> void:
	_hurt()
	_player.flask.try_sip()
	_player.state_machine.transition_to(&"Dodge")
	await wait_physics_frames(5)
	assert_gt(_horizontal_speed(_player), _player.stats.move_speed * 0.55 + 0.5)


func test_a_hit_cancels_the_sip_with_no_heal() -> void:
	_hurt()
	await _tap(&"heal")
	_player.health.take_damage(5.0)
	await wait_seconds(0.7)
	assert_eq(_player.health.current, 35.0)
	assert_eq(_player.flask.charges, 3)
	# A poise break costs no health (Grukk's roar) but must interrupt too.
	await _tap(&"heal")
	assert_true(_player.flask.is_sipping())
	_player.poise.take_poise_damage(_player.poise.max_poise)
	assert_eq(_state(), &"Stagger")
	assert_false(_player.flask.is_sipping())
	await wait_seconds(0.7)
	assert_eq(_player.health.current, 35.0, "no heal while stunned")
	assert_eq(_player.flask.charges, 3)


func test_mounted_trot_sip_walks_at_55_percent() -> void:
	var cat: CatMount = await _mount_cat()
	_hurt()
	Input.action_press(&"move_forward")
	await wait_physics_frames(30)
	await _tap(&"heal")
	await wait_physics_frames(20)
	assert_true(_player.flask.is_sipping())
	assert_almost_eq(_horizontal_speed(cat), cat.stats.walk_speed * 0.55, 0.1)


func test_mounted_sip_refuses_gallop_pounce_aim_and_dismount() -> void:
	var cat: CatMount = await _mount_cat()
	_hurt()
	await _tap(&"heal")
	assert_true(_player.flask.is_sipping())
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	for action: StringName in [&"attack_heavy", &"aim", &"interact"]:
		await _tap(action)
		assert_eq(_state(), &"Mounted", "%s refused while sipping" % action)
		assert_eq(cat.state_machine.current_state_name, &"Ridden")


func test_heal_is_refused_while_galloping() -> void:
	var cat: CatMount = await _mount_cat()
	_hurt()
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	await wait_physics_frames(5)
	assert_eq(cat.state_machine.current_state_name, &"Gallop")
	await _tap(&"heal")
	assert_false(_player.flask.is_sipping())


func test_being_thrown_from_the_cat_cancels_the_sip() -> void:
	await _mount_cat()
	_hurt()
	await _tap(&"heal")
	_player.knock_off(Vector3.BACK)
	assert_false(_player.flask.is_sipping())
