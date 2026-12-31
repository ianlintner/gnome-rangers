class_name GladeFoot
extends RefCounted
## Two-link leg solve on the imported skeleton. No root motion or gameplay collider edits.
## Coordinates for the solve are in the unscaled rig; contacts are stored in world metres.

var _skin: Skeleton3D
var _thigh: int
var _shin: int
var _ankle: int
var _toe: int
var _side: float
var _upper: float
var _lower: float
var _boot: Basis
var _offset: Vector3
var _contact := Vector3.INF
var _swing := false
var _push := Vector3.ZERO
var _launch := 0.0


func _init(skin: Skeleton3D, toe: int, side: float) -> void:
	_skin = skin
	_side = side
	_toe = toe
	_ankle = skin.get_bone_parent(_toe)
	_shin = skin.get_bone_parent(_ankle)
	_thigh = skin.get_bone_parent(_shin)
	_upper = _at(_thigh).distance_to(_at(_shin))
	_lower = _at(_shin).distance_to(_at(_ankle))
	_boot = skin.get_bone_global_pose(_ankle).basis
	_offset = _at(_toe) - _at(_ankle)


func _at(bone: int) -> Vector3:
	return _skin.get_bone_global_pose(bone).origin


func reset() -> void:
	_contact = Vector3.INF
	_swing = false
	_push = Vector3.ZERO


func brace(toe: Vector3, weight := 1.0) -> void:
	_plant(toe, weight)


func step(mob: Node3D, phase: float, size: float, weight: float) -> void:
	# Phase follows signed distance. Reverse it on a change of direction so
	# the lifted leg retraces its step rather than popping to the other side.
	var u := fposmod(phase + (0.5 if _side > 0.0 else 0.0), 1.0)
	var lifting := u >= 0.5
	var t := 2.0 * (u - 0.5) if lifting else 2.0 * u
	var stride := smoothstep(0.0, 1.0, t) if lifting else 1.0 - t
	var x := size * (_side * 0.6 + (stride - 0.5) * 0.76)
	var z := size * (-0.62 if _side < 0.0 else 0.32)
	var target := mob.to_global(Vector3(x, 0.024, z))
	if lifting:
		# Preserve the last pivot as we toe off on a curve. Unwind its offset
		# over the swing; no rotation of the actor or its guard is needed.
		if not _swing and _contact != Vector3.INF:
			_push = _contact - target
			_launch = t
		target += _push * (1.0 - smoothstep(0.0, 0.4, absf(t - _launch)))
		target.y += size * 0.32 * sin(PI * t)
	elif _swing or _contact == Vector3.INF:
		_contact = target
	_swing = lifting
	_plant(target if lifting else _contact, weight)


func _plant(toe: Vector3, weight: float) -> void:
	# Blend local joint rotations, never bone lengths or global transforms.
	var original: Array[Quaternion] = []
	if weight < 1.0:
		for bone: int in [_thigh, _shin, _ankle]:
			original.append(_skin.get_bone_pose_rotation(bone))
	var hip := _at(_thigh)
	var wanted := _skin.to_local(toe) - _offset - hip
	var axis := wanted.normalized()
	var distance := clampf(wanted.length(), absf(_upper - _lower) + 0.001, _upper + _lower - 0.001)
	# Keep both links rigid and the knee bending forward, including when the
	# sampled leg is almost straight. Clamp unreachable targets, never stretch.
	var along := (_upper * _upper - _lower * _lower + distance * distance) / (2.0 * distance)
	var bend := Vector3(-0.18 * _side, 0.0, 1.0).slide(axis).normalized()
	var knee := axis * along + bend * sqrt(maxf(0.0, _upper * _upper - along * along))
	_turn(_thigh, _shin, knee)
	_turn(_shin, _ankle, axis * distance - knee)
	var foot := _skin.get_bone_global_pose(_ankle)
	foot.basis = _boot
	_skin.set_bone_global_pose(_ankle, foot)
	if weight < 1.0:
		var i := 0
		for bone: int in [_thigh, _shin, _ankle]:
			var solved := _skin.get_bone_pose_rotation(bone)
			_skin.set_bone_pose_rotation(bone, original[i].slerp(solved, weight))
			i += 1


func _turn(joint: int, child: int, toward: Vector3) -> void:
	var pose := _skin.get_bone_global_pose(joint)
	var from := (_at(child) - pose.origin).normalized()
	pose.basis = Basis(Quaternion(from, toward.normalized())) * pose.basis
	_skin.set_bone_global_pose(joint, pose)
