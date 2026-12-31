extends GutTest
## Replay the end of a left roll alongside the real arena cover. The spring
## arm alone clears its centre line but can lose the entire left shoulder.

const HOLLOW: PackedScene = preload("res://levels/rootfall_hollow/rootfall_hollow.tscn")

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


func _arena() -> void:
	var level := HOLLOW.instantiate()
	var cover := level.get_node("Props/ArenaCover/root_arch_3") as StaticBody3D
	var collider := cover.get_node("Collision") as CollisionShape3D
	assert_true(collider.shape is ConcavePolygonShape3D)
	cover.get_parent().remove_child(cover)
	level.free()
	_view.add_child(cover)
	_view.add_child(PlayerWorld.make_floor())
	var marker := LockOnTarget.new()
	marker.name = "LockOnTarget"
	marker.position.y = 2.6
	_enemy.add_child(marker)
	_enemy.position = Vector3(-0.083, 0, -297.411)
	_ranger.position = Vector3(-0.06, 0, -294.22)
	_rig.set_target(_ranger)
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(60)


func _blocked(point: Vector3) -> bool:
	var origin := _eye.get_camera_transform().origin
	var ray := PhysicsRayQueryParameters3D.create(origin, point, 1)
	return not _eye.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _covered() -> bool:
	var chest := _ranger.position + Vector3.UP
	var side := _eye.global_basis.x * 0.33
	return (
		_blocked(chest)
		or _blocked(chest - side)
		or _blocked(chest + side)
		or _blocked(_enemy.position + Vector3.UP * 1.75)
	)


func test_left_roll_against_root_arch_preserves_both_silhouettes() -> void:
	await _arena()
	var start := _ranger.position
	var finish := Vector3(-2.18143, 0.001, -293.7056)
	var obscured := 0
	var shortest := INF
	var biggest_step := 0.0
	var previous := _arm.get_hit_length()
	for tick: int in range(85):
		var t := minf(tick / 16.0, 1.0)
		_ranger.position = start.lerp(finish, t)
		await get_tree().physics_frame
		if _covered():
			obscured += 1
		shortest = minf(shortest, _arm.get_hit_length())
		biggest_step = maxf(biggest_step, absf(_arm.get_hit_length() - previous))
		previous = _arm.get_hit_length()
	print("arena samples ", obscured, " covered, min ", shortest, " max step ", biggest_step)
	assert_eq(obscured, 0, "view clear throughout the roll and recovery")
	assert_gt(shortest, 4.65, "use the open side, not a zoom into the rock")
	assert_lt(biggest_step, 0.16, "no zip in/out as the arm skims the corner")
	var facing := (_enemy.position - _ranger.position).normalized()
	assert_gt(facing.dot(-_rig.get_flat_basis().z), 0.999, "unchanged lock heading")
	assert_gt(_project(_enemy, 4.3).y, 0.12, "raised fists below HUD")
	assert_lt(_project(_ranger, 0.0).y, 0.87, "feet clear of prompt")


func test_aim_shoulder_cannot_peek_inside_a_wall_beside_the_spring() -> void:
	# The arm itself remains clear; the rendered eye is another 0.6 m to its right.
	var wall := PlayerWorld.make_box(Vector3(0.30, 5, 5), Vector3(0.62, 2, 2.8))
	_view.add_child(wall)
	_rig.pitch = 0.0
	_rig.set_aim_mode(true)
	await wait_physics_frames(45)
	var eye := _eye.get_camera_transform().origin
	assert_lt(eye.x, 0.46, "camera stays on the near side even with an open spring")
	assert_gt(eye.x, 0.05, "preserve as much of the shoulder as clears")
	assert_almost_eq(_arm.get_hit_length(), _rig.tuning.aim_arm_length, 0.02)
	assert_almost_eq(_eye.fov, _rig.tuning.aim_fov, 0.02)
	assert_gt(_eye.project_ray_normal(Vector2(_view.size) * 0.5).dot(Vector3.FORWARD), 0.999)
	wall.position.x = 2.0
	await wait_physics_frames(2)
	assert_lt(_eye.h_offset, _rig.tuning.aim_shoulder_offset - 0.05, "ease out of cover")
	await wait_physics_frames(40)
	assert_almost_eq(_eye.h_offset, _rig.tuning.aim_shoulder_offset, 0.01)


func test_aim_and_release_by_outer_roots_keeps_lens_in_open_space() -> void:
	# Reproduce the shoulder and wall at the west side of the Act 1 fight.
	var level := HOLLOW.instantiate()
	var frame := level.get_node("Props/ArenaFrame")
	frame.get_parent().remove_child(frame)
	level.free()
	_view.add_child(frame)
	var marker := LockOnTarget.new()
	marker.name = "LockOnTarget"
	marker.position.y = 2.6
	_enemy.add_child(marker)
	_ranger.position = Vector3(-12.97, 0.0, -302.69)
	_enemy.position = Vector3(-8.29, 0.0, -299.05)
	_rig.set_target(_ranger)
	EventBus.lock_on_changed.emit(_enemy)
	await wait_physics_frames(65)
	var ball := SphereShape3D.new()
	ball.radius = 0.11
	var lens := PhysicsShapeQueryParameters3D.new()
	lens.shape = ball
	lens.collision_mask = 1
	var space := _eye.get_world_3d().direct_space_state
	var intrusions := 0
	var blocked := 0
	for tick: int in range(85):
		var aim := tick % 16 < 8
		_rig.set_aim_mode(aim)
		if aim:
			_rig.yaw = -2.2
			_rig.pitch = -0.12
		_ranger.position.x = -13.04 + 0.003 * tick
		await get_tree().physics_frame
		lens.transform = _eye.get_camera_transform()
		if not space.intersect_shape(lens, 1).is_empty():
			intrusions += 1
		if _blocked(_ranger.position + Vector3.UP):
			blocked += 1
	assert_eq(intrusions, 0, "lens entered the arena frame")
	assert_eq(blocked, 0, "arch between the ranger and camera")
