class_name GrukkAnimOverlays
extends RefCounted
## Grukk-only procedural combat overlays layered onto GLB-anchored clips:
## roar chest-arch, heavy slam impact, horizontal sweep, fast Phase 2 combo cleave,
## symmetric 3-stage two-handed grab (open -> reach -> clamp), stomp lift, and leap arc.


static func apply_roar(clip: Animation, skeleton: Skeleton3D) -> void:
	var sp_ti: int = find_track(clip, "Spine", Animation.TYPE_ROTATION_3D)
	var ch_ti: int = find_track(clip, "Chest", Animation.TYPE_ROTATION_3D)
	var nk_ti: int = find_track(clip, "Neck", Animation.TYPE_ROTATION_3D)
	if sp_ti < 0:
		return
	for ki: int in range(clip.track_get_key_count(sp_ti)):
		var t: float = clip.track_get_key_time(sp_ti, ki)
		var arch: float = _bell(t, 0.20, 0.50, 1.08, 1.42)
		if arch > 0.001:
			rot_skel(clip, sp_ti, ki, skeleton, "Spine", -0.16 * arch)
			rot_skel(clip, ch_ti, ki, skeleton, "Chest", -0.18 * arch)
			rot_skel(clip, nk_ti, ki, skeleton, "Neck", -0.22 * arch)


static func apply_slam_smash(
	clip: Animation,
	idle: Animation,
	skeleton: Skeleton3D,
	motion_scale: float,
	times: Array[float],
	hip_lunge_z: float,
	hip_drop_y: float
) -> void:
	var hp_ti: int = find_track(clip, "Hips", Animation.TYPE_POSITION_3D)
	var sp_ti: int = find_track(clip, "Spine", Animation.TYPE_ROTATION_3D)
	var ch_ti: int = find_track(clip, "Chest", Animation.TYPE_ROTATION_3D)
	var nk_ti: int = find_track(clip, "Neck", Animation.TYPE_ROTATION_3D)
	var ru_ti: int = find_track(clip, "RightUpperArm", Animation.TYPE_ROTATION_3D)
	var lu_ti: int = find_track(clip, "LeftUpperArm", Animation.TYPE_ROTATION_3D)
	if sp_ti < 0:
		return
	var unwind_bones: Array[String] = [
		"Hips",
		"Spine",
		"Chest",
		"UpperChest",
		"Neck",
		"Head",
		"RightShoulder",
		"RightUpperArm",
		"RightLowerArm",
		"LeftShoulder",
		"LeftUpperArm",
		"LeftLowerArm",
	]
	var unwind: Array[Array] = _collect_idle_targets(clip, idle, unwind_bones)
	for ki: int in range(clip.track_get_key_count(sp_ti)):
		var t: float = clip.track_get_key_time(sp_ti, ki)
		var w: float = _bell(t, times[0], times[1], times[2], times[3])
		if w <= 0.001:
			continue
		for pair: Array in unwind:
			var ti: int = int(pair[0])
			if ki < clip.track_get_key_count(ti):
				var cur: Quaternion = clip.track_get_key_value(ti, ki) as Quaternion
				var tgt: Quaternion = pair[1] as Quaternion
				clip.track_set_key_value(ti, ki, cur.slerp(tgt, 0.92 * w).normalized())
		rot_skel(clip, sp_ti, ki, skeleton, "Spine", 0.36 * w)
		rot_skel(clip, ch_ti, ki, skeleton, "Chest", 0.28 * w)
		rot_skel(clip, nk_ti, ki, skeleton, "Neck", -0.30 * w)
		rot_skel(clip, ru_ti, ki, skeleton, "RightUpperArm", -0.42 * w)
		rot_skel(clip, lu_ti, ki, skeleton, "LeftUpperArm", -0.26 * w)
		if hp_ti >= 0 and ki < clip.track_get_key_count(hp_ti):
			var pos: Vector3 = clip.track_get_key_value(hp_ti, ki) as Vector3
			pos.z += (hip_lunge_z * w) / motion_scale
			pos.y -= (hip_drop_y * w) / motion_scale
			clip.track_set_key_value(hp_ti, ki, pos)


static func apply_horizontal_swing(
	clip: Animation,
	skeleton: Skeleton3D,
	motion_scale: float,
	coil_times: Array[float],
	strike_times: Array[float],
	dir_sign: float
) -> void:
	# dir_sign = +1.0: right arm sweeps right-to-left; -1.0: left arm sweeps left-to-right.
	var hp_ti: int = find_track(clip, "Hips", Animation.TYPE_POSITION_3D)
	var sp_ti: int = find_track(clip, "Spine", Animation.TYPE_ROTATION_3D)
	var ch_ti: int = find_track(clip, "Chest", Animation.TYPE_ROTATION_3D)
	var hd_ti: int = find_track(clip, "Head", Animation.TYPE_ROTATION_3D)
	var main_u: String = "RightUpperArm" if dir_sign > 0.0 else "LeftUpperArm"
	var main_l: String = "RightLowerArm" if dir_sign > 0.0 else "LeftLowerArm"
	var off_u: String = "LeftUpperArm" if dir_sign > 0.0 else "RightUpperArm"
	var mu_ti: int = find_track(clip, main_u, Animation.TYPE_ROTATION_3D)
	var ml_ti: int = find_track(clip, main_l, Animation.TYPE_ROTATION_3D)
	var ou_ti: int = find_track(clip, off_u, Animation.TYPE_ROTATION_3D)
	if sp_ti < 0:
		return
	var f_span: float = maxf(strike_times[2] - strike_times[1], 0.01)
	for ki: int in range(clip.track_get_key_count(sp_ti)):
		var t: float = clip.track_get_key_time(sp_ti, ki)
		var c: float = _bell(t, coil_times[0], coil_times[1], coil_times[2], coil_times[3])
		var s: float = _bell(t, strike_times[0], strike_times[1], strike_times[2], strike_times[3])
		if c <= 0.001 and s <= 0.001:
			continue
		var f: float = s * clampf((t - strike_times[1]) / f_span, 0.0, 1.0)
		var sp_y: float = dir_sign * (-0.34 * c + 0.30 * s + 0.16 * f)
		var ch_y: float = dir_sign * (-0.28 * c + 0.24 * s + 0.14 * f)
		var hd_y: float = dir_sign * (0.48 * c - 0.46 * s - 0.22 * f)
		var mu_y: float = dir_sign * (-1.05 * c + 0.42 * s + 0.62 * f)
		var sp_d: Basis = yaw_pitch(sp_y, 0.14 * c + 0.26 * s)
		var ch_d: Basis = yaw_pitch(ch_y, 0.10 * c + 0.20 * s)
		var hd_d: Basis = yaw_pitch(hd_y, -0.18 * s)
		var mu_d: Basis = yaw_pitch(mu_y, -1.18 * c - 1.35 * s)
		var ml_d: Basis = Basis(Vector3.UP, dir_sign * (0.42 * c + 0.28 * s + 0.20 * f))
		var ou_d: Basis = yaw_pitch(dir_sign * (0.40 * c - 0.48 * s), -0.52 * c - 0.28 * s)
		rot_basis(clip, sp_ti, ki, skeleton, "Spine", sp_d)
		rot_basis(clip, ch_ti, ki, skeleton, "Chest", ch_d)
		rot_basis(clip, hd_ti, ki, skeleton, "Head", hd_d)
		rot_basis(clip, mu_ti, ki, skeleton, main_u, mu_d)
		rot_basis(clip, ml_ti, ki, skeleton, main_l, ml_d)
		rot_basis(clip, ou_ti, ki, skeleton, off_u, ou_d)
		if hp_ti >= 0 and ki < clip.track_get_key_count(hp_ti):
			var pos: Vector3 = clip.track_get_key_value(hp_ti, ki) as Vector3
			pos.y -= (0.16 * c + 0.24 * s) / motion_scale
			pos.z += (-0.12 * c + 0.44 * s) / motion_scale
			clip.track_set_key_value(hp_ti, ki, pos)


static func apply_grab(clip: Animation, skeleton: Skeleton3D, motion_scale: float) -> void:
	var hp_ti: int = find_track(clip, "Hips", Animation.TYPE_POSITION_3D)
	var sp_ti: int = find_track(clip, "Spine", Animation.TYPE_ROTATION_3D)
	var ch_ti: int = find_track(clip, "Chest", Animation.TYPE_ROTATION_3D)
	var nk_ti: int = find_track(clip, "Neck", Animation.TYPE_ROTATION_3D)
	var ru_ti: int = find_track(clip, "RightUpperArm", Animation.TYPE_ROTATION_3D)
	var lu_ti: int = find_track(clip, "LeftUpperArm", Animation.TYPE_ROTATION_3D)
	var rl_ti: int = find_track(clip, "RightLowerArm", Animation.TYPE_ROTATION_3D)
	var ll_ti: int = find_track(clip, "LeftLowerArm", Animation.TYPE_ROTATION_3D)
	if sp_ti < 0:
		return
	for ki: int in range(clip.track_get_key_count(sp_ti)):
		var t: float = clip.track_get_key_time(sp_ti, ki)
		var op: float = _bell(t, 0.05, 0.36, 0.52, 0.66)
		var lg: float = _bell(t, 0.54, 0.70, 0.86, 1.28)
		var cl: float = _bell(t, 0.82, 0.96, 1.12, 1.38)
		if op <= 0.001 and lg <= 0.001 and cl <= 0.001:
			continue
		var sq: float = minf(1.0, op + lg + cl)
		var sp_d: Basis = yaw_pitch(0.16 * sq, -0.04 * op + 0.28 * lg + 0.14 * cl)
		var ch_d: Basis = yaw_pitch(0.14 * sq, -0.04 * op + 0.18 * lg + 0.10 * cl)
		var nk_d: Basis = yaw_pitch(-0.24 * sq, 0.04 * op - 0.24 * lg - 0.14 * cl)
		var ru_d: Basis = yaw_pitch(
			-0.84 * op + 0.26 * lg + 0.44 * cl, -1.52 * op - 1.48 * lg - 0.56 * cl
		)
		var lu_d: Basis = yaw_pitch(
			0.86 * op - 0.22 * lg - 0.44 * cl, -0.72 * op - 0.72 * lg - 0.26 * cl
		)
		var rl_d: Basis = Basis(Vector3.UP, 0.12 * op + 0.32 * lg + 0.82 * cl)
		var ll_d: Basis = Basis(Vector3.UP, -0.12 * op - 0.32 * lg - 0.82 * cl)
		rot_basis(clip, sp_ti, ki, skeleton, "Spine", sp_d)
		rot_basis(clip, ch_ti, ki, skeleton, "Chest", ch_d)
		rot_basis(clip, nk_ti, ki, skeleton, "Neck", nk_d)
		rot_basis(clip, ru_ti, ki, skeleton, "RightUpperArm", ru_d)
		rot_basis(clip, lu_ti, ki, skeleton, "LeftUpperArm", lu_d)
		rot_basis(clip, rl_ti, ki, skeleton, "RightLowerArm", rl_d)
		rot_basis(clip, ll_ti, ki, skeleton, "LeftLowerArm", ll_d)
		if hp_ti >= 0 and ki < clip.track_get_key_count(hp_ti):
			var pos: Vector3 = clip.track_get_key_value(hp_ti, ki) as Vector3
			pos.y -= (0.14 * op + 0.26 * lg + 0.14 * cl) / motion_scale
			pos.z += (-0.16 * op + 0.62 * lg - 0.18 * cl) / motion_scale
			clip.track_set_key_value(hp_ti, ki, pos)


static func apply_stomp(clip: Animation, skeleton: Skeleton3D, motion_scale: float) -> void:
	var ru_ti: int = find_track(clip, "RightUpperLeg", Animation.TYPE_ROTATION_3D)
	var rl_ti: int = find_track(clip, "RightLowerLeg", Animation.TYPE_ROTATION_3D)
	var sp_ti: int = find_track(clip, "Spine", Animation.TYPE_ROTATION_3D)
	var hp_ti: int = find_track(clip, "Hips", Animation.TYPE_POSITION_3D)
	if ru_ti < 0 or rl_ti < 0:
		return
	for ki: int in range(clip.track_get_key_count(ru_ti)):
		var t: float = clip.track_get_key_time(ru_ti, ki)
		var lift: float = _bell(t, 0.05, 0.52, 0.56, 0.68)
		var impact: float = _bell(t, 0.63, 0.74, 0.78, 1.08)
		if lift > 0.001:
			rot_skel(clip, ru_ti, ki, skeleton, "RightUpperLeg", -1.25 * lift)
			rot_skel(clip, rl_ti, ki, skeleton, "RightLowerLeg", 1.35 * lift)
		if sp_ti >= 0 and ki < clip.track_get_key_count(sp_ti):
			var pitch: float = -0.20 * lift + 0.28 * impact
			if absf(pitch) > 0.001:
				rot_skel(clip, sp_ti, ki, skeleton, "Spine", pitch)
		if hp_ti >= 0 and ki < clip.track_get_key_count(hp_ti) and impact > 0.001:
			var pos: Vector3 = clip.track_get_key_value(hp_ti, ki) as Vector3
			pos.y -= (0.24 * impact) / motion_scale
			clip.track_set_key_value(hp_ti, ki, pos)


static func apply_leap(
	clip: Animation, idle: Animation, skeleton: Skeleton3D, motion_scale: float
) -> void:
	var hp_ti: int = find_track(clip, "Hips", Animation.TYPE_POSITION_3D)
	if hp_ti < 0:
		return
	var lu_ti: int = find_track(clip, "LeftUpperLeg", Animation.TYPE_ROTATION_3D)
	var ll_ti: int = find_track(clip, "LeftLowerLeg", Animation.TYPE_ROTATION_3D)
	var ru_ti: int = find_track(clip, "RightUpperLeg", Animation.TYPE_ROTATION_3D)
	var rl_ti: int = find_track(clip, "RightLowerLeg", Animation.TYPE_ROTATION_3D)
	for ki: int in range(clip.track_get_key_count(hp_ti)):
		var t: float = clip.track_get_key_time(hp_ti, ki)
		var pos: Vector3 = clip.track_get_key_value(hp_ti, ki) as Vector3
		pos.y += _leap_y_meters(t) / motion_scale
		pos.z += _leap_z_meters(t) / motion_scale
		clip.track_set_key_value(hp_ti, ki, pos)
		var tuck: float = sin(((t - 0.26) / 0.58) * PI) if t > 0.26 and t < 0.84 else 0.0
		if tuck > 0.001:
			rot_skel(clip, lu_ti, ki, skeleton, "LeftUpperLeg", -0.68 * tuck)
			rot_skel(clip, ru_ti, ki, skeleton, "RightUpperLeg", -0.68 * tuck)
			rot_skel(clip, ll_ti, ki, skeleton, "LeftLowerLeg", 1.00 * tuck)
			rot_skel(clip, rl_ti, ki, skeleton, "RightLowerLeg", 1.00 * tuck)
	apply_slam_smash(clip, idle, skeleton, motion_scale, [0.74, 0.88, 1.08, 1.34], 0.0, 0.16)


static func yaw_pitch(yaw: float, pitch: float) -> Basis:
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)


static func find_track(anim: Animation, bone: String, track_type: int) -> int:
	if anim == null:
		return -1
	for ti: int in range(anim.get_track_count()):
		if anim.track_get_type(ti) == track_type and bone_name(anim.track_get_path(ti)) == bone:
			return ti
	return -1


static func bone_name(path: NodePath) -> String:
	var text: String = String(path)
	var colon: int = text.find(":")
	return text.substr(colon + 1) if colon >= 0 else text


static func rot_skel(
	clip: Animation, ti: int, ki: int, skeleton: Skeleton3D, bone: String, pitch: float
) -> void:
	rot_basis(clip, ti, ki, skeleton, bone, Basis(Vector3.RIGHT, pitch))


static func rot_basis(
	clip: Animation, ti: int, ki: int, skeleton: Skeleton3D, bone: String, world_delta: Basis
) -> void:
	if ti < 0 or ki >= clip.track_get_key_count(ti):
		return
	var bone_idx: int = skeleton.find_bone(bone)
	if bone_idx < 0:
		return
	var parent_idx: int = skeleton.get_bone_parent(bone_idx)
	var parent_basis: Basis = (
		skeleton.get_bone_global_rest(parent_idx).basis if parent_idx >= 0 else Basis.IDENTITY
	)
	var delta_local: Basis = parent_basis.inverse() * world_delta * parent_basis
	var cur_rot: Quaternion = clip.track_get_key_value(ti, ki) as Quaternion
	var next_rot: Quaternion = (delta_local * Basis(cur_rot)).get_rotation_quaternion().normalized()
	clip.track_set_key_value(ti, ki, next_rot)


static func _collect_idle_targets(
	clip: Animation, idle: Animation, bones: Array[String]
) -> Array[Array]:
	var out: Array[Array] = []
	if idle == null:
		return out
	for bone: String in bones:
		var dst_ti: int = find_track(clip, bone, Animation.TYPE_ROTATION_3D)
		var idle_ti: int = find_track(idle, bone, Animation.TYPE_ROTATION_3D)
		if dst_ti >= 0 and idle_ti >= 0:
			out.append([dst_ti, idle.rotation_track_interpolate(idle_ti, 0.0).normalized()])
	return out


static func _bell(t: float, a: float, b: float, c: float, d: float) -> float:
	if t <= a or t >= d:
		return 0.0
	if t < b:
		return smoothstep(a, b, t)
	if t <= c:
		return 1.0
	return 1.0 - smoothstep(c, d, t)


static func _leap_y_meters(t: float) -> float:
	if t < 0.25:
		return -0.32 * smoothstep(0.0, 0.22, t)
	if t < 0.86:
		var s: float = sin(((t - 0.25) / 0.61) * PI)
		return s * 0.84 - 0.16 * (1.0 - s)
	if t < 1.04:
		return -0.28 * smoothstep(0.86, 0.94, t)
	return -0.28 * (1.0 - smoothstep(1.04, 1.36, t))


static func _leap_z_meters(t: float) -> float:
	if t < 0.25:
		return -0.16 * smoothstep(0.0, 0.25, t)
	if t < 0.90:
		return lerpf(-0.16, 0.48, smoothstep(0.25, 0.88, t))
	if t < 1.08:
		return 0.48
	return 0.48 * (1.0 - smoothstep(1.08, 1.36, t))
