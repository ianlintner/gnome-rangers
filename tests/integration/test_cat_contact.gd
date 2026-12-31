extends GutTest
## Contact at the end of a whistle, while climbing aboard, and when riding into cover.

var _world: Node3D
var _player: Player
var _cat: CatMount


func before_each() -> void:
	_world = MountWorld.make_nav_floor()
	add_child_autofree(_world)
	_player = PlayerWorld.make_player()
	_world.add_child(_player)
	_cat = MountWorld.make_cat(Vector3(0, 0, -15))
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


func test_call_brakes_before_running_over_the_ranger() -> void:
	await _tap(&"call_mount")
	var nearest: float = INF
	for frame: int in 180:
		await wait_physics_frames(1)
		nearest = minf(nearest, _player.global_position.distance_to(_cat.global_position))
	assert_eq(_cat.state_machine.current_state_name, &"Idle")
	assert_true(_cat.can_be_mounted_by(_player))
	assert_gt(nearest, _cat.stats.call_stop_distance - 0.08, "keep muzzle off the player")


func test_dismount_on_clear_side_when_wall_blocks_the_landing() -> void:
	_cat.global_position = Vector3(1.35, 0, 0)
	await wait_physics_frames(2)
	await _tap(&"interact")
	await wait_physics_frames(30)
	assert_true(_cat.rider_seated)
	_world.add_child(PlayerWorld.make_box(Vector3(1.2, 3, 4), Vector3(0.25, 1.5, 0)))
	await wait_physics_frames(3)
	await _tap(&"interact")
	assert_null(_player.mount)
	assert_gt(_cat.to_local(_player.global_position).x, 0.8, "step down on the clear flank")


func test_mounted_nose_stops_before_wall() -> void:
	_cat.global_position = Vector3(1.35, 0, 0)
	_world.add_child(PlayerWorld.make_box(Vector3(6, 3, 1), Vector3(0, 1.5, -6.5)))
	await wait_physics_frames(2)
	await _tap(&"interact")
	await wait_physics_frames(30)
	assert_true(_cat.rider_seated)
	Input.action_press(&"move_forward")
	await wait_physics_frames(95)
	assert_lt(_cat.global_position.z, -4.8, "reached the wall")
	var sk := _cat.model.find_child("Skeleton3D", true, false) as Skeleton3D
	var head: int = sk.find_bone("head")
	# The imported muzzle ends at model z=0.756, not at the capsule radius (0.30).
	var nose := Vector3(0.0, 0.82, 0.756)
	var pose := sk.get_bone_global_pose(head) * sk.get_bone_global_rest(head).affine_inverse()
	assert_gt(sk.to_global(pose * nose).z, -6.0, "head does not enter cover")


func test_gallop_keeps_skinned_pads_above_ground_and_makes_contact() -> void:
	_cat.global_position = Vector3(1.35, 0, 0)
	await wait_physics_frames(2)
	await _tap(&"interact")
	await wait_physics_frames(30)
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	await wait_physics_frames(36)
	assert_eq(_cat.state_machine.current_state_name, &"Gallop")
	var sk := _cat.model.find_child("Skeleton3D", true, false) as Skeleton3D
	var body := sk.get_node("Cat") as MeshInstance3D
	var mesh: Array = body.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var pads := PackedInt32Array()
	for index: int in points.size():
		if points[index].y < 0.04 and points[index].z >= -0.55:
			pads.append(index)
	var saddle := sk.find_bone(CatMount.SADDLE_BONE)
	var blanket := sk.get_node("SaddlePad/Blanket") as MeshInstance3D
	var pad := sk.get_node("SaddlePad") as BoneAttachment3D
	var faces := _back_faces(mesh)
	var high := -INF
	var bottom := INF
	var drift := 0.0
	var low: float = INF
	var contacts: int = 0
	var peak: float = 0.0
	for frame: int in 40:
		await wait_physics_frames(1)
		var socket := sk.get_bone_global_pose(saddle).origin
		high = maxf(high, socket.y)
		bottom = minf(bottom, socket.y)
		var anchor := pad.global_position
		drift = maxf(drift, anchor.distance_to(sk.global_transform * socket))
		if frame % 5 == 0:
			assert_true(
				_fits_back(sk, body, blanket, mesh, faces),
				"skinned blanket fit at frame %d" % frame
			)
		var lowest: float = _lowest_pad(sk, body.skin, mesh, pads)
		low = minf(low, lowest)
		peak = maxf(peak, lowest)
		if lowest < 0.035:
			contacts += 1
	assert_gt(low, -0.02, "no buried feet")
	assert_gt(contacts, 12, "contact, not permanent flight")
	assert_gt(peak, 0.025, "gallop includes suspension; not a static planted pose")
	print("gallop saddle travel ", high - bottom, " drift ", drift)
	assert_gt(high - bottom, 0.015, "saddle follows an animated gallop")
	assert_lt(drift, 0.005, "pad follows the live socket, not the rest pose")
	# Negative controls: the socket is still tracked perfectly in both cases.
	var original := blanket.transform
	for offset: float in [-0.06, 0.06]:
		blanket.transform = original.translated_local(Vector3.UP * offset)
		assert_false(_fits_back(sk, body, blanket, mesh, faces), "sunken or floating pad")
	blanket.transform = original


# Headless has no GPU skinning: apply the actual four skin influences of each pad vertex.
func _lowest_pad(sk: Skeleton3D, skin: Skin, mesh: Array, pads: PackedInt32Array) -> float:
	var transforms: Array[Transform3D] = []
	for bind: int in skin.get_bind_count():
		var bone: int = sk.find_bone(skin.get_bind_name(bind))
		var pose := sk.global_transform * sk.get_bone_global_pose(bone)
		transforms.append(pose * skin.get_bind_pose(bind))
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = mesh[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = mesh[Mesh.ARRAY_WEIGHTS]
	var low: float = INF
	for index: int in pads:
		var height: float = 0.0
		for influence: int in 4:
			var slot: int = index * 4 + influence
			height += weights[slot] * (transforms[bones[slot]] * points[index]).y
		low = minf(low, height)
	return low


func test_rider_straddles_the_back_with_boot_room_behind_the_shoulders() -> void:
	_cat.global_position = Vector3(0, 0, -1.35)
	_cat.rotation.y = PI
	await wait_physics_frames(2)
	await _tap(&"interact")
	var flank: float = 0.0
	for frame: int in 25:
		await wait_physics_frames(1)
		var relative := _cat.to_local(_player.global_position)
		if relative.z < -0.4 and relative.z > -0.9:
			flank = maxf(flank, absf(relative.x))
	assert_gt(flank, 0.45, "climb beside the head, not through it")
	assert_true(_cat.rider_seated)
	var rig := _player.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var hips := _joint(rig, "Hips")
	assert_between(hips.z, 0.08, 0.22, "pelvis behind the withers")
	assert_between(hips.y, 1.05, 1.15, "sit on top of the saddle, not floating above")
	for side: String in ["Left", "Right"]:
		var foot := _joint(rig, side + "Foot")
		assert_gt(foot.z, -0.08, "boot clear of front shoulder")
		assert_gt(foot.y, 0.90, "ankle outside the broad part of the flank")


func _joint(rig: Skeleton3D, bone: String) -> Vector3:
	var pose := rig.get_bone_global_pose(rig.find_bone(bone))
	return _cat.to_local(rig.to_global(pose.origin))


# Compare the actual blanket and deformed back, not the two attachment origins.
# Sample crown and flanks between the pommel and cantle in blanket space.
func _back_faces(mesh: Array) -> PackedInt32Array:
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var faces := PackedInt32Array()
	for index: int in range(0, ids.size(), 3):
		var p := points[ids[index]]
		if absf(p.x) < 0.26 and p.y > 0.62 and absf(p.z + 0.14) < 0.34:
			faces.append(ids[index])
			faces.append(ids[index + 1])
			faces.append(ids[index + 2])
	return faces


func _back_in_pad_space(
	sk: Skeleton3D, body: MeshInstance3D, pad: MeshInstance3D, mesh: Array, ids: PackedInt32Array
) -> PackedVector3Array:
	var transforms: Array[Transform3D] = []
	var basis := pad.global_transform.affine_inverse() * sk.global_transform
	for bind: int in body.skin.get_bind_count():
		var bone := sk.find_bone(body.skin.get_bind_name(bind))
		var pose := basis * sk.get_bone_global_pose(bone)
		transforms.append(pose * body.skin.get_bind_pose(bind))
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = mesh[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = mesh[Mesh.ARRAY_WEIGHTS]
	var seen := PackedByteArray()
	seen.resize(points.size())
	var deformed := PackedVector3Array()
	deformed.resize(points.size())
	for index: int in ids:
		if seen[index]:
			continue
		seen[index] = 1
		var pos := Vector3.ZERO
		for influence: int in 4:
			var slot := index * 4 + influence
			pos += weights[slot] * (transforms[bones[slot]] * points[index])
		deformed[index] = pos
	return deformed


func _surface(points: PackedVector3Array, ids: PackedInt32Array, origin: Vector3) -> float:
	var high := -INF
	for j: int in range(0, ids.size(), 3):
		var a := points[ids[j]]
		var b := points[ids[j + 1]]
		var c := points[ids[j + 2]]
		if origin.x < minf(a.x, minf(b.x, c.x)) or origin.x > maxf(a.x, maxf(b.x, c.x)):
			continue
		var hit: Variant = Geometry3D.ray_intersects_triangle(origin, Vector3.DOWN, a, b, c)
		if hit is Vector3:
			high = maxf(high, hit.y)
	return high


func _fits_back(
	sk: Skeleton3D, body: MeshInstance3D, pad: MeshInstance3D, mesh: Array, faces: PackedInt32Array
) -> bool:
	var cloth := pad.mesh.surface_get_arrays(0)
	var back := _back_in_pad_space(sk, body, pad, mesh, faces)
	# Signed thickness in metres. The raised cantle, centre and pommel sit
	# above the fur. Both rolled ends and the front hems must tuck into it.
	# Entries are (x across, z along, expected outer surface minus back).
	for sample: Vector3 in [
		Vector3(0.003, -0.100, 0.170),
		Vector3(-0.105, -0.040, 0.154),
		Vector3(0.105, -0.040, 0.136),
		Vector3(0.003, 0.020, 0.112),
		Vector3(-0.105, 0.080, 0.053),
		Vector3(0.105, 0.080, 0.039),
		Vector3(0.003, 0.147, 0.058),
		Vector3(-0.128, 0.147, -0.065),
		Vector3(0.128, 0.147, -0.095),
		Vector3(0.003, 0.179, -0.050),
		Vector3(0.003, -0.194, -0.020),
	]:
		var origin := Vector3(sample.x, 0.5, sample.y)
		var fur := _surface(back, faces, origin)
		var tack := _surface(cloth[Mesh.ARRAY_VERTEX], cloth[Mesh.ARRAY_INDEX], origin)
		var depth := tack - fur
		if not is_finite(depth) or absf(depth - sample.z) > 0.025 or depth * sample.z <= 0.0:
			return false
	return true
