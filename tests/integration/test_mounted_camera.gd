extends GutTest
## The chase camera frames the cat while riding and restores the on-foot framing afterwards.

const SETTLE_SECONDS: float = 1.5

var _world: Node3D
var _player: Player
var _cat: CatMount
var _camera: ThirdPersonCamera


func before_each() -> void:
	_world = MountWorld.make_nav_floor()
	add_child_autofree(_world)
	_player = PlayerWorld.make_player()
	_world.add_child(_player)
	_cat = MountWorld.make_cat(Vector3(1.2, 0, 0))
	_world.add_child(_cat)
	_camera = PlayerWorld.CAMERA_SCENE.instantiate() as ThirdPersonCamera
	_world.add_child(_camera)
	_camera.set_target(_player)
	_player.camera = _camera
	await MountWorld.wait_for_navigation(self, _world)
	await wait_physics_frames(3)


func after_each() -> void:
	PlayerWorld.release_all_actions()
	EventBus.aim_changed.emit(false)
	EventBus.lock_on_changed.emit(null)
	HitStop.cancel()


func _mount_up() -> void:
	Input.action_press(&"interact")
	await wait_physics_frames(2)
	Input.action_release(&"interact")
	await wait_seconds(SETTLE_SECONDS)


func test_on_foot_framing_is_the_tuned_default() -> void:
	await wait_seconds(0.5)
	var tuning: CameraTuning = _camera.tuning
	assert_false(_camera.is_mounted())
	assert_almost_eq(_camera._arm.spring_length, tuning.arm_length, 0.02)
	assert_almost_eq(_camera.camera.h_offset, 0.0, 0.01)
	assert_almost_eq(_camera.camera.fov, 65.0, 0.1, "runtime FOV is untouched")


func test_riding_pulls_back_and_offsets_without_touching_fov_or_pitch() -> void:
	var pitch: float = _camera.pitch
	await _mount_up()
	var tuning: CameraTuning = _camera.tuning
	assert_not_null(_player.mount)
	assert_true(_camera.is_mounted())
	assert_almost_eq(_camera._arm.spring_length, tuning.arm_length + tuning.mounted_extra_arm, 0.05)
	assert_almost_eq(_camera.camera.h_offset, tuning.mounted_shoulder_offset, 0.02)
	assert_almost_eq(_camera.camera.fov, 65.0, 0.1)
	assert_almost_eq(_camera.pitch, pitch, 0.001)


func test_dismount_restores_the_on_foot_framing() -> void:
	await _mount_up()
	_cat.detach_rider(false)
	await wait_seconds(SETTLE_SECONDS)
	var tuning: CameraTuning = _camera.tuning
	assert_false(_camera.is_mounted())
	assert_almost_eq(_camera._arm.spring_length, tuning.arm_length, 0.05)
	assert_almost_eq(_camera.camera.h_offset, 0.0, 0.02)


func test_knock_off_restores_the_on_foot_framing() -> void:
	await _mount_up()
	_cat.eject_rider(Vector3.BACK)
	await wait_seconds(SETTLE_SECONDS + _cat.stats.knock_off_stagger)
	var tuning: CameraTuning = _camera.tuning
	assert_null(_player.mount)
	assert_false(_camera.is_mounted())
	var pitch_lo := deg_to_rad(tuning.pitch_min_degrees)
	var pitch_hi := deg_to_rad(tuning.pitch_max_degrees)
	assert_between(_camera.pitch, pitch_lo, pitch_hi)
	assert_almost_eq(_camera._arm.spring_length, tuning.arm_length, 0.05)
	assert_almost_eq(_camera.camera.h_offset, 0.0, 0.02)


func test_mounted_aim_keeps_the_over_the_shoulder_framing() -> void:
	await _mount_up()
	EventBus.aim_changed.emit(true)
	await wait_seconds(1.0)
	var tuning: CameraTuning = _camera.tuning
	assert_almost_eq(_camera._arm.spring_length, tuning.aim_arm_length, 0.05)
	assert_almost_eq(_camera.camera.h_offset, tuning.aim_shoulder_offset, 0.02)
	assert_almost_eq(_camera.camera.fov, tuning.aim_fov, 0.2)
	EventBus.aim_changed.emit(false)
	await wait_seconds(1.0)
	assert_almost_eq(_camera.camera.fov, 65.0, 0.2)
	assert_almost_eq(_camera._arm.spring_length, tuning.arm_length + tuning.mounted_extra_arm, 0.05)


func test_locked_on_while_mounted_keeps_the_larger_pull_back() -> void:
	await _mount_up()
	var dummy: Node3D = Node3D.new()
	_world.add_child(dummy)
	dummy.global_position = _player.global_position + Vector3(0, 0, -8)
	EventBus.lock_on_changed.emit(dummy)
	await wait_seconds(1.0)
	var tuning: CameraTuning = _camera.tuning
	var expected: float = (
		tuning.arm_length + maxf(tuning.lock_on_extra_arm, tuning.mounted_extra_arm)
	)
	assert_almost_eq(_camera._arm.spring_length, expected, 0.05)
	EventBus.lock_on_changed.emit(null)
	dummy.queue_free()


func test_mounting_releases_the_close_orbit_on_the_first_riding_frame() -> void:
	var dummy := Node3D.new()
	_world.add_child(dummy)
	dummy.global_position = _player.global_position + Vector3.FORWARD
	EventBus.lock_on_changed.emit(dummy)
	await wait_physics_frames(48)
	assert_gt(absf(_camera._arm.rotation.y), 0.35)
	var previous := _camera.camera.get_camera_transform()
	var jump := 0.0
	var alignment := 1.0
	Input.action_press(&"interact")
	for tick: int in range(36):
		await get_tree().physics_frame
		var view := _camera.camera.get_camera_transform()
		jump = maxf(jump, view.origin.distance_to(previous.origin))
		alignment = minf(alignment, view.basis.z.dot(previous.basis.z))
		previous = view
		if _camera.is_mounted():
			break
	Input.action_release(&"interact")
	assert_true(_camera.is_mounted(), "interaction entered mounting")
	assert_almost_eq(_camera._arm.rotation.y, 0.0, 0.0001)
	assert_almost_eq(_camera.camera.rotation.y, 0.0, 0.0001)
	assert_almost_eq(_camera._arm.rotation.x, _camera.pitch, 0.0001)
	for tick: int in 12:
		await get_tree().physics_frame
		var view := _camera.camera.get_camera_transform()
		jump = maxf(jump, view.origin.distance_to(previous.origin))
		alignment = minf(alignment, view.basis.z.dot(previous.basis.z))
		previous = view
	print("mount from melee jump ", jump, " alignment ", alignment)
	assert_lt(jump, 0.8, "riding camera blends back from the former view")
	assert_gt(alignment, 0.98, "no angular cut on mounting")
