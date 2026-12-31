extends GutTest
## Regression tests for Grukk's visual orientation and skeletal presentation across
## pursuit, lateral strafe, all Phase 1 and Phase 2 attacks, roar, stagger and death.

const GRUKK_SCENE: PackedScene = preload("res://actors/bosses/orc_brute/grukk.tscn")
const EXPECTED_CLIPS: Array[StringName] = [
	&"idle",
	&"walk",
	&"run",
	&"strafe_left",
	&"strafe_right",
	&"attack_slam",
	&"attack_sweep",
	&"attack_stomp",
	&"attack_grab",
	&"roar",
	&"attack_combo",
	&"attack_leap",
	&"stagger",
	&"death",
]
const MOVE_PATHS: Dictionary = {
	&"slam": "res://actors/bosses/orc_brute/moves/slam.tres",
	&"sweep": "res://actors/bosses/orc_brute/moves/sweep.tres",
	&"stomp": "res://actors/bosses/orc_brute/moves/stomp.tres",
	&"grab": "res://actors/bosses/orc_brute/moves/grab.tres",
	&"roar": "res://actors/bosses/orc_brute/moves/roar.tres",
	&"combo": "res://actors/bosses/orc_brute/moves/combo.tres",
	&"leaping_slam": "res://actors/bosses/orc_brute/moves/leaping_slam.tres",
}

var _boss: Grukk = null
var _player: Node3D = null
var _skeleton: Skeleton3D = null


func before_each() -> void:
	GameState.clear()
	var floor_body := StaticBody3D.new()
	var floor_col := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(80.0, 1.0, 80.0)
	floor_col.shape = floor_shape
	floor_col.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(floor_col)
	add_child_autofree(floor_body)

	_boss = GRUKK_SCENE.instantiate() as Grukk
	add_child_autofree(_boss)
	_skeleton = _boss.get_node("Model/GrukkGlb/Armature/GeneralSkeleton") as Skeleton3D

	_player = Node3D.new()
	_player.name = "Target"
	_player.position = Vector3(0.0, 0.0, -10.0)
	add_child_autofree(_player)


func after_each() -> void:
	GameState.clear()
	for child: Node in get_children():
		if child is DeathBurst:
			child.free()


func _bone_world(bone_name: String) -> Vector3:
	var idx: int = _skeleton.find_bone(bone_name)
	assert_gte(idx, 0, "bone exists: %s" % bone_name)
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(idx).origin


func _visual_front_flat() -> Vector3:
	var front: Vector3 = _bone_world("headfront") - _bone_world("Head")
	front.y = 0.0
	return front.normalized() if front.length_squared() > 0.0001 else Vector3.ZERO


func _step_frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().physics_frame


func test_visual_front_matches_actor_forward_and_glb_is_rotated() -> void:
	var glb := _boss.get_node("Model/GrukkGlb") as Node3D
	assert_almost_eq(glb.basis.z.z, -1.0, 0.001, "GrukkGlb faces actor -Z")
	await _step_frames(2)
	var actor_fwd: Vector3 = (-_boss.global_basis.z).normalized()
	assert_gt(_visual_front_flat().dot(actor_fwd), 0.9, "headfront faces actor forward -Z")


func test_wrapper_animation_player_owns_real_bone_tracks_for_every_clip() -> void:
	var glb_ap := _boss.get_node("Model/GrukkGlb/AnimationPlayer") as AnimationPlayer
	assert_false(glb_ap.active, "internal GLB AnimationPlayer is disabled so it never fights")
	for clip_name: StringName in EXPECTED_CLIPS:
		assert_true(_boss.animation_player.has_animation(clip_name), "has %s" % clip_name)
		var anim: Animation = _boss.animation_player.get_animation(clip_name)
		assert_gt(anim.get_track_count(), 20, "%s drives skeleton bone tracks" % clip_name)


func test_pursuit_faces_player_and_strides_with_real_foot_motion() -> void:
	_boss.global_position = Vector3.ZERO
	_player.global_position = Vector3(0.0, 0.0, -18.0)
	_boss.engage(_player)
	await _step_frames(15)
	assert_eq(_boss.state_machine.current_state_name, &"Approach")
	assert_eq(_boss.animation_player.current_animation, &"walk")
	var start_z: float = _boss.global_position.z
	var min_lf_y: float = 99.0
	var max_lf_y: float = -99.0
	var min_rf_y: float = 99.0
	var max_rf_y: float = -99.0
	var min_dot: float = 1.0
	for _i: int in range(120):
		await get_tree().physics_frame
		var to_player: Vector3 = _player.global_position - _boss.global_position
		to_player.y = 0.0
		min_dot = minf(min_dot, _visual_front_flat().dot(to_player.normalized()))
		var lf_y: float = _bone_world("LeftFoot").y
		var rf_y: float = _bone_world("RightFoot").y
		min_lf_y = minf(min_lf_y, lf_y)
		max_lf_y = maxf(max_lf_y, lf_y)
		min_rf_y = minf(min_rf_y, rf_y)
		max_rf_y = maxf(max_rf_y, rf_y)
	assert_lt(_boss.global_position.z, start_z - 3.0, "advanced toward player along -Z")
	assert_gt(min_dot, 0.75, "visual face stays pointed toward player throughout pursuit")
	assert_gt(max_lf_y - min_lf_y, 0.25, "left foot visibly lifts and plants during walk")
	assert_gt(max_rf_y - min_rf_y, 0.25, "right foot visibly lifts and plants during walk")


func test_phase_two_pursuit_runs_forward_facing_player() -> void:
	_boss.global_position = Vector3.ZERO
	_player.global_position = Vector3(0.0, 0.0, -16.0)
	_boss.engage(_player)
	var dmg := DamageInfo.new()
	dmg.amount = 310.0
	(_boss.get_node("HurtboxBody") as BossHurtbox).receive_damage(dmg)
	assert_eq(_boss.state_machine.current_state_name, &"PhaseTransition")
	assert_eq(_boss.animation_player.current_animation, &"roar")
	_boss.finish_phase_transition()
	await _step_frames(15)
	assert_eq(_boss.state_machine.current_state_name, &"Approach")
	assert_eq(_boss.animation_player.current_animation, &"run")
	var to_player: Vector3 = _player.global_position - _boss.global_position
	to_player.y = 0.0
	assert_gt(_visual_front_flat().dot(to_player.normalized()), 0.85, "faces player while running")


func test_all_phase_one_and_two_attacks_animate_face_target_and_preserve_timings() -> void:
	_boss.target = _player
	for move_id: StringName in MOVE_PATHS.keys():
		var move: BossMoveData = load(String(MOVE_PATHS[move_id])) as BossMoveData
		assert_true(_boss.start_move(move), "started %s" % move_id)
		assert_eq(
			_boss.animation_player.current_animation,
			move.windup_animation,
			"%s plays expected clip" % move_id
		)
		var start_rh: Vector3 = _bone_world("RightHand")
		var start_lh: Vector3 = _bone_world("LeftHand")
		var start_rf: Vector3 = _bone_world("RightFoot")
		var start_hip: Vector3 = _bone_world("Hips")
		var max_motion: float = 0.0
		var active_at: float = -1.0
		var min_active_face_dot: float = 1.0
		var steps: int = int(ceil(move.attack.total_duration() * 60.0)) + 4
		for _i: int in range(steps):
			await get_tree().physics_frame
			if _boss.runner.phase == AttackRunner.Phase.ACTIVE:
				if active_at < 0.0:
					active_at = _boss.runner.elapsed
				var to_target: Vector3 = _player.global_position - _boss.global_position
				to_target.y = 0.0
				min_active_face_dot = minf(
					min_active_face_dot, _visual_front_flat().dot(to_target.normalized())
				)
			var disp: float = maxf(
				maxf(
					_bone_world("RightHand").distance_to(start_rh),
					_bone_world("LeftHand").distance_to(start_lh)
				),
				maxf(
					_bone_world("RightFoot").distance_to(start_rf),
					_bone_world("Hips").distance_to(start_hip)
				)
			)
			max_motion = maxf(max_motion, disp)
			if not _boss.runner.is_busy():
				break
		assert_almost_eq(
			active_at, move.attack.windup, 0.05, "%s active timing matches .tres" % move_id
		)
		assert_gt(max_motion, 0.5, "%s visibly animates skeleton bones" % move_id)
		assert_gt(
			min_active_face_dot,
			0.55,
			"%s keeps Grukk facing the player during active hit window" % move_id
		)


func test_slam_stomp_grab_and_leap_peaks_align_with_active_window() -> void:
	_boss.target = _player
	# Slam: hands high during late windup, drop sharply into active impact.
	var slam: BossMoveData = load(String(MOVE_PATHS[&"slam"])) as BossMoveData
	assert_true(_boss.start_move(slam))
	await _step_frames(42)
	var windup_hand_y: float = (_bone_world("LeftHand").y + _bone_world("RightHand").y) * 0.5
	await _step_frames(12)
	assert_eq(_boss.runner.phase, AttackRunner.Phase.ACTIVE, "slam in active window")
	var active_hand_y: float = (_bone_world("LeftHand").y + _bone_world("RightHand").y) * 0.5
	assert_gt(windup_hand_y - active_hand_y, 1.5, "slam hands smash down at active")
	_boss.runner.cancel()

	# Stomp: right foot lifts high during windup and drops to floor on active.
	var stomp: BossMoveData = load(String(MOVE_PATHS[&"stomp"])) as BossMoveData
	assert_true(_boss.start_move(stomp))
	await _step_frames(32)
	var windup_foot_y: float = _bone_world("RightFoot").y
	await _step_frames(12)
	assert_eq(_boss.runner.phase, AttackRunner.Phase.ACTIVE, "stomp in active window")
	assert_gt(windup_foot_y - _bone_world("RightFoot").y, 0.45, "stomp foot slams down at active")
	_boss.runner.cancel()

	# Grab: 3-stage open windup -> balanced forward reach -> decisive two-hand clamp.
	var grab: BossMoveData = load(String(MOVE_PATHS[&"grab"])) as BossMoveData
	assert_true(_boss.start_move(grab))
	await _step_frames(29)
	var open_span: float = _bone_world("LeftHand").distance_to(_bone_world("RightHand"))
	await _step_frames(18)
	assert_eq(_boss.runner.phase, AttackRunner.Phase.ACTIVE, "grab in active window")
	var reach_lh: Vector3 = _bone_world("LeftHand")
	var reach_rh: Vector3 = _bone_world("RightHand")
	var reach_span: float = reach_lh.distance_to(reach_rh)
	await _step_frames(15)
	var clamp_lh: Vector3 = _bone_world("LeftHand")
	var clamp_rh: Vector3 = _bone_world("RightHand")
	var clamp_span: float = clamp_lh.distance_to(clamp_rh)
	var clamp_y: float = (clamp_lh.y + clamp_rh.y) * 0.5
	assert_gt(open_span, 2.4, "grab windup spreads arms wide")
	assert_lt(absf(reach_lh.y - reach_rh.y), 0.42, "grab reach holds balanced hand height")
	assert_gt(open_span - reach_span, 1.0, "grab closes from wide open into forward reach")
	assert_gt(reach_span - clamp_span, 0.65, "grab decisively clamps hands inward after active")
	assert_gt(clamp_span, 0.25, "grab clamp keeps two distinct hands without self-intersection")
	assert_lt(clamp_y, _bone_world("Head").y - 0.55, "grab clamps at chest height below face")
	_boss.runner.cancel()

	# Phase 2 Leaping Slam: hips lift airborne mid-windup and slam down on active.
	var leap: BossMoveData = load(String(MOVE_PATHS[&"leaping_slam"])) as BossMoveData
	assert_true(_boss.start_move(leap))
	await _step_frames(33)
	var air_hip_y: float = _bone_world("Hips").y
	await _step_frames(24)
	assert_eq(_boss.runner.phase, AttackRunner.Phase.ACTIVE, "leap in active window")
	assert_gt(air_hip_y - _bone_world("Hips").y, 0.85, "leap drops from airborne height at active")


func test_stagger_and_death_keep_arms_above_floor_without_lifting_body() -> void:
	_boss.engage(_player)
	var poise_hit := DamageInfo.new()
	poise_hit.amount = 5.0
	poise_hit.poise_damage = 100.0
	(_boss.get_node("HurtboxBody") as BossHurtbox).receive_damage(poise_hit)
	assert_eq(_boss.state_machine.current_state_name, &"Staggered")
	assert_eq(_boss.animation_player.current_animation, &"stagger")
	await _step_frames(20)
	assert_lt(absf(_bone_world("Hips").x), 0.6, "stagger stays centered on collision capsule")

	var lethal := DamageInfo.new()
	lethal.amount = 1000.0
	(_boss.get_node("HurtboxBody") as BossHurtbox).receive_damage(lethal)
	assert_eq(_boss.state_machine.current_state_name, &"Dead")
	assert_eq(_boss.animation_player.current_animation, &"death")
	var start_hip_y: float = _bone_world("Hips").y
	var min_l_el: float = 99.0
	var min_r_el: float = 99.0
	var min_l_wr: float = 99.0
	var min_r_wr: float = 99.0
	var min_l_fg: float = 99.0
	var min_r_fg: float = 99.0
	var hold_hip_min: float = 99.0
	var hold_hip_max: float = -99.0
	for fi: int in range(120):
		await get_tree().physics_frame
		if fi == 1:
			start_hip_y = _bone_world("Hips").y
		min_l_el = minf(min_l_el, _bone_world("LeftLowerArm").y)
		min_r_el = minf(min_r_el, _bone_world("RightLowerArm").y)
		min_l_wr = minf(min_l_wr, _bone_world("LeftHand").y)
		min_r_wr = minf(min_r_wr, _bone_world("RightHand").y)
		min_l_fg = minf(min_l_fg, _bone_world("mixamorig_LeftHandMiddle4").y)
		min_r_fg = minf(min_r_fg, _bone_world("mixamorig_RightHandMiddle4").y)
		if fi >= 95:
			var hy: float = _bone_world("Hips").y
			hold_hip_min = minf(hold_hip_min, hy)
			hold_hip_max = maxf(hold_hip_max, hy)
	var end_hip_y: float = _bone_world("Hips").y
	assert_gt(start_hip_y, 1.5, "death begins from upright stance")
	assert_lt(end_hip_y, 0.30, "corpse rests grounded on floor without lifting hips")
	assert_lt(hold_hip_max - hold_hip_min, 0.05, "corpse remains still once down")
	assert_gte(min_l_el, 0.08, "left elbow clears floor across entire collapse")
	assert_gte(min_r_el, 0.08, "right elbow clears floor across entire collapse")
	assert_gte(min_l_wr, 0.06, "left hand clears floor across entire collapse")
	assert_gte(min_r_wr, 0.06, "right hand clears floor across entire collapse")
	assert_gte(min_l_fg, 0.0, "left fingertips never clip below floor during death")
	assert_gte(min_r_fg, 0.0, "right fingertips never clip below floor during death")
	assert_lt(_bone_world("LeftHand").y, 0.28, "resting left wrist stays relaxed on floor")
	assert_lt(_bone_world("RightHand").y, 0.28, "resting right wrist stays relaxed on floor")
	assert_lt(_bone_world("mixamorig_LeftHandMiddle4").y, 0.25, "resting left hand lies flat")
	assert_lt(_bone_world("mixamorig_RightHandMiddle4").y, 0.25, "resting right hand lies flat")


func test_strafe_sidesteps_laterally_and_reset_restores_upright_idle() -> void:
	_boss.global_position = Vector3.ZERO
	_player.global_position = Vector3(0.0, 0.0, -2.5)
	_boss.brain.moves = []
	_boss.brain.active_moves = []
	_boss.engage(_player)
	await _step_frames(15)
	assert_eq(_boss.state_machine.current_state_name, &"Strafe")
	var expected_clip: StringName = (
		&"strafe_left" if _boss.velocity.dot(_boss.global_basis.x) < 0.0 else &"strafe_right"
	)
	assert_eq(_boss.animation_player.current_animation, expected_clip, "uses directional strafe")
	var lf_min_x: float = 99.0
	var lf_max_x: float = -99.0
	var lf_min_z: float = 99.0
	var lf_max_z: float = -99.0
	var lf_min_y: float = 99.0
	var lf_max_y: float = -99.0
	var min_dot: float = 1.0
	for _i: int in range(55):
		await get_tree().physics_frame
		var to_player: Vector3 = _player.global_position - _boss.global_position
		to_player.y = 0.0
		min_dot = minf(min_dot, _visual_front_flat().dot(to_player.normalized()))
		var lf_local: Vector3 = _boss.to_local(_bone_world("LeftFoot"))
		lf_min_x = minf(lf_min_x, lf_local.x)
		lf_max_x = maxf(lf_max_x, lf_local.x)
		lf_min_z = minf(lf_min_z, lf_local.z)
		lf_max_z = maxf(lf_max_z, lf_local.z)
		lf_min_y = minf(lf_min_y, lf_local.y)
		lf_max_y = maxf(lf_max_y, lf_local.y)
	assert_gt(min_dot, 0.78, "faces player throughout lateral strafe")
	assert_gt(lf_max_y - lf_min_y, 0.18, "lifts foot during lateral sidestep")
	assert_gt(
		lf_max_x - lf_min_x, lf_max_z - lf_min_z, "foot steps wider laterally than front-to-back"
	)

	var lethal := DamageInfo.new()
	lethal.amount = 1000.0
	(_boss.get_node("HurtboxBody") as BossHurtbox).receive_damage(lethal)
	await _step_frames(115)
	assert_lt(_bone_world("Hips").y, 0.35, "collapsed on floor after death")
	assert_true(GameState.is_won())
	EventBus.player_died.emit()
	await _step_frames(20)
	assert_eq(_boss.state_machine.current_state_name, &"Dead")
	assert_lt(_bone_world("Hips").y, 0.35, "a death after victory leaves the body down")
	GameState.reset_run()
	await _step_frames(15)
	assert_eq(_boss.state_machine.current_state_name, &"Idle")
	assert_eq(_boss.animation_player.current_animation, &"idle")
	assert_gt(_bone_world("Hips").y, 1.8, "reset restores Grukk upright into idle")


func test_replaced_attacks_restart_the_clip_alongside_the_runner() -> void:
	_boss.target = _player
	for id: StringName in MOVE_PATHS:
		var move := load(String(MOVE_PATHS[id])) as BossMoveData
		assert_true(_boss.start_move(move))
		await _step_frames(12)
		assert_gt(_boss.animation_player.current_animation_position, 0.1)
		assert_true(_boss.start_move(move))
		assert_eq(_boss.runner.elapsed, 0.0)
		assert_eq(_boss.animation_player.current_animation_position, 0.0, str(id))


func test_approach_uses_side_steps_to_skirt_cover() -> void:
	var wall := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6.0, 5.0, 0.5)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	wall.add_child(collider)
	wall.position = Vector3(0, 2.5, -2.7)
	add_child_autofree(wall)
	_player.position.z = -22.0
	_boss.engage(_player)
	var steps := 0
	for tick: int in range(120):
		await get_tree().physics_frame
		var local := _boss.global_basis.inverse() * _boss.get_real_velocity()
		if _boss.state_machine.current_state_name != &"Approach":
			continue
		if absf(local.x) > absf(local.z) + 1.0:
			steps += 1
			var clip := &"strafe_left" if local.x < 0.0 else &"strafe_right"
			assert_eq(_boss.animation_player.current_animation, clip, "cover detour")
	assert_gt(steps, 12, "detour actually occurred")
