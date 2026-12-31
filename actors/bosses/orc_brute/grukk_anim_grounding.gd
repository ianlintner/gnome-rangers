class_name GrukkAnimGrounding
extends RefCounted
## Grukk locomotion grounding, lateral sidestep strafe, stagger synthesis, and
## death arm/forearm floor articulation (zero hip/body lift).


static func apply_walk_posture(clip: Animation, idle: Animation, hips_idle: Vector3) -> void:
	if clip == null or idle == null:
		return
	var hp_ti: int = GrukkAnimOverlays.find_track(clip, "Hips", Animation.TYPE_POSITION_3D)
	if hp_ti >= 0:
		for ki: int in range(clip.track_get_key_count(hp_ti)):
			var pos: Vector3 = clip.track_get_key_value(hp_ti, ki) as Vector3
			pos.y = lerpf(pos.y, hips_idle.y, 0.60)
			clip.track_set_key_value(hp_ti, ki, pos)
	var weights: Dictionary = {
		"Spine": 0.54,
		"Chest": 0.54,
		"UpperChest": 0.48,
		"Neck": 0.48,
		"LeftUpperArm": 0.40,
		"RightUpperArm": 0.42,
	}
	for bone: String in weights.keys():
		var dst_ti: int = GrukkAnimOverlays.find_track(clip, bone, Animation.TYPE_ROTATION_3D)
		var idle_ti: int = GrukkAnimOverlays.find_track(idle, bone, Animation.TYPE_ROTATION_3D)
		if dst_ti < 0 or idle_ti < 0:
			continue
		var idle_rot: Quaternion = idle.rotation_track_interpolate(idle_ti, 0.0).normalized()
		var w: float = float(weights[bone])
		for ki: int in range(clip.track_get_key_count(dst_ti)):
			var cur: Quaternion = clip.track_get_key_value(dst_ti, ki) as Quaternion
			clip.track_set_key_value(dst_ti, ki, cur.slerp(idle_rot, w).normalized())


static func apply_strafe(
	clip: Animation, skeleton: Skeleton3D, motion_scale: float, side_sign: float
) -> void:
	# side_sign = +1.0: actor strafes LEFT (GLB +X); -1.0: actor strafes RIGHT (GLB -X).
	var hp_ti: int = GrukkAnimOverlays.find_track(clip, "Hips", Animation.TYPE_POSITION_3D)
	var hr_ti: int = GrukkAnimOverlays.find_track(clip, "Hips", Animation.TYPE_ROTATION_3D)
	var sp_ti: int = GrukkAnimOverlays.find_track(clip, "Spine", Animation.TYPE_ROTATION_3D)
	var ch_ti: int = GrukkAnimOverlays.find_track(clip, "Chest", Animation.TYPE_ROTATION_3D)
	var hd_ti: int = GrukkAnimOverlays.find_track(clip, "Head", Animation.TYPE_ROTATION_3D)
	var lu_ti: int = GrukkAnimOverlays.find_track(clip, "LeftUpperLeg", Animation.TYPE_ROTATION_3D)
	var ll_ti: int = GrukkAnimOverlays.find_track(clip, "LeftLowerLeg", Animation.TYPE_ROTATION_3D)
	var ru_ti: int = GrukkAnimOverlays.find_track(clip, "RightUpperLeg", Animation.TYPE_ROTATION_3D)
	var rl_ti: int = GrukkAnimOverlays.find_track(clip, "RightLowerLeg", Animation.TYPE_ROTATION_3D)
	var rot_t: int = Animation.TYPE_ROTATION_3D
	var rua_ti: int = GrukkAnimOverlays.find_track(clip, "RightUpperArm", rot_t)
	var lua_ti: int = GrukkAnimOverlays.find_track(clip, "LeftUpperArm", rot_t)
	var rla_ti: int = GrukkAnimOverlays.find_track(clip, "RightLowerArm", rot_t)
	var lla_ti: int = GrukkAnimOverlays.find_track(clip, "LeftLowerArm", rot_t)
	if lu_ti < 0 or ru_ti < 0 or clip.length <= 0.0:
		return
	for ki: int in range(clip.track_get_key_count(lu_ti)):
		var u: float = clip.track_get_key_time(lu_ti, ki) / clip.length
		var ph: float = TAU * u
		var s_ph: float = sin(ph)
		var lead_lift: float = pow(maxf(0.0, s_ph), 1.1)
		var trail_lift: float = pow(maxf(0.0, -s_ph), 1.1)
		var wide: float = 0.5 - 0.5 * cos(ph)
		var lead_lat: float = side_sign * (0.04 + 0.68 * wide + 0.14 * lead_lift)
		var trail_lat: float = side_sign * (-0.04 - 0.50 * wide + 0.14 * trail_lift)
		var l_lat: float = lead_lat if side_sign > 0.0 else trail_lat
		var r_lat: float = trail_lat if side_sign > 0.0 else lead_lat
		var l_lift: float = lead_lift if side_sign > 0.0 else trail_lift
		var r_lift: float = trail_lift if side_sign > 0.0 else lead_lift
		var lu_d: Basis = Basis(Vector3.BACK, l_lat) * Basis(Vector3.RIGHT, -0.32 * l_lift + 0.22)
		var ru_d: Basis = Basis(Vector3.BACK, r_lat) * Basis(Vector3.RIGHT, -0.32 * r_lift - 0.44)
		GrukkAnimOverlays.rot_basis(clip, hr_ti, ki, skeleton, "Hips", Basis(Vector3.UP, 0.28))
		GrukkAnimOverlays.rot_basis(clip, lu_ti, ki, skeleton, "LeftUpperLeg", lu_d)
		GrukkAnimOverlays.rot_skel(clip, ll_ti, ki, skeleton, "LeftLowerLeg", 0.52 * l_lift)
		GrukkAnimOverlays.rot_basis(clip, ru_ti, ki, skeleton, "RightUpperLeg", ru_d)
		GrukkAnimOverlays.rot_skel(clip, rl_ti, ki, skeleton, "RightLowerLeg", 0.52 * r_lift)
		var sp_d: Basis = Basis(Vector3.RIGHT, 0.14) * Basis(Vector3.BACK, -side_sign * 0.10 * s_ph)
		var ch_d: Basis = Basis(Vector3.UP, -0.14 - side_sign * 0.10 * wide)
		var hd_d: Basis = Basis(Vector3.UP, -0.14 + side_sign * 0.10 * wide)
		var rua_d: Basis = GrukkAnimOverlays.yaw_pitch(0.24, -0.72 - 0.10 * lead_lift)
		var lua_d: Basis = GrukkAnimOverlays.yaw_pitch(-0.24, -0.48 - 0.10 * trail_lift)
		GrukkAnimOverlays.rot_basis(clip, sp_ti, ki, skeleton, "Spine", sp_d)
		GrukkAnimOverlays.rot_basis(clip, ch_ti, ki, skeleton, "Chest", ch_d)
		GrukkAnimOverlays.rot_basis(clip, hd_ti, ki, skeleton, "Head", hd_d)
		GrukkAnimOverlays.rot_basis(clip, rua_ti, ki, skeleton, "RightUpperArm", rua_d)
		GrukkAnimOverlays.rot_basis(clip, lua_ti, ki, skeleton, "LeftUpperArm", lua_d)
		GrukkAnimOverlays.rot_basis(
			clip, rla_ti, ki, skeleton, "RightLowerArm", Basis(Vector3.UP, 0.62)
		)
		GrukkAnimOverlays.rot_basis(
			clip, lla_ti, ki, skeleton, "LeftLowerArm", Basis(Vector3.UP, -0.62)
		)
		if hp_ti >= 0 and ki < clip.track_get_key_count(hp_ti):
			var pos: Vector3 = clip.track_get_key_value(hp_ti, ki) as Vector3
			pos.x += (side_sign * 0.16 * s_ph) / motion_scale
			pos.y -= (0.14 + 0.10 * wide) / motion_scale
			clip.track_set_key_value(hp_ti, ki, pos)


static func articulate_death_arms(
	clip: Animation, skeleton: Skeleton3D, motion_scale: float
) -> void:
	if clip == null or skeleton == null:
		return
	var hp_ti: int = GrukkAnimOverlays.find_track(clip, "Hips", Animation.TYPE_POSITION_3D)
	if hp_ti < 0:
		return
	var track_bones: Array[Array] = []
	for ti: int in range(clip.get_track_count()):
		var b_idx: int = skeleton.find_bone(GrukkAnimOverlays.bone_name(clip.track_get_path(ti)))
		if b_idx >= 0:
			track_bones.append([ti, clip.track_get_type(ti), b_idx])
	var links: Array[Array] = _build_arm_links(clip, skeleton)
	var key_count: int = clip.track_get_key_count(hp_ti)
	for ki: int in range(key_count):
		skeleton.reset_bone_poses()
		for tb: Array in track_bones:
			var ti: int = int(tb[0])
			if ki >= clip.track_get_key_count(ti):
				continue
			var ttype: int = int(tb[1])
			var b_idx: int = int(tb[2])
			if ttype == Animation.TYPE_POSITION_3D:
				var pos: Vector3 = clip.track_get_key_value(ti, ki) as Vector3
				skeleton.set_bone_pose_position(b_idx, pos * motion_scale)
			elif ttype == Animation.TYPE_ROTATION_3D:
				var rot: Quaternion = clip.track_get_key_value(ti, ki) as Quaternion
				skeleton.set_bone_pose_rotation(b_idx, rot)
			elif ttype == Animation.TYPE_SCALE_3D:
				skeleton.set_bone_pose_scale(b_idx, clip.track_get_key_value(ti, ki) as Vector3)
		for _pass: int in range(2):
			for link: Array in links:
				_elevate_joint(clip, skeleton, ki, link)
	skeleton.reset_bone_poses()


static func _build_arm_links(clip: Animation, skeleton: Skeleton3D) -> Array[Array]:
	var specs: Array[Array] = [
		["LeftShoulder", "LeftUpperArm", 0.18, -1.0],
		["LeftUpperArm", "LeftLowerArm", 0.22, -1.0],
		["LeftLowerArm", "LeftHand", 0.18, -1.0],
		["LeftHand", "mixamorig_LeftHandMiddle4", 0.11, 0.19],
		["RightShoulder", "RightUpperArm", 0.18, -1.0],
		["RightUpperArm", "RightLowerArm", 0.22, -1.0],
		["RightLowerArm", "RightHand", 0.18, -1.0],
		["RightHand", "mixamorig_RightHandMiddle4", 0.11, 0.19],
	]
	var out: Array[Array] = []
	for s: Array in specs:
		var rot_t: int = Animation.TYPE_ROTATION_3D
		var j_ti: int = GrukkAnimOverlays.find_track(clip, String(s[0]), rot_t)
		var j_idx: int = skeleton.find_bone(String(s[0]))
		var c_idx: int = skeleton.find_bone(String(s[1]))
		if j_ti >= 0 and j_idx >= 0 and c_idx >= 0:
			out.append([j_ti, j_idx, c_idx, float(s[2]), float(s[3])])
	return out


static func _elevate_joint(clip: Animation, skeleton: Skeleton3D, ki: int, link: Array) -> void:
	var joint_ti: int = int(link[0])
	var joint_idx: int = int(link[1])
	var child_idx: int = int(link[2])
	var min_y: float = float(link[3])
	var max_y: float = float(link[4])
	if ki >= clip.track_get_key_count(joint_ti):
		return
	var jp: Vector3 = skeleton.get_bone_global_pose(joint_idx).origin
	var cp: Vector3 = skeleton.get_bone_global_pose(child_idx).origin
	var limb: Vector3 = cp - jp
	var limb_len: float = limb.length()
	if limb_len < 0.0001:
		return
	var target_y: float = cp.y
	if cp.y < min_y:
		target_y = min_y
	elif max_y > 0.0 and jp.y < 0.34 and cp.y > max_y:
		target_y = max_y
	else:
		return
	var cur_sin: float = clampf(limb.y / limb_len, -0.999, 0.999)
	var des_sin: float = clampf((target_y - jp.y) / limb_len, -0.95, 0.95)
	var d_ang: float = asin(des_sin) - asin(cur_sin)
	if absf(d_ang) < 0.0001:
		return
	var axis: Vector3 = limb.cross(Vector3.UP)
	axis = axis.normalized() if axis.length_squared() > 0.0001 else Vector3.RIGHT
	var world_delta := Basis(axis, d_ang)
	var parent_idx: int = skeleton.get_bone_parent(joint_idx)
	var parent_basis: Basis = (
		skeleton.get_bone_global_pose(parent_idx).basis.orthonormalized()
		if parent_idx >= 0
		else Basis.IDENTITY
	)
	var delta_local: Basis = parent_basis.inverse() * world_delta * parent_basis
	var cur_rot: Quaternion = clip.track_get_key_value(joint_ti, ki) as Quaternion
	var next_rot: Quaternion = (delta_local * Basis(cur_rot)).get_rotation_quaternion().normalized()
	if ki > 0:
		var prev_rot: Quaternion = clip.track_get_key_value(joint_ti, ki - 1) as Quaternion
		if prev_rot.dot(next_rot) < 0.0:
			next_rot = -next_rot
	skeleton.set_bone_pose_rotation(joint_idx, next_rot)
	clip.track_set_key_value(joint_ti, ki, next_rot)


static func build_stagger(
	hit_src: Animation,
	stagger_src: Animation,
	skel_path: String,
	length: float,
	hips_idle: Vector3,
	sample_fps: int
) -> Animation:
	var out := Animation.new()
	out.length = length
	out.loop_mode = Animation.LOOP_NONE
	if stagger_src == null:
		return out
	var steps: int = maxi(2, int(round(length * float(sample_fps))))
	for ti: int in range(stagger_src.get_track_count()):
		var ttype: int = stagger_src.track_get_type(ti)
		if ttype != Animation.TYPE_POSITION_3D and ttype != Animation.TYPE_ROTATION_3D:
			continue
		var bone: String = GrukkAnimOverlays.bone_name(stagger_src.track_get_path(ti))
		var dst_ti: int = out.add_track(ttype)
		out.track_set_path(dst_ti, NodePath(skel_path + ":" + bone))
		var hit_ti: int = GrukkAnimOverlays.find_track(hit_src, bone, ttype)
		for si: int in range(steps + 1):
			var t: float = length * float(si) / float(steps)
			var w: float = smoothstep(0.32, 0.62, t) if hit_ti >= 0 else 1.0
			var st_t: float = clampf(t * 1.4, 0.0, stagger_src.length)
			var hi_t: float = clampf(t * 1.1, 0.0, hit_src.length) if hit_src != null else 0.0
			if ttype == Animation.TYPE_POSITION_3D:
				var p_st: Vector3 = stagger_src.position_track_interpolate(ti, st_t)
				var pos: Vector3 = (
					hit_src.position_track_interpolate(hit_ti, hi_t).lerp(p_st, w)
					if hit_ti >= 0
					else p_st
				)
				if bone == "Hips":
					pos.x = hips_idle.x
					pos.z = hips_idle.z
				out.position_track_insert_key(dst_ti, t, pos)
			else:
				var r_st: Quaternion = stagger_src.rotation_track_interpolate(ti, st_t).normalized()
				var rot: Quaternion = (
					hit_src.rotation_track_interpolate(hit_ti, hi_t).normalized().slerp(r_st, w)
					if hit_ti >= 0
					else r_st
				)
				out.rotation_track_insert_key(dst_ti, t, rot)
	return out
