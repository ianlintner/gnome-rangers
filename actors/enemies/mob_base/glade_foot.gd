class_name GladeFoot
extends RefCounted
## Two-link leg solve on the imported skeleton. No root motion or gameplay collider edits.
## Coordinates for the solve are in the unscaled rig; contacts are stored in world metres.

var push_off := 0.0

var _skin: Skeleton3D
var _thigh: int
var _shin: int
var _ankle: int
var _toe: int
var _side: float
var _upper: float
var _lower: float
var _reach: float
var _boot: Basis
var _toecap: Basis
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
	_reach = _upper + _lower - 0.001
	_boot = skin.get_bone_global_pose(_ankle).basis
	_toecap = skin.get_bone_global_pose(_toe).basis
	_offset = _at(_toe) - _at(_ankle)


func roll_toes(ground: float) -> void:
	var pose := _skin.get_bone_global_pose(_toe)
	var height := _skin.to_global(pose.origin).y - ground
	var flex := 1.0 - smoothstep(clearance(), _skin.global_basis.get_scale().x * 1.05, height)
	if flex <= 0.0:
		return
	var up := (pose.basis * _toecap.inverse()).y.normalized()
	var turn := Quaternion(up, Vector3.UP)
	pose.basis = Basis(Quaternion.IDENTITY.slerp(turn, flex)) * pose.basis
	_skin.set_bone_global_pose(_toe, pose)


func _at(bone: int) -> Vector3:
	return _skin.get_bone_global_pose(bone).origin


func clearance() -> float:
	# The idle take places the marker higher inside the turned-out right shoe.
	return 0.024 if _side < 0.0 else minf(0.058, 0.137 * _skin.global_basis.get_scale().x)


func reset() -> void:
	push_off = 0.0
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
	var target := mob.to_global(Vector3(x, clearance(), z))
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


func balance(toe: Vector3) -> Vector3:
	# Shift only the visual root, and only by the distance the planted
	# leg still cannot reach after rolling the heel.
	var goal := _skin.to_local(toe) - _at(_thigh)
	var ankle := goal - _heel_rotation(goal) * _offset
	var excess := ankle - ankle.limit_length(_reach)
	return _skin.global_basis * excess


func _heel_rotation(goal: Vector3) -> Basis:
	if goal.distance_to(_offset) <= _reach:
		return Basis.IDENTITY
	# The back boot rolls onto its toe as the body leans forward. Use the
	# smallest angle that puts the ankle within reach, never hyperextend.
	var pivot := _offset.cross(goal).normalized()
	if pivot.is_zero_approx():
		return Basis.IDENTITY
	var adjacent := goal.length_squared() + _offset.length_squared() - _reach * _reach
	var cosine := adjacent / (2.0 * goal.length() * _offset.length())
	var roll := _offset.angle_to(goal) - acos(clampf(cosine, -1.0, 1.0))
	return Basis(pivot, clampf(roll, 0.0, 0.12 + 0.69 * push_off if _side < 0.0 else 0.06))


func recover(anchor: Vector3, weight: float) -> void:
	# Blend the toe in world space, not the knee joint in isolation: rotating
	# an entire chain can arc the boot through the floor during release.
	var sampled := _skin.to_global(_at(_toe))
	sampled.y = maxf(anchor.y, sampled.y)
	var foot := _skin.get_bone_global_pose(_ankle).basis
	var roll := _heel_rotation(_skin.to_local(anchor) - _at(_thigh))
	var turn := (foot * _boot.inverse()).orthonormalized().slerp(roll, weight)
	_plant(sampled.lerp(anchor, weight), 1.0, turn)


func _plant(toe: Vector3, weight: float, turn := Basis.IDENTITY) -> void:
	# Blend local joint rotations, never bone lengths or global transforms.
	var original: Array[Quaternion] = []
	if weight < 1.0:
		for bone: int in [_thigh, _shin, _ankle]:
			original.append(_skin.get_bone_pose_rotation(bone))
	var hip := _at(_thigh)
	var target := _skin.to_local(toe) - hip
	var heel := _heel_rotation(target) if turn == Basis.IDENTITY else turn
	var wanted := target - heel * _offset
	var axis := wanted.normalized()
	var distance := clampf(wanted.length(), absf(_upper - _lower) + 0.001, _reach)
	# Keep both links rigid and the knee bending forward, including when the
	# sampled leg is almost straight. Clamp unreachable targets, never stretch.
	var along := (_upper * _upper - _lower * _lower + distance * distance) / (2.0 * distance)
	var bend := Vector3(-0.18 * _side, 0.0, 1.0).slide(axis).normalized()
	var knee := axis * along + bend * sqrt(maxf(0.0, _upper * _upper - along * along))
	_turn(_thigh, _shin, knee)
	_turn(_shin, _ankle, axis * distance - knee)
	var foot := _skin.get_bone_global_pose(_ankle)
	foot.basis = heel * _boot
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
