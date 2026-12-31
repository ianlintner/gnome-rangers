extends GutTest
## The path to Grukk uses two smaller rigs. Exercise their actual imported skin,
## not an AnimationPlayer name, a state tag or movement of the entire capsule.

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


func _walk(scene: PackedScene) -> void:
	var mob := scene.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var target := Node3D.new()
	_arena.add_child(target)
	target.position = Vector3(0, 0, -15)
	await wait_physics_frames(3)
	mob.engage(target)
	var left_min := INF
	var left_max := -INF
	var right_min := INF
	var right_max := -INF
	var forward := 0.0
	var planted := 0.0
	var contacts := 0
	for step in range(32):
		await wait_physics_frames(2)
		var lf := _point(mob, skin, "LeftFoot")
		var rf := _point(mob, skin, "RightFoot")
		left_min = minf(left_min, lf.z)
		left_max = maxf(left_max, lf.z)
		right_min = minf(right_min, rf.z)
		right_max = maxf(right_max, rf.z)
		forward += _point(mob, skin, "Head").z - _point(mob, skin, "headfront").z
		# A raised foot naturally points behind a runner. Check the planted toe.
		var toe := _point(mob, skin, "LeftToes")
		if toe.y <= 0.075:
			planted += lf.z - toe.z
			contacts += 1
	assert_lt(mob.position.z, -1.0, "real glade approach moved the capsule")
	assert_gt(forward / 32.0, 0.15, "the face leads, not the back of the head")
	assert_gt(contacts, 1, "a foot lands on the path")
	assert_gt(planted / maxf(contacts, 1), 0.03, "grounded toes point forward")
	assert_gt(left_max - left_min, 0.12, "left foot takes a step inside the moving body")
	assert_gt(right_max - right_min, 0.12, "right foot takes a step inside the moving body")


func _fight(scene: PackedScene) -> void:
	var mob := scene.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	await wait_physics_frames(3)
	for move in mob.base_moves:
		mob.current_move = move
		var before := _point(mob, skin, "RightHand")
		mob.state_machine.transition_to(&"Attack")
		var motion := 0.0
		var active := false
		var reaches := false
		var grip_error := 0.0
		var hand_in_box := false
		for frame in range(180):
			await wait_physics_frames(1)
			if mob.runner.phase == AttackRunner.Phase.ACTIVE:
				active = true
				var hand := _point(mob, skin, "RightHand")
				motion = maxf(motion, before.distance_to(hand))
				var reach := -hand.z
				if scene == SPEAR:
					var shaft := mob.model.get_node("Shaft") as Node3D
					var blade := mob.model.get_node("Blade") as Node3D
					var palm := hand.lerp(_point(mob, skin, "RightHandMiddle4"), 0.38)
					var local_grip := shaft.to_local(mob.to_global(palm))
					grip_error = maxf(grip_error, Vector2(local_grip.x, local_grip.z).length())
					var tip := mob.to_local(blade.to_global(Vector3.UP * 0.21))
					if tip.z < blade.position.z and absf(tip.x) <= move.attack.hit_size.x * 0.5:
						reach = -tip.z
				var near_edge: float = -move.attack.hit_offset.z - move.attack.hit_size.z * 0.5
				reaches = reaches or reach >= near_edge
				if scene != SPEAR:
					# Full 3D containment, not depth alone: a fist beside or above
					# the volume must not count as a hit.
					var box := AABB(
						move.attack.hit_offset - move.attack.hit_size * 0.5, move.attack.hit_size
					)
					hand_in_box = hand_in_box or box.has_point(hand)
			if mob.runner.phase == AttackRunner.Phase.IDLE:
				break
		assert_true(active, "%s reached its damage window" % move.id)
		assert_gt(motion, 0.11, "%s visibly moves the weapon arm during contact" % move.id)
		assert_true(reaches, "%s reaches its damage volume while active" % move.id)
		if scene == SPEAR:
			assert_lt(grip_error, 0.05, "hand remains on the spear during contact")
		else:
			assert_true(
				hand_in_box, "%s fist enters the full 3D damage volume while active" % move.id
			)
		await wait_physics_frames(12)
	var alive := _point(mob, skin, "Head").y
	var info := DamageInfo.new()
	info.amount = 1000.0
	mob.get_node("HurtboxBody").receive_damage(info)
	await wait_physics_frames(105)
	assert_false(mob.lock_target.enabled)
	assert_lt(_point(mob, skin, "Head").y, alive * 0.5, "defeated enemy is down")
	mob.revive_at_home()
	await wait_physics_frames(15)
	assert_true(mob.lock_target.enabled)
	assert_gt(_point(mob, skin, "Head").y, alive * 0.8, "new run restores the living pose")


func test_skirmisher_walks_forward() -> void:
	await _walk(SKIRMISHER)


func test_spearman_walks_forward() -> void:
	await _walk(SPEAR)


func test_skirmisher_swings_falls_and_recovers() -> void:
	await _fight(SKIRMISHER)


func test_spearman_strikes_falls_and_recovers() -> void:
	await _fight(SPEAR)


func _clearance(mob: MobBase, skin: Skeleton3D) -> float:
	var shaft := mob.model.get_node("Shaft") as Node3D
	var a := mob.to_local(shaft.to_global(Vector3.DOWN * 1.05))
	var b := mob.to_local(shaft.to_global(Vector3.UP * 1.05))
	var distance := INF
	for bone: String in ["Hips", "Spine", "Chest", "UpperChest"]:
		var p := _point(mob, skin, bone)
		distance = minf(distance, p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b)))
	return distance


func test_spear_strikes_forward_through_the_hit_box_not_into_the_ground() -> void:
	var mob := SPEAR.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var shaft := mob.model.get_node("Shaft") as Node3D
	var blade := mob.model.get_node("Blade") as Node3D
	await wait_physics_frames(4)
	for move in mob.base_moves:
		mob.current_move = move
		mob.state_machine.transition_to(&"Attack")
		var clearance := INF
		var minimum := INF
		var forward := 1.0
		var contact := false
		var box := AABB(move.attack.hit_offset - move.attack.hit_size * 0.5, move.attack.hit_size)
		for i in range(180):
			await wait_physics_frames(1)
			var tip := mob.to_local(blade.to_global(Vector3.UP * 0.21))
			var butt := mob.to_local(shaft.to_global(Vector3.DOWN * 1.05))
			minimum = minf(minimum, minf(tip.y, butt.y))
			clearance = minf(clearance, _clearance(mob, skin))
			if mob.runner.phase == AttackRunner.Phase.ACTIVE:
				forward = minf(forward, butt.direction_to(tip).dot(Vector3.FORWARD))
				contact = contact or box.has_point(tip)
			if mob.runner.phase == AttackRunner.Phase.IDLE:
				break
		assert_true(contact, "%s spear tip enters the active volume" % move.id)
		assert_gt(forward, 0.80, "%s points forward throughout contact" % move.id)
		assert_gt(minimum, 0.01, "%s shaft and point stay above the ground" % move.id)
		assert_gt(clearance, 0.245, "%s haft stays clear of the torso" % move.id)
		await wait_physics_frames(12)


func test_skirmisher_telegraphs_two_different_swings_and_recovers_from_slam() -> void:
	var mob := SKIRMISHER.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	await wait_physics_frames(4)
	var guard := _point(mob, skin, "RightHand")
	var windups: Array[Vector3] = []
	for move in mob.base_moves:
		mob.current_move = move
		mob.state_machine.transition_to(&"Attack")
		var wind := Vector3.ZERO
		var recovered := 0.0
		for i in range(180):
			await wait_physics_frames(1)
			var t := mob.runner.elapsed
			var hand := _point(mob, skin, "RightHand")
			if t <= move.attack.windup * 0.6:
				wind = hand
			if t >= move.attack.windup + move.attack.active + 0.75 * move.attack.recovery:
				recovered = maxf(recovered, _point(mob, skin, "Head").y)
			if mob.runner.phase == AttackRunner.Phase.IDLE:
				break
		if move.attack.animation_name == &"attack_heavy":
			assert_gt(
				recovered, 1.26, "comes back up during the slam recovery, not a snap into idle"
			)
		else:
			assert_gt(wind.distance_to(guard), 0.24, "readable windup, not only an elbow twitch")
			windups.append(wind)
		await wait_physics_frames(12)
	assert_eq(windups.size(), 2)
	assert_gt(windups[0].distance_to(windups[1]), 0.32, "distinguish a straight from a hook")


func test_hook_sweeps_in_a_bent_arc_rather_than_a_second_straight() -> void:
	var mob := SKIRMISHER.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	await wait_physics_frames(3)
	for move in mob.base_moves:
		var id := move.attack.animation_name
		if id == &"attack_heavy":
			continue
		mob.current_move = move
		mob.state_machine.transition_to(&"Attack")
		var trail: Array[Vector3] = []
		var bend := INF
		for frame in range(80):
			await wait_physics_frames(1)
			if mob.runner.phase == AttackRunner.Phase.IDLE:
				break
			if mob.runner.phase != AttackRunner.Phase.ACTIVE:
				continue
			var shoulder := _point(mob, skin, "RightUpperArm")
			var elbow := _point(mob, skin, "RightLowerArm")
			var hand := _point(mob, skin, "RightHand")
			bend = minf(bend, (elbow - shoulder).angle_to(hand - elbow))
			trail.append(hand)
		assert_gte(trail.size(), 2)
		if id == &"attack_light_2":
			assert_gt(bend, deg_to_rad(45.0), "hook stays bent during the whole sweep")
			assert_gt(trail.front().x - trail.back().x, 0.32, "fist crosses the body")
		else:
			assert_lt(bend, deg_to_rad(20.0), "straight extends through contact")
		await wait_physics_frames(10)


func _lean(mob: MobBase, skin: Skeleton3D) -> float:
	return _point(mob, skin, "Hips").z - _point(mob, skin, "Head").z


func test_spear_lunge_uses_the_torso_then_drops_the_weapon_on_defeat() -> void:
	var mob := SPEAR.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var shaft := mob.model.get_node("Shaft") as Node3D
	var blade := mob.model.get_node("Blade") as Node3D
	await wait_physics_frames(3)
	var idle := _lean(mob, skin)
	var move: BossMoveData
	for candidate: BossMoveData in mob.base_moves:
		if candidate.attack.animation_name == &"attack_lunge":
			move = candidate
	assert_not_null(move)
	if move == null:
		return
	mob.current_move = move
	mob.state_machine.transition_to(&"Attack")
	var lean := -INF
	for frame in range(150):
		await wait_physics_frames(1)
		if mob.runner.phase == AttackRunner.Phase.ACTIVE:
			lean = maxf(lean, _lean(mob, skin))
		if mob.runner.phase == AttackRunner.Phase.IDLE:
			break
	assert_gt(lean - idle, 0.16, "long thrust leans in instead of sliding the feet forward")
	var hit := DamageInfo.new()
	hit.amount = 1000.0
	mob.get_node("HurtboxBody").receive_damage(hit)
	var gap := INF
	var ground := INF
	for frame in range(90):
		await wait_physics_frames(1)
		var clearance := _clearance(mob, skin)
		gap = minf(gap, clearance)
		var butt := mob.to_local(shaft.to_global(Vector3.DOWN * 1.05))
		ground = minf(ground, minf(butt.y - 0.035, blade.position.y - 0.10))
	assert_gt(gap, 0.25, "spear does not cut across the torso on the way down")
	assert_gt(ground, -0.01, "spear stays above ground")
	assert_gt(_clearance(mob, skin), 0.75, "spear lands beside the body")
	assert_lt(blade.position.y, 0.14, "blade rests on the ground")
	mob.revive_at_home()
	await wait_physics_frames(4)
	assert_gt(blade.position.y, 0.75, "fresh spear returns to the palm")


func _check_traction(scene: PackedScene) -> void:
	var mob := scene.instantiate() as MobBase
	_arena.add_child(mob)
	var skin := mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var target := Node3D.new()
	_arena.add_child(target)
	target.position = Vector3(0, 0, -15)
	await wait_physics_frames(3)
	mob.engage(target)
	await wait_physics_frames(15)
	var before := mob.global_position.z
	var previous: Dictionary = {}
	var slip := Vector2.ZERO
	var distance := Vector2.ZERO
	var sides := ["LeftToes", "RightToes"]
	for step in range(115):
		await get_tree().physics_frame
		var travel := before - mob.global_position.z
		for side in range(2):
			var toe := _point(mob, skin, sides[side])
			# A low toe under the body should stay put while the capsule advances.
			if toe.y > 0.06 or absf(toe.z) > 0.18:
				previous.erase(side)
				continue
			var world_z := mob.to_global(toe).z
			if previous.has(side) and travel > 0.002:
				slip[side] += absf(world_z - float(previous[side]))
				distance[side] += travel
			previous[side] = world_z
		before = mob.global_position.z
	for side in range(2):
		var fraction := slip[side] / maxf(distance[side], 0.001)
		assert_gt(distance[side], 0.12, "sample both foot plants")
		assert_lt(fraction, 0.10, "do not skate through the weight-bearing step: " + sides[side])


func test_skirmisher_plants_both_feet_while_closing_distance() -> void:
	await _check_traction(SKIRMISHER)


func test_spearman_plants_both_feet_while_closing_distance() -> void:
	await _check_traction(SPEAR)
