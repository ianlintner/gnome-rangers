extends GutTest
## See both combatants in the actual projection. Lock selection and the player's
## movement basis should not change to achieve the composition.

var _view: SubViewport
var _rig: ThirdPersonCamera
var _eye: Camera3D
var _arm: SpringArm3D
var _ranger: Node3D
var _enemy: Node3D


func before_each() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(1440, 830)
	_view.own_world_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(_view)
	_ranger = Node3D.new()
	_enemy = Node3D.new()
	_view.add_child(_ranger)
	_view.add_child(_enemy)
	_rig = PlayerWorld.CAMERA_SCENE.instantiate() as ThirdPersonCamera
	_view.add_child(_rig)
	_rig.set_target(_ranger)
	_eye = _rig.camera
	_arm = _rig.get_node("SpringArm3D") as SpringArm3D
	_enemy.position = Vector3(0, 0, -1.25)
	await wait_physics_frames(4)


func after_each() -> void:
	EventBus.lock_on_changed.emit(null)


func _project(body: Node3D, height: float) -> Vector2:
	var point := body.global_position + Vector3.UP * height
	assert_false(_eye.is_position_behind(point))
	return _eye.unproject_position(point) / Vector2(_view.size)


func _check_frame() -> void:
	var safe := Rect2(0.06, 0.11, 0.88, 0.75)
	for actor: Node3D in [_ranger, _enemy]:
		for height: float in [0.0, 0.95, 2.0]:
			var pos := _project(actor, height)
			assert_true(
				safe.has_point(pos), "head and feet in play area: %s at %s" % [pos, _view.size]
			)


func test_locked_melee_separates_chests_and_exposes_ground_without_steering() -> void:
	var settings := Settings.new()
	settings.fov = 70.0
	_rig.apply_settings(settings)
	EventBus.lock_on_changed.emit(_enemy)
	for distance: float in [1.25, 1.8, 2.5]:
		_enemy.position.z = -distance
		await wait_physics_frames(56)
		var a := _project(_ranger, 1.0)
		var b := _project(_enemy, 1.0)
		var dx := (b.x - a.x) * _view.size.x / _view.size.y
		assert_gt(dx, 0.137, "leave room for the target's arms at %s metres" % distance)
		assert_gt(a.y - b.y, 0.044, "lift the view to see the floor at contact")
		assert_almost_eq((a.x + b.x) * 0.5, 0.5, 0.025, "frame the pair, not empty space")
		assert_almost_eq(_rig.get_flat_basis().z, Vector3.BACK, Vector3.ONE * 0.001)
		assert_almost_eq(_eye.fov, 70.0, 0.01)
		_check_frame()


func test_point_blank_lock_keeps_the_windup_clear_at_body_contact() -> void:
	var settings := Settings.new()
	settings.fov = 70.0
	_rig.apply_settings(settings)
	_enemy.position.z = -0.58
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(60)
	var a := _project(_ranger, 1.0)
	var b := _project(_enemy, 1.0)
	var dx := (b.x - a.x) * _view.size.x / _view.size.y
	assert_gt(dx, 0.102, "leave space at the glade enemies' actual contact distance")
	assert_almost_eq((a.x + b.x) * 0.5, 0.5, 0.025)
	_check_frame()
	for fov: float in [50.0, 100.0]:
		settings.fov = fov
		_rig.apply_settings(settings)
		await wait_physics_frames(48)
		_check_frame()
		assert_almost_eq(_eye.fov, fov, 0.01)


func test_phone_and_low_fov_keep_both_actors_visible_across_rotation() -> void:
	EventBus.lock_on_changed.emit(_enemy)
	var settings := Settings.new()
	for size: Vector2i in [Vector2i(390, 844), Vector2i(844, 390), Vector2i(320, 640)]:
		_view.size = size
		for fov: float in [50.0, 100.0]:
			settings.fov = fov
			_rig.apply_settings(settings)
			for d: float in [0.58, 1.25, 2.6, 5.0]:
				_enemy.position.z = -d
				await wait_physics_frames(42)
				_check_frame()
				assert_almost_eq(_eye.fov, fov, 0.01)


func test_far_lock_aim_and_target_removal_restore_the_straight_arm() -> void:
	_enemy.position.z = -9.0
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(72)
	assert_almost_eq(_project(_enemy, 1.0).x, 0.5, 0.01)
	assert_almost_eq(_arm.rotation.y, 0.0, 0.01)
	_enemy.position.z = -1.5
	await wait_physics_frames(60)
	assert_gt(absf(_arm.rotation.y), 0.25, "shift the swept arm, not a free camera through walls")
	_rig.set_aim_mode(true)
	await wait_physics_frames(50)
	assert_almost_eq(_eye.h_offset, _rig.tuning.aim_shoulder_offset, 0.01)
	assert_almost_eq(_arm.rotation.y, 0.0, 0.01)
	assert_almost_eq(_eye.rotation.y, 0.0, 0.01)
	_rig.set_aim_mode(false)
	await wait_physics_frames(60)
	_enemy.queue_free()
	await wait_physics_frames(65)
	assert_almost_eq(_arm.rotation.y, 0.0, 0.01)
	assert_almost_eq(_eye.rotation.y, 0.0, 0.01)
	assert_almost_eq(_eye.h_offset, 0.0, 0.01)
	assert_almost_eq(_arm.spring_length, _rig.tuning.arm_length, 0.01)


func test_close_orbit_uses_the_swept_arm_instead_of_clipping_through_a_wall() -> void:
	var wall := StaticBody3D.new()
	var block := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.25, 7.0, 10.0)
	block.shape = box
	wall.add_child(block)
	wall.position = Vector3(1.65, 2.0, 2.0)
	_view.add_child(wall)
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(65)
	assert_lt(_arm.get_hit_length(), _arm.spring_length - 0.4)
	assert_lt(_eye.get_camera_transform().origin.x, 1.525)
	assert_true(_eye.is_position_in_frustum(_enemy.position + Vector3.UP))
	wall.queue_free()
	await wait_physics_frames(60)
	assert_almost_eq(_arm.get_hit_length(), _arm.spring_length, 0.01)
	_check_frame()


func test_tall_windup_and_ranger_feet_both_fit_below_the_boss_strip() -> void:
	var marker := LockOnTarget.new()
	marker.name = "LockOnTarget"
	marker.position.y = 2.6
	_enemy.add_child(marker)
	_enemy.position.z = -2.15
	EventBus.lock_on_changed.emit(_enemy)
	var settings := Settings.new()
	for fov: float in [70.0, 50.0, 100.0]:
		settings.fov = fov
		_rig.apply_settings(settings)
		await wait_physics_frames(66)
		var hands := _project(_enemy, 4.3)
		var boots := _project(_ranger, 0.0)
		assert_gt(hands.y, 0.135, "show the raised fists below the top HUD")
		assert_lt(boots.y, 0.865, "keep the ground tell and boots above the prompt")
		assert_almost_eq(_eye.fov, fov, 0.01)
		_check_frame()
	_rig.set_aim_mode(true)
	await wait_physics_frames(55)
	assert_almost_eq(_arm.spring_length, _rig.tuning.aim_arm_length, 0.01)
	assert_almost_eq(_rig.global_position.y, _rig.tuning.pivot_height, 0.01)


func test_boss_windup_remains_visible_on_approach_and_at_the_fog_gate() -> void:
	var marker := LockOnTarget.new()
	marker.name = "LockOnTarget"
	marker.position.y = 2.6
	_enemy.add_child(marker)
	EventBus.lock_on_changed.emit(_enemy)
	var settings := Settings.new()
	for fov: float in [50.0, 70.0]:
		settings.fov = fov
		_rig.apply_settings(settings)
		for distance: float in [1.25, 3.15, 4.25, 5.0, 6.0]:
			_enemy.position.z = -distance
			await wait_physics_frames(65)
			var msg := "target %s m, lens %s" % [distance, fov]
			assert_gt(_project(_enemy, 4.3).y, 0.135, msg)
			assert_lt(_project(_ranger, 0.0).y, 0.865, msg)
			assert_almost_eq(_eye.fov, fov, 0.01)
			_check_frame()


func test_switching_opponents_rotates_control_heading_without_a_camera_cut() -> void:
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(65)
	var other := Node3D.new()
	other.position = Vector3(-1.6, 0, 0)
	_view.add_child(other)
	var start := _eye.global_position
	EventBus.lock_on_changed.emit(other)
	await get_tree().physics_frame
	assert_lt(start.distance_to(_eye.global_position), 1.0)
	await wait_physics_frames(72)
	assert_almost_eq(-_rig.get_flat_basis().z, Vector3.LEFT, Vector3.ONE * 0.01)
	assert_lt(_project(_ranger, 1.0).x, _project(other, 1.0).x)
	# Locked movement faces the opponent, but free look takes over the visible ray.
	var view := _eye.get_camera_transform()
	var heading := -view.basis.z.slide(Vector3.UP).normalized()
	EventBus.lock_on_changed.emit(null)
	_check_neutral_ray()
	assert_lt(view.origin.distance_to(_eye.get_camera_transform().origin), 0.76)
	assert_almost_eq(-_rig.get_flat_basis().z, heading, Vector3.ONE * 0.001)
	await wait_physics_frames(64)
	assert_almost_eq(_arm.rotation.y, 0.0, 0.001)
	assert_almost_eq(_eye.rotation.y, 0.0, 0.001)
	assert_almost_eq(-_rig.get_flat_basis().z, heading, Vector3.ONE * 0.001)
	assert_gt(view.basis.z.dot(_eye.get_camera_transform().basis.z), 0.99999)


func _check_neutral_ray() -> void:
	var centre := Vector2(_view.size) * 0.5
	var pitch := Basis(Vector3.RIGHT, _rig.pitch)
	var expected := _rig.get_flat_basis() * pitch * Vector3.FORWARD
	var ray := _eye.project_ray_normal(centre)
	assert_gt(expected.dot(ray), 0.99999, "reticle responds only to manual yaw and pitch")


func test_quick_bow_from_point_blank_uses_the_manual_reticle_immediately() -> void:
	_enemy.position.z = -0.58
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(60)
	assert_gt(absf(_arm.rotation.y), 0.35)
	var bow := BowComponent.new()
	_ranger.add_child(bow)
	bow.data = BowData.new()
	bow.data.aim_range = 60.0
	EventBus.aim_changed.emit(true)
	_check_neutral_ray()
	await wait_physics_frames(1)
	_check_neutral_ray()
	await wait_physics_frames(4)
	_check_neutral_ray()
	var expected := _rig.get_flat_basis() * Basis(Vector3.RIGHT, _rig.pitch) * Vector3.FORWARD
	var origin := _ranger.position + Vector3.UP * 0.85
	var shot := bow.aim_direction(_ranger, origin, _eye, [])
	assert_gt(expected.dot(shot), 0.999, "quick shot follows manual aim, not the outgoing orbit")
	_rig.look(0.21, 0.17)
	_check_neutral_ray()
	EventBus.aim_changed.emit(false)


func test_unlock_and_lost_target_do_not_steer_the_free_camera() -> void:
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(60)
	EventBus.lock_on_changed.emit(null)
	_check_neutral_ray()
	_rig.look(0.13, 0.16)
	_check_neutral_ray()
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(60)
	_enemy.queue_free()
	await wait_physics_frames(2)
	_check_neutral_ray()


func test_side_obstacle_leaves_two_whole_fighters_and_ground_in_frame() -> void:
	var wall := PlayerWorld.make_box(Vector3(0.25, 7.0, 10.0), Vector3(0.85, 2, 2))
	_view.add_child(wall)
	var settings := Settings.new()
	settings.fov = 70.0
	_rig.apply_settings(settings)
	EventBus.lock_on_changed.emit(_enemy)
	for x: float in [0.85, 1.65, 2.7, -0.85]:
		wall.position.x = x
		await wait_physics_frames(60)
		assert_lt(_eye.get_camera_transform().origin.x * signf(x), absf(x) - 0.125)
		assert_gt(_arm.get_hit_length(), 2.4, "prefer the open side")
		_check_frame()
		assert_gt(absf(_project(_enemy, 0.95).x - _project(_ranger, 0.95).x), 0.045)


func test_defeat_keeps_the_last_view_without_dragging_free_look() -> void:
	var marker := LockOnTarget.new()
	marker.name = "LockOnTarget"
	marker.position.y = 1.0
	_enemy.add_child(marker)
	_enemy.position.z = -0.75
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(60)
	var front := -_eye.global_basis.z
	var origin := _eye.global_position
	assert_gt(absf(_arm.rotation.y), 0.5)
	marker.enabled = false
	EventBus.lock_on_changed.emit(null)
	_check_neutral_ray()
	assert_gt(front.dot(-_eye.global_basis.z), 0.9999, "don't cut away from the defeated enemy")
	assert_lt(origin.distance_to(_eye.global_position), 0.55)
	await wait_physics_frames(12)
	_check_neutral_ray()
	assert_gt(front.dot(-_eye.global_basis.z), 0.9999)
	_rig.look(0.15, 0.11)
	var moved := -_eye.global_basis.z
	assert_lt(front.dot(moved), 0.995)
	await wait_physics_frames(10)
	_check_neutral_ray()
	assert_gt(moved.dot(-_eye.global_basis.z), 0.9999)


func test_freed_opponent_leaves_the_camera_facing_the_fight() -> void:
	_enemy.position = Vector3(0.5, 0.0, -0.65)
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(60)
	var front := -_eye.global_basis.z
	_enemy.queue_free()
	await wait_physics_frames(3)
	_check_neutral_ray()
	assert_gt(front.dot(-_eye.global_basis.z), 0.9999)
	assert_almost_eq(_arm.rotation.y, 0.0, 0.001)


func test_aim_and_unlock_inherit_the_live_view_without_a_cut_or_reticle_drift() -> void:
	for aim: bool in [false, true]:
		for distance: float in [0.58, 1.25, 2.8]:
			_enemy.position.z = -distance
			EventBus.lock_on_changed.emit(_enemy)
			await wait_physics_frames(70)
			var view := _eye.get_camera_transform()
			var front := -view.basis.z
			var previous := view.origin
			var jump := 0.0
			var alignment := 1.0
			if aim:
				EventBus.aim_changed.emit(true)
			else:
				EventBus.lock_on_changed.emit(null)
			for frame: int in 18:
				var after := _eye.get_camera_transform()
				jump = maxf(jump, after.origin.distance_to(previous))
				alignment = minf(alignment, front.dot(-after.basis.z))
				previous = after.origin
				_check_neutral_ray()
				await get_tree().physics_frame
			print("handoff ", aim, " at ", distance, " jump ", jump, " alignment ", alignment)
			assert_lt(jump, 0.76, "no cut on the signal or when the spring updates")
			assert_gt(alignment, 0.9999, "inherit the last view, no steering after release")
			EventBus.lock_on_changed.emit(null)
			EventBus.aim_changed.emit(false)
