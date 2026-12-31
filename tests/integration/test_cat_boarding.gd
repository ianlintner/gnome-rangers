extends GutTest
## Boarding and dismount must validate the rider's actual path and final pose,
## not a low flank sweep or a pose raised above the landing.

var _world: Node3D
var _player: Player
var _cat: CatMount


func before_each() -> void:
	_world = MountWorld.make_nav_floor()
	add_child_autofree(_world)
	_player = PlayerWorld.make_player()
	_world.add_child(_player)
	_cat = MountWorld.make_cat(Vector3(0, 0, -1.35))
	_world.add_child(_cat)
	await MountWorld.wait_for_navigation(self, _world)
	await wait_physics_frames(3)


func after_each() -> void:
	PlayerWorld.release_all_actions()
	Input.action_release(&"call_mount")


func _tap(action: StringName) -> void:
	Input.action_press(action)
	await wait_physics_frames(2)
	Input.action_release(action)


func _seat_rider() -> void:
	await _tap(&"interact")
	await wait_physics_frames(30)
	assert_true(_cat.rider_seated)


func test_mount_refused_when_the_climb_arc_is_blocked() -> void:
	# Overhang spanning the vault over the cat's back, clear at floor level.
	_world.add_child(PlayerWorld.make_box(Vector3(3.0, 0.4, 3.0), Vector3(0, 1.25, -1.35)))
	assert_false(_cat.attach_rider(_player), "a blocked climb must not begin")
	assert_null(_cat.rider)
	assert_null(_player.mount)


func test_mount_refused_when_the_start_pose_already_overlaps() -> void:
	_world.add_child(PlayerWorld.make_box(Vector3(1.0, 2.0, 1.0), Vector3(0, 1.0, 0.0)))
	assert_false(_cat.attach_rider(_player), "an overlapping start must not begin")
	assert_null(_cat.rider)


func test_dismount_stays_seated_when_every_exit_is_trapped() -> void:
	await _seat_rider()
	var barriers: Array[StaticBody3D] = []
	for offset: Vector3 in [
		Vector3(-1.1, 0, 0), Vector3(1.1, 0, 0), Vector3(0, 0, 1.1), Vector3(0, 0, -1.1)
	]:
		var here: Vector3 = _cat.to_global(offset)
		var wall := PlayerWorld.make_box(Vector3(0.8, 3.0, 0.8), here + Vector3(0, 1.5, 0))
		_world.add_child(wall)
		barriers.append(wall)
	await wait_physics_frames(3)
	await _tap(&"interact")
	assert_true(_cat.rider_seated, "no clear exit: stay seated, never snap into the cat")
	assert_not_null(_player.mount)
	await wait_physics_frames(24)
	assert_eq(_player.state_machine.current_state_name, &"Mounted", "still driving the cat")
	assert_eq(_cat.rider, _player)
	assert_eq(_player.collision_layer, 0)
	barriers[0].queue_free()
	await wait_physics_frames(3)
	await _tap(&"interact")
	await wait_physics_frames(24)
	assert_eq(_player.state_machine.current_state_name, &"Idle")
	assert_null(_player.mount, "the next interact dismounts after a flank opens")
	assert_null(_cat.rider)
	assert_eq(_player.collision_layer, 2)
	assert_ne(_player.collision_mask, 0)


func test_dismount_rejects_a_20mm_lip_at_the_landing_pose() -> void:
	await _seat_rider()
	# A lip 20 mm above the floor: below the old 35 mm lift, above the final pose.
	var landing: Vector3 = _cat.to_global(Vector3(-1.1, 0, 0))
	_world.add_child(PlayerWorld.make_box(Vector3(0.5, 0.02, 0.5), landing + Vector3(0, 0.01, 0)))
	await wait_physics_frames(3)
	var landed: Variant = CatBoarding.landing(_cat, _player)
	assert_not_null(landed, "the other side is open")
	assert_ne(landed, landing, "the lip blocks the west landing pose")


func test_dismount_checks_the_descent_from_the_live_seat() -> void:
	await _seat_rider()
	var west := _cat.to_global(_cat.stats.dismount_offset)
	var middle := _player.global_position.lerp(west, 0.5)
	# The rail is above a standing player's head and clear of both endpoints.
	var rail := Vector3(middle.x, 1.08, middle.z)
	_world.add_child(PlayerWorld.make_box(Vector3(0.08, 0.06, 0.12), rail))
	await wait_physics_frames(2)
	var choice: Variant = CatBoarding.landing(_cat, _player)
	assert_not_null(choice)
	assert_ne(choice, west, "the rider would pass through the rail on descent")


func test_beat_a_blocked_flank_by_using_the_other_one() -> void:
	var middle := _player.global_position.lerp(_cat.seat_transform().origin, 0.5)
	var wall := Vector3(0.6, 0.9, middle.z)
	_world.add_child(PlayerWorld.make_box(Vector3(0.2, 1.8, 0.2), wall))
	assert_true(_cat.attach_rider(_player))
	_cat.place_rider(0.5)
	assert_lt(_cat.to_local(_player.global_position).x, -0.45)
	await wait_physics_frames(28)
	assert_true(_cat.rider_seated)


func test_both_vaults_blocked_with_clear_start_and_seat() -> void:
	var middle := _player.global_position.lerp(_cat.seat_transform().origin, 0.5)
	_world.add_child(PlayerWorld.make_box(Vector3(3.0, 0.12, 0.09), Vector3(0, 1.14, middle.z)))
	assert_false(_cat.attach_rider(_player))
	assert_null(_player.mount)
	assert_eq(_player.collision_layer, 2)


func test_scenery_moving_into_the_climb_aborts_at_the_last_clear_pose() -> void:
	assert_true(_cat.attach_rider(_player))
	var middle := _player.global_position.lerp(_cat.seat_transform().origin, 0.5)
	_world.add_child(PlayerWorld.make_box(Vector3(3.0, 0.12, 0.09), Vector3(0, 1.14, middle.z)))
	await wait_physics_frames(32)
	assert_null(_cat.rider)
	assert_false(_cat.rider_seated)
	assert_null(_player.mount)
	assert_eq(_player.collision_layer, 2)
	assert_gt(_player.global_position.z, middle.z, "did not snap through the blocked vault")


func test_knockoff_during_the_climb_starts_from_the_actual_rider_pose() -> void:
	assert_true(_cat.attach_rider(_player))
	_cat.place_rider(0.29)
	var before := _player.global_position
	assert_gt(before.distance_to(_cat.seat_transform().origin), 0.2)
	_cat.eject_rider(Vector3.RIGHT)
	assert_null(_player.mount)
	assert_eq(_player.collision_layer, 2)
	assert_eq(_player.global_position, before, "do not teleport to the saddle through scenery")
	assert_gt(_player.velocity.x, 0.0)
