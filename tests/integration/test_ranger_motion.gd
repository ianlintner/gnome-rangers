extends GutTest
## Regression against the shipped skinned ranger, not just clip names or body travel.

var _player: Player
var _rig: Skeleton3D


func before_each() -> void:
	add_child_autofree(PlayerWorld.make_floor())
	_player = PlayerWorld.make_player()
	add_child_autofree(_player)
	_rig = _player.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	await wait_physics_frames(3)


func after_each() -> void:
	PlayerWorld.release_all_actions()
	Input.action_release(&"fire")


func _joint(bone: StringName) -> Vector3:
	var local: Vector3 = _rig.get_bone_global_pose(_rig.find_bone(bone)).origin
	return _player.to_local(_rig.to_global(local))


func test_each_gait_plants_and_swaps_the_leading_boot() -> void:
	for gait: StringName in [&"walk", &"run", &"sprint"]:
		Input.action_press(&"move_forward", 0.6 if gait == &"walk" else 1.0)
		if gait == &"sprint":
			Input.action_press(&"sprint")
		await wait_physics_frames(12)
		var lead: Array[float] = []
		var left_height: Array[float] = []
		var right_height: Array[float] = []
		for tick: int in 48:
			await get_tree().physics_frame
			var left: Vector3 = _joint(&"LeftFoot")
			var right: Vector3 = _joint(&"RightFoot")
			lead.append(left.z - right.z)
			left_height.append(left.y)
			right_height.append(right.y)
		assert_gt(lead.max(), 0.20, "%s right boot forward" % gait)
		assert_lt(lead.min(), -0.20, "%s left boot forward" % gait)
		for heights: Array[float] in [left_height, right_height]:
			assert_gt(heights.max() - heights.min(), 0.045, "%s lifts each boot" % gait)
			assert_gt(heights.min(), 0.025, "%s ankles above ground" % gait)
			assert_lt(heights.min(), 0.13, "%s reaches the ground" % gait)
	PlayerWorld.release_all_actions()
	await wait_physics_frames(15)
	var still := _joint(&"LeftFoot")
	await wait_physics_frames(10)
	assert_lt(still.distance_to(_joint(&"LeftFoot")), 0.03, "settled after stopping")


func test_sword_reaches_forward_during_each_actual_hit_window() -> void:
	var sword := _player.model.find_child("Sword", true, false) as Node3D
	assert_not_null(sword)
	if sword == null:
		return
	var attacks: Array[AttackData] = _player.moveset.light_chain.duplicate()
	attacks.append(_player.moveset.heavy)
	for attack: AttackData in attacks:
		var runner: AttackRunner = _player.melee
		assert_true(runner.start(attack, _player))
		var start: Vector3 = _joint(&"RightHand")
		var swing: float = 0.0
		var reach: float = 0.0
		var crosses_hitbox: bool = false
		var max_grip_gap: float = 0.0
		var hitbox := AABB(attack.hit_offset - attack.hit_size * 0.5, attack.hit_size)
		var active_start: Vector3
		var active_frames: int = 0
		for tick: int in ceili(attack.total_duration() * 60.0) + 2:
			await get_tree().physics_frame
			if runner.phase == AttackRunner.Phase.ACTIVE:
				var hand: Vector3 = _joint(&"RightHand")
				if active_frames == 0:
					active_start = hand
				active_frames += 1
				swing = maxf(swing, hand.distance_to(active_start))
				reach = maxf(reach, -hand.z)
				var grip := _player.to_local(sword.global_position)
				max_grip_gap = maxf(max_grip_gap, grip.distance_to(hand))
				var tip := _player.to_local(sword.to_global(Vector3(0, 0, 0.77)))
				if sword.is_visible_in_tree() and hitbox.has_point(tip):
					crosses_hitbox = true
		assert_true(crosses_hitbox, "%s visible blade enters hitbox" % attack.animation_name)
		assert_lt(max_grip_gap, 0.14, "hilt within the hand")
		assert_gt(swing, 0.15, "%s moves through active frames" % attack.animation_name)
		assert_gt(reach, 0.25, "%s strikes in front" % attack.animation_name)
		assert_lt(start.distance_to(_joint(&"RightHand")), 0.13, "returns to guard")


func test_bow_draw_release_and_renock_while_aim_stays_held() -> void:
	Input.action_press(&"aim")
	await wait_physics_frames(10)
	var early: Vector3 = _joint(&"RightHand")
	await wait_physics_frames(55)
	var drawn: Vector3 = _joint(&"RightHand")
	assert_gt(drawn.distance_to(early), 0.12, "pulls string back")
	assert_gt(drawn.z - _joint(&"LeftHand").z, 0.25, "bow held out front")
	Input.action_press(&"fire")
	await wait_physics_frames(5)
	Input.action_release(&"fire")
	assert_false(_player.bow.drawing)
	assert_gt(drawn.distance_to(_joint(&"RightHand")), 0.08, "release follows actual shot")
	await wait_physics_frames(25)
	assert_true(_player.bow.drawing)
	assert_gt(drawn.distance_to(_joint(&"RightHand")), 0.12, "renocked")


# Use the imported skin's actual weights and inverse bind matrices on two sole
# vertices. A rotating but unbound leg, or resetting the poses via an alias in
# AnimationTree, must not count as a stride.
func test_weighted_boot_vertices_move_with_the_live_tree() -> void:
	var model := _rig.get_node("Mesh_0") as MeshInstance3D
	assert_eq(model.get_node(model.skeleton), _rig)
	var skin: Skin = model.skin
	var arrays := model.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var count: int = joints.size() / vertices.size()
	var soles: Dictionary = {}
	for i: int in vertices.size():
		if vertices[i].y > 0.02:
			continue
		for j: int in count:
			var index: int = i * count + j
			var bone := skin.get_bind_name(joints[index])
			if weights[index] > 0.5 and bone in [&"LeftFoot", &"RightFoot"]:
				soles[bone] = i
		if soles.size() == 2:
			break
	assert_eq(soles.size(), 2, "each boot should have a skinned sole")
	Input.action_press(&"move_forward")
	await wait_physics_frames(10)
	for id: int in soles.values():
		var stride: Array[float] = []
		var lift: Array[float] = []
		for frame: int in 32:
			await get_tree().physics_frame
			var point := Vector3.ZERO
			for j: int in count:
				var bind: int = joints[id * count + j]
				var bone := _rig.find_bone(skin.get_bind_name(bind))
				var transform := _rig.get_bone_global_pose(bone) * skin.get_bind_pose(bind)
				point += transform * vertices[id] * weights[id * count + j]
			stride.append(point.z)
			lift.append(point.y)
		assert_gt(stride.max() - stride.min(), 0.20, "visible fore/aft travel")
		assert_gt(lift.max() - lift.min(), 0.08, "visible clearance")


func test_dodge_rolls_in_place_relative_to_the_moving_body() -> void:
	Input.action_press(&"move_forward")
	await wait_physics_frames(8)
	Input.action_press(&"dodge")
	await wait_physics_frames(2)
	PlayerWorld.release_all_actions()
	var head_y: Array[float] = []
	var travel: float = 0
	for tick: int in 36:
		await get_tree().physics_frame
		head_y.append(_joint(&"Head").y)
		travel = maxf(travel, absf(_joint(&"Hips").z))
	assert_lt(head_y.min(), 0.30, "tucks under and rolls")
	assert_gt(head_y.back(), 0.60, "back upright by recovery")
	assert_lt(travel, 0.20, "no double travel on top of CharacterBody")


func test_charge_holds_the_windup_and_dodge_puts_away_the_blade() -> void:
	var wrist := _joint(&"RightHand")
	Input.action_press(&"attack_heavy")
	await wait_physics_frames(26)
	assert_false(_player.melee.is_busy(), "a charge does not attack early")
	assert_gt(wrist.distance_to(_joint(&"RightHand")), 0.15, "winds up before release")
	var sword := _player.model.find_child("Sword", true, false) as Node3D
	assert_not_null(sword)
	if sword == null:
		return
	assert_true(sword.is_visible_in_tree())
	Input.action_press(&"dodge")
	await wait_physics_frames(3)
	assert_eq(_player.state_machine.current_state_name, &"Dodge")
	assert_false(sword.is_visible_in_tree())


func _pelvis() -> Vector3:
	return _player.to_global(_joint(&"Hips"))


func _saddle_steps() -> float:
	var previous := _pelvis()
	var largest := 0.0
	Input.action_press(&"interact")
	for frame: int in 34:
		await get_tree().physics_frame
		if frame == 2:
			Input.action_release(&"interact")
		var current := _pelvis()
		largest = maxf(largest, current.distance_to(previous))
		previous = current
	return largest


func test_mount_and_dismount_move_the_visible_rider_instead_of_teleporting() -> void:
	var mount := MountWorld.make_cat(Vector3(1.2, 0.0, 0.0))
	add_child_autofree(mount)
	await wait_physics_frames(4)
	var rest := _pelvis()
	var climb: float = await _saddle_steps()
	assert_eq(_player.state_machine.current_state_name, &"Mounted")
	assert_gt(_pelvis().y, rest.y + 0.5, "boots clear the saddle")
	var descent: float = await _saddle_steps()
	assert_eq(_player.state_machine.current_state_name, &"Idle")
	assert_almost_eq(_pelvis().y, rest.y, 0.07, "returns to the standing pose")
	assert_lt(climb, 0.32, "no instant model lift")
	assert_lt(descent, 0.32, "no instantaneous seat-to-ground snap")


func test_losing_the_mount_mid_climb_clears_visual_translation() -> void:
	var mount := MountWorld.make_cat(Vector3(1.2, 0.0, 0.0))
	add_child_autofree(mount)
	await wait_physics_frames(4)
	var skin := _player.model.get_node(^"GnomeRanger") as Node3D
	var rest := skin.position
	assert_true(mount.attach_rider(_player))
	await wait_physics_frames(5)
	assert_ne(skin.position, rest)
	mount.eject_rider(Vector3.FORWARD)
	await get_tree().physics_frame
	assert_null(_player.mount)
	assert_eq(skin.position, rest)
	assert_eq(_player.state_machine.current_state_name, &"KnockedOff")


func test_dismount_eases_both_boots_from_a_still_saddle() -> void:
	await _dismount_boot_steps(&"Mounted")


func test_dismount_eases_both_boots_from_a_gallop() -> void:
	await _dismount_boot_steps(&"MountedSprint")


func test_dismount_eases_both_boots_from_mounted_archery() -> void:
	await _dismount_boot_steps(&"MountedAim")


func _boots_relative_to_hips() -> Array[Vector3]:
	var hip := _joint(&"Hips")
	return [_joint(&"LeftFoot") - hip, _joint(&"RightFoot") - hip]


func _dismount_boot_steps(from: StringName) -> void:
	var mount := MountWorld.make_cat(Vector3(1.2, 0.0, 0.0))
	add_child_autofree(mount)
	await wait_physics_frames(4)
	var rest := _boots_relative_to_hips()
	await _saddle_steps()
	if from == &"MountedSprint":
		Input.action_press(&"move_forward")
		Input.action_press(&"sprint")
	if from == &"MountedAim":
		Input.action_press(&"aim")
	await wait_physics_frames(10)
	assert_eq(_player.state_machine.current_state_name, from)
	var seated := _boots_relative_to_hips()
	var previous := seated
	var peak := Vector2.ZERO
	var descent := 0
	var start := _pelvis()
	Input.action_press(&"interact")
	for tick: int in 24:
		await get_tree().physics_frame
		if tick == 2:
			Input.action_release(&"interact")
			Input.action_release(&"sprint")
			Input.action_release(&"move_forward")
			Input.action_release(&"aim")
		if _player.state_machine.current_state_name == &"Dismounting":
			descent += 1
		var now := _boots_relative_to_hips()
		if from == &"Mounted" and descent in [1, 2]:
			assert_lt(_pelvis().distance_to(start), 0.05, "hips still at saddle on handoff")
		for foot: int in 2:
			peak[foot] = maxf(peak[foot], previous[foot].distance_to(now[foot]))
		previous = now
	print("dismount ", from, " peak boot steps (m) ", peak, " frames ", descent)
	assert_gt(descent, 8, "observed the descent, not a refused exit")
	assert_null(_player.mount)
	assert_eq(_player.state_machine.current_state_name, &"Idle")
	for foot: int in 2:
		assert_gt(seated[foot].distance_to(rest[foot]), 0.15, "began with folded legs")
		assert_lt(peak[foot], 0.055, "boot unfolds with the rider, not in one tick")
		assert_lt(previous[foot].distance_to(rest[foot]), 0.04, "boot returns to standing")
