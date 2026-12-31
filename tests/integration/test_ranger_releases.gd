extends GutTest
## Regression against the shipped skinned ranger, not just clip names or body travel.

var _player: Player
var _rig: Skeleton3D
var _fired: Array[float] = []


func before_each() -> void:
	add_child_autofree(PlayerWorld.make_floor())
	_player = PlayerWorld.make_player()
	add_child_autofree(_player)
	_rig = _player.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_fired.clear()
	_player.bow.fired.connect(_on_fired)
	await wait_physics_frames(3)


func _on_fired(_arrow: Arrow, ratio: float) -> void:
	_fired.append(ratio)


func after_each() -> void:
	PlayerWorld.release_all_actions()
	Input.action_release(&"fire")


func _joint(bone: StringName) -> Vector3:
	var local: Vector3 = _rig.get_bone_global_pose(_rig.find_bone(bone)).origin
	return _player.to_local(_rig.to_global(local))


func _ticks(count: int) -> void:
	for tick: int in count:
		await get_tree().physics_frame


func _tip(sword: Node3D) -> Vector3:
	return _player.to_local(sword.to_global(Vector3(0, 0, 0.77)))


func test_tapped_partial_and_held_heavy_continue_from_actual_guard() -> void:
	var sword := _player.model.find_child("Sword", true, false) as Node3D
	var heavy := _player.moveset.heavy
	var box := AABB(heavy.hit_offset - heavy.hit_size * 0.5, heavy.hit_size)
	for ticks: int in [0, 1, 6, 12, 30, 75]:
		_player.stamina.reset()
		Input.action_press(&"attack_heavy")
		await _ticks(2)  # action edge reaches the state machine
		await _ticks(ticks)
		assert_eq(_player.state_machine.current_state_name, &"AttackHeavy")
		assert_false(_player.melee.is_busy())
		var hand := _joint(&"RightHand")
		var tip := _tip(sword)
		Input.action_release(&"attack_heavy")
		var jump := 0.0
		var blade_step := 0.0
		# The mixer can sample the handoff one tick after the runner commits.
		for sample: int in 3:
			await get_tree().physics_frame
			jump = maxf(jump, hand.distance_to(_joint(&"RightHand")))
			blade_step = maxf(blade_step, tip.distance_to(_tip(sword)))
			hand = _joint(&"RightHand")
			tip = _tip(sword)
		assert_eq(_player.melee.current, heavy)
		var ratio := _player.melee.charge_ratio
		assert_almost_eq(ratio, minf(ticks / 60.0, 1.0), 0.001)
		assert_lt(jump, 0.06, "wrist at %.2f charge" % ratio)
		assert_lt(blade_step, 0.16, "blade at %.2f charge" % ratio)
		var hit := false
		for tick: int in 65:
			await get_tree().physics_frame
			if _player.melee.phase == AttackRunner.Phase.ACTIVE:
				hit = hit or (sword.is_visible_in_tree() and box.has_point(_tip(sword)))
		assert_true(hit, "swing still reaches during actual hit window")
		assert_eq(_player.state_machine.current_state_name, &"Idle")


func _grip_error(bow: Node3D) -> float:
	if not bow.is_visible_in_tree():
		return INF
	var palm := _joint(&"LeftHand").lerp(_joint(&"mixamorig_LeftHandMiddle4"), 0.48)
	return palm.distance_to(_player.to_local(bow.global_position))


# Each string segment ends at the drawing palm, not just near the wrist.
# Measure the live, transformed cylinders so a canted bow can't fake contact.
func _strings_in_hand(bow: Node3D) -> int:
	var palm := _joint(&"RightHand").lerp(_joint(&"mixamorig_RightHandMiddle4"), 0.48)
	var touching := 0
	for child: Node in bow.get_children():
		var part := child as MeshInstance3D
		if part == null or not part.is_visible_in_tree() or not part.mesh is CylinderMesh:
			continue
		var cylinder := part.mesh as CylinderMesh
		var end := part.to_global(Vector3.UP * cylinder.height * 0.5)
		if _player.to_local(end).distance_to(palm) < 0.01:
			touching += 1
	return touching


func _shoot(expected_ratio: float) -> void:
	var bow := _player.model.find_child("Bow", true, false) as Node3D
	assert_true(_player.bow.drawing)
	var before := _fired.size()
	var hand := _joint(&"RightHand")
	var grip := _player.to_local(bow.global_position)
	var gap := _grip_error(bow)
	assert_eq(_strings_in_hand(bow), 2, "drawn string meets the right hand")
	var jump := 0.0
	Input.action_press(&"fire")
	for tick: int in 6:
		await get_tree().physics_frame
		jump = maxf(jump, grip.distance_to(_player.to_local(bow.global_position)))
		grip = _player.to_local(bow.global_position)
		jump = maxf(jump, hand.distance_to(_joint(&"RightHand")))
		hand = _joint(&"RightHand")
		gap = maxf(gap, _grip_error(bow))
	Input.action_release(&"fire")
	assert_eq(_strings_in_hand(bow), 0, "string springs free on the shot")
	assert_eq(_fired.size(), before + 1)
	assert_false(_player.bow.drawing)
	assert_lt(gap, 0.005, "visible grip follows the left palm through release")
	if _fired.size() > before:
		var ratio: float = _fired.back()
		assert_almost_eq(ratio, expected_ratio, 0.001)
		assert_lt(jump, 0.06, "wrist and grip step at %.2f draw" % ratio)


func test_quick_partial_and_full_draw_release_without_a_wrist_pop() -> void:
	for ticks: int in [3, 6, 12, 18, 30, 66]:
		Input.action_press(&"aim")
		await _ticks(ticks - 1)  # the fire edge is consumed on the following tick
		await _shoot(minf(ticks / 60.0, 1.0))
		Input.action_release(&"aim")
		await _ticks(25)
		var bow := _player.model.find_child("Bow", true, false) as Node3D
		assert_false(bow.is_visible_in_tree(), "stows after follow-through")


func test_shoot_while_walking_preserves_the_stride() -> void:
	Input.action_press(&"aim")
	Input.action_press(&"move_forward")
	await _ticks(29)
	var origin := _joint(&"LeftFoot")
	await _shoot(0.5)
	assert_gt(origin.distance_to(_joint(&"LeftFoot")), 0.035, "still stepping through the shot")


func _renock() -> void:
	var bow := _player.model.find_child("Bow", true, false) as Node3D
	var previous := _joint(&"RightHand")
	var left := _joint(&"LeftHand")
	var largest := 0.0
	Input.action_release(&"aim")
	for tick: int in 5:
		if tick == 2:
			assert_true(_player.state_machine.current_state_name in [&"Idle", &"Mounted"])
			Input.action_press(&"aim")
		await get_tree().physics_frame
		largest = maxf(largest, previous.distance_to(_joint(&"RightHand")))
		largest = maxf(largest, left.distance_to(_joint(&"LeftHand")))
		previous = _joint(&"RightHand")
		left = _joint(&"LeftHand")
	assert_lt(largest, 0.06, "don't snap to idle and back mid-release")
	assert_true(_player.state_machine.current_state_name in [&"Aim", &"MountedAim"])
	assert_false(_player.bow.drawing, "re-entry before nock ends")
	var held := _joint(&"RightHand")
	var drift := 0.0
	var gap := 0.0
	for tick: int in 25:
		await get_tree().physics_frame
		drift = maxf(drift, held.distance_to(_joint(&"RightHand")))
		gap = maxf(gap, _grip_error(bow))
		if _player.bow.drawing:
			break
	assert_true(_player.bow.drawing)
	assert_lt(drift, 0.025, "wait at the nock until the bow can draw")
	assert_lt(gap, 0.005, "visible and held while nocking")
	await _ticks(2)
	assert_lt(held.distance_to(_joint(&"RightHand")), 0.035, "no skip into mid-draw")
	await _ticks(10)
	assert_gt(held.distance_to(_joint(&"RightHand")), 0.10, "fresh pull after cooldown")


func test_aim_reentry_waits_for_the_real_draw() -> void:
	Input.action_press(&"aim")
	await _ticks(66)
	await _shoot(1.0)
	await _renock()


func test_mounted_archery_keeps_the_rider_seated_and_the_bow_in_hand() -> void:
	var mount := MountWorld.make_cat(Vector3(1.2, 0, 0))
	add_child_autofree(mount)
	await _ticks(4)
	Input.action_press(&"interact")
	await _ticks(2)
	Input.action_release(&"interact")
	await _ticks(40)
	assert_eq(_player.state_machine.current_state_name, &"Mounted")
	var bow := _player.model.find_child("Bow", true, false) as Node3D
	assert_false(bow.is_visible_in_tree())
	var seat: Dictionary = {}
	for bone: StringName in [&"Hips", &"LeftLowerLeg", &"RightLowerLeg", &"LeftFoot", &"RightFoot"]:
		seat[bone] = _joint(bone)
	Input.action_press(&"aim")
	await _ticks(5)
	await _shoot(0.1)
	Input.action_release(&"aim")
	await _ticks(25)
	assert_false(bow.is_visible_in_tree(), "back to riding after the shot")
	var rest := _joint(&"RightHand")
	Input.action_press(&"aim")
	await _ticks(8)
	var early := _joint(&"RightHand")
	await _ticks(58)
	assert_eq(_player.state_machine.current_state_name, &"MountedAim")
	var drawn := _joint(&"RightHand")
	assert_gt(drawn.distance_to(rest), 0.15)
	assert_gt(drawn.distance_to(early), 0.12, "draws back in saddle")
	assert_gt(drawn.z - _joint(&"LeftHand").z, 0.25)
	for bone: StringName in seat:
		assert_lt(_joint(bone).distance_to(seat[bone]), 0.005, "seated at draw: %s" % bone)
	await _shoot(1.0)
	await _ticks(3)
	assert_gt(drawn.distance_to(_joint(&"RightHand")), 0.08, "release in saddle")
	for bone: StringName in seat:
		assert_lt(_joint(bone).distance_to(seat[bone]), 0.005, "seated at loose: %s" % bone)
	await _renock()
	Input.action_release(&"aim")
	await _ticks(3)
	assert_eq(_player.state_machine.current_state_name, &"Mounted")
	assert_false(bow.is_visible_in_tree())
