extends GutTest
## Measure boots in world space through a real strafe, obstruction and attack.

const SKIRMISHER := preload("res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn")
const SPEAR := preload("res://actors/enemies/goblin_spear/goblin_spear.tscn")

var _arena: Node3D


func before_each() -> void:
	GameState.clear()
	_arena = Node3D.new()
	add_child_autofree(_arena)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	_arena.add_child(floor_body)


func after_each() -> void:
	GameState.clear()


func _bone(skin: Skeleton3D, suffix: String) -> int:
	for i: int in skin.get_bone_count():
		if String(skin.get_bone_name(i)).ends_with(suffix):
			return i
	fail_test("Missing bone: " + suffix)
	return -1


func _point(mob: MobBase, skin: Skeleton3D, suffix: String) -> Vector3:
	var local := skin.get_bone_global_pose(_bone(skin, suffix)).origin
	return mob.to_local(skin.to_global(local))


func _check_strafe(scene: PackedScene) -> void:
	var mob := scene.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	# No attacks: measure pure strafe locomotion.
	mob.attack_gate = func() -> bool: return false
	var target := Node3D.new()
	_arena.add_child(target)
	target.position = mob.global_position + Vector3(0, 0, -1.5)
	await wait_physics_frames(3)
	mob.engage(target)
	await wait_physics_frames(12)
	mob.state_machine.transition_to(&"Strafe")
	await wait_physics_frames(4)
	var travel := 0.0
	var slip := 0.0
	var contacts := 0
	var previous := {}
	var low_prev := [false, false]
	var sides := ["LeftToes", "RightToes"]
	var before := Vector2(mob.global_position.x, mob.global_position.z)
	var grounded := Vector2.ZERO
	var lifted := Vector2.ZERO
	var high := Vector2.ZERO
	var low := Vector2(INF, INF)
	var face := 1.0
	var support := 0.0
	var reversals := 0
	var heading := 0.0
	var max_jump := 0.0
	for step in range(420):
		await get_tree().physics_frame
		var pos := Vector2(mob.global_position.x, mob.global_position.z)
		var step_len := pos.distance_to(before)
		before = pos
		travel += step_len
		face = minf(face, skin.global_basis.z.normalized().dot(-mob.global_basis.z))
		var lateral := (mob.global_basis.inverse() * mob.get_position_delta()).x
		if absf(lateral) > 0.005:
			if lateral * heading < 0.0:
				reversals += 1
			heading = lateral
		for side in range(2):
			var toe := _point(mob, skin, sides[side])
			var world := Vector2(mob.to_global(toe).x, mob.to_global(toe).z)
			var is_low := toe.y <= 0.06
			high[side] = maxf(high[side], toe.y)
			low[side] = minf(low[side], toe.y)
			if previous.has(side):
				max_jump = maxf(max_jump, world.distance_to(previous[side]))
			if toe.y >= 0.10:
				lifted[side] += step_len
			if is_low and low_prev[side] and step_len > 0.002 and previous.has(side):
				slip += world.distance_to(previous[side])
				support += step_len
				grounded[side] += step_len
			low_prev[side] = is_low
			previous[side] = world
			if is_low:
				contacts += 1
	print(
		"sidestep ",
		mob.name,
		" travel ",
		travel,
		" support ",
		support,
		" slide ",
		slip,
		" lift ",
		high,
		" low ",
		low,
		" jump ",
		max_jump
	)
	assert_gt(reversals, 2, "include repeated changes of side")
	assert_gt(face, 0.98, "guard the target; do not turn the body sideways")
	assert_lt(max_jump, 0.22, "no toe teleport on reversal")
	for side in range(2):
		assert_gt(grounded[side], travel * 0.23, "both shoes must bear weight")
		assert_gt(lifted[side], travel * 0.08, "each foot clears the floor")
		assert_gt(low[side], -0.02, "no toe underground")
	assert_lt(slip / maxf(support, 0.001), 0.26, "slip relative to the same planted samples")
	assert_gt(travel, 1.0, "strafe actually moves the capsule sideways")
	assert_gt(contacts, 0, "a toe stays low while strafing")
	assert_lt(
		slip / maxf(travel, 0.001), 0.35, "planted toes do not slide farther than the capsule"
	)
	assert_eq(
		mob.state_machine.current_state_name, &"Strafe", "still strafing at the end of the sample"
	)


func test_skirmisher_plants_feet_while_strafing() -> void:
	await _check_strafe(SKIRMISHER)


func test_spearman_plants_feet_while_strafing() -> void:
	await _check_strafe(SPEAR)


func _check_blocked(scene: PackedScene) -> void:
	var mob := scene.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	mob.attack_gate = func() -> bool: return false
	var target := Node3D.new()
	_arena.add_child(target)
	target.position = mob.global_position + Vector3(0, 0, -15)
	# A wall inside the capsule radius on the approach path.
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 4, 0.5)
	shape.shape = box
	wall.add_child(shape)
	_arena.add_child(wall)
	wall.position = mob.global_position + Vector3(0, 2.0, -0.95)
	mob.engage(target)
	# Approach detours sideways after 0.4 s of stall: legitimate AI. What must
	# not happen is the run cycle continuing while the capsule is pinned.
	var pinned_frames := 0
	var pinned_cycle := 0
	var still := 0
	var requested := false
	var last := [_point(mob, skin, "LeftToes"), _point(mob, skin, "RightToes")]
	for frame in range(160):
		await get_tree().physics_frame
		var motion := mob.get_position_delta()
		var pinned := Vector2(motion.x, motion.z).length() < 0.002 and mob.is_on_wall()
		still = still + 1 if pinned else 0
		if pinned and mob.state_machine.current_state_name == &"Approach":
			requested = requested or Vector2(mob.velocity.x, mob.velocity.z).length() > 0.5
		var toes := [_point(mob, skin, "LeftToes"), _point(mob, skin, "RightToes")]
		# An arriving foot gets the animator's 0.1 s blend into a held stance.
		if still > 6:
			pinned_frames += 1
			for side in range(2):
				if toes[side].distance_to(last[side]) > 0.01:
					pinned_cycle += 1
		last = toes
	print("pinned ", mob.name, " frames ", pinned_frames, " cycle ", pinned_cycle)
	assert_true(requested, "the state still requests approach against the wall")
	assert_gt(pinned_frames, 10, "the capsule actually pins against the wall")
	assert_eq(pinned_cycle, 0, "no foot cycle while the capsule is pinned")


func test_skirmisher_keeps_feet_planted_when_blocked() -> void:
	await _check_blocked(SKIRMISHER)


func test_spearman_keeps_feet_planted_when_blocked() -> void:
	await _check_blocked(SPEAR)


func _check_planted_strike(scene: PackedScene) -> void:
	var mob := scene.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	await wait_physics_frames(4)
	for move in mob.base_moves:
		mob.current_move = move
		mob.state_machine.transition_to(&"Attack")
		var toe0 := [_point(mob, skin, "LeftToes"), _point(mob, skin, "RightToes")]
		var best := [0.0, 0.0]
		for frame in range(180):
			await get_tree().physics_frame
			for s in range(2):
				best[s] = maxf(
					best[s], _point(mob, skin, ["LeftToes", "RightToes"][s]).distance_to(toe0[s])
				)
			if mob.runner.phase == AttackRunner.Phase.IDLE:
				break
		print("stance ", move.id, " drift ", best)
		# At least the stance toe stays put; the other may step through the swing.
		assert_lt(
			minf(best[0], best[1]),
			0.06,
			"%s keeps a stance toe planted on a stationary capsule" % move.id
		)
		await wait_physics_frames(12)


func test_skirmisher_keeps_a_stance_toe_planted_while_striking() -> void:
	await _check_planted_strike(SKIRMISHER)


func test_spearman_keeps_a_stance_toe_planted_while_striking() -> void:
	await _check_planted_strike(SPEAR)


func _strike_after_step(scene: PackedScene, airborne: int, index: int) -> void:
	var mob := scene.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	mob.attack_gate = func() -> bool: return false
	var prey := Node3D.new()
	_arena.add_child(prey)
	prey.position = Vector3(0, 0, -1.5)
	await wait_physics_frames(3)
	mob.engage(prey)
	await wait_physics_frames(12)
	mob.state_machine.transition_to(&"Strafe")
	var toes := ["LeftToes", "RightToes"]
	await wait_physics_frames(10)
	for tick in 60:
		if _point(mob, skin, toes[airborne]).y > 0.12:
			break
		await get_tree().physics_frame
	assert_gt(_point(mob, skin, toes[airborne]).y, 0.12, "start the attack in midstep")
	var leg := 1 - airborne
	var initial := _point(mob, skin, toes[leg])
	var last := [_point(mob, skin, toes[0]), _point(mob, skin, toes[1]), _point(mob, skin, "Hips")]
	mob.current_move = mob.base_moves[index]
	mob.state_machine.transition_to(&"Attack")
	var jump := Vector3.ZERO
	var float_y := 0.0
	var shift := 0.0
	var minimum := INF
	var samples := 0
	for tick in 140:
		await get_tree().physics_frame
		for j in 3:
			var p := _point(mob, skin, "Hips" if j == 2 else toes[j])
			jump[j] = maxf(jump[j], p.distance_to(last[j]))
			last[j] = p
		if mob.runner.is_busy():
			shift = maxf(shift, initial.distance_to(last[leg]))
			if mob.runner.phase == AttackRunner.Phase.ACTIVE:
				float_y = maxf(float_y, minf(last[0].y, last[1].y))
				minimum = minf(minimum, _point(mob, skin, "RightHand").y)
				samples += 1
		elif samples > 0:
			break
	print(
		"handoff ",
		mob.base_moves[index].id,
		" lifted ",
		airborne,
		" jump ",
		jump,
		" float ",
		float_y,
		" shift ",
		shift
	)
	assert_gt(samples, 0, "observe a real hit window")
	assert_gt(minimum, 0.03, "no punching through the ground")
	assert_lt(float_y, 0.06, "a shoe supports the windup through impact")
	assert_lt(shift, 0.075, "keep the actual weight-bearing foot planted, not the raised one")
	assert_lt(jump.z, 0.08, "ease the hip height out of a guard step")
	assert_lt(maxf(jump.x, jump.y), 0.18, "no one-frame snap into or out of an attack")
	_arena.remove_child(mob)
	mob.free()


func test_skirmisher_transfers_weight_into_strike_from_either_foot() -> void:
	for side in 2:
		for move in 3:
			await _strike_after_step(SKIRMISHER, side, move)


func test_spearman_transfers_weight_into_strike_from_either_foot() -> void:
	for side in 2:
		for move in 2:
			await _strike_after_step(SPEAR, side, move)
