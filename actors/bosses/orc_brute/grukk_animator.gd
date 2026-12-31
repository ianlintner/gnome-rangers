class_name GrukkAnimator
extends RefCounted
## Builds Grukk's runtime AnimationLibrary on his wrapper AnimationPlayer from the
## imported GLB skeleton clips, aligning combat peaks to `.tres` windows and
## layering Grukk-only overlays via [GrukkAnimOverlays] and [GrukkAnimGrounding].

const SAMPLE_FPS: int = 30
const WALK_PHASE_OFFSET: float = 0.90
const CLIPS: Array[StringName] = [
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
## Each entry: [src_clip, length (0=src), loop, recovery_start, recenter, knots (Vector2)].
const SPECS: Dictionary = {
	&"idle":
	[
		&"idle",
		1.44,
		true,
		-1.0,
		&"start",
		[Vector2(0.0, 0.0), Vector2(0.72, 0.72), Vector2(1.44, 0.0)],
	],
	&"walk": [&"walk", 0.0, true, -1.0, &"mean", []],
	&"run": [&"run", 0.0, true, -1.0, &"mean", []],
	&"strafe_left":
	[
		&"idle",
		0.84,
		true,
		-1.0,
		&"start",
		[Vector2(0.0, 0.0), Vector2(0.84, 0.0)],
	],
	&"strafe_right":
	[
		&"idle",
		0.84,
		true,
		-1.0,
		&"start",
		[Vector2(0.0, 0.0), Vector2(0.84, 0.0)],
	],
	&"attack_slam":
	[
		&"attack_slam",
		1.53,
		false,
		1.06,
		&"start",
		[
			Vector2(0.0, 0.0),
			Vector2(0.68, 1.18),
			Vector2(0.84, 1.50),
			Vector2(1.06, 1.50),
			Vector2(1.53, 1.50),
		],
	],
	&"attack_sweep":
	[
		&"idle",
		1.25,
		false,
		1.02,
		&"start",
		[Vector2(0.0, 0.0), Vector2(0.62, 0.62), Vector2(1.25, 0.0)],
	],
	&"attack_stomp":
	[
		&"stomp",
		1.30,
		false,
		0.88,
		&"start",
		[
			Vector2(0.0, 0.45),
			Vector2(0.58, 0.80),
			Vector2(0.76, 1.00),
			Vector2(1.30, 1.00),
		],
	],
	&"attack_grab":
	[
		&"idle",
		1.46,
		false,
		1.18,
		&"start",
		[Vector2(0.0, 0.0), Vector2(0.73, 0.73), Vector2(1.46, 0.0)],
	],
	&"roar":
	[
		&"roar",
		1.50,
		false,
		1.12,
		&"start",
		[
			Vector2(0.0, 0.0),
			Vector2(0.32, 0.55),
			Vector2(0.62, 0.82),
			Vector2(1.12, 0.88),
			Vector2(1.50, 0.88),
		],
	],
	&"attack_combo":
	[
		&"idle",
		0.62,
		false,
		0.50,
		&"start",
		[Vector2(0.0, 0.0), Vector2(0.31, 0.31), Vector2(0.62, 0.0)],
	],
	&"attack_leap":
	[
		&"attack_slam",
		1.40,
		false,
		1.06,
		&"start",
		[
			Vector2(0.0, 0.0),
			Vector2(0.26, 0.46),
			Vector2(0.70, 1.18),
			Vector2(0.88, 1.50),
			Vector2(1.06, 1.50),
			Vector2(1.40, 1.50),
		],
	],
}


static func install(
	target_player: AnimationPlayer, glb_root: Node3D, specs: Dictionary = SPECS
) -> bool:
	if target_player == null or glb_root == null:
		return false
	var src_player := glb_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var skeleton := _find_skeleton(glb_root)
	if src_player == null or skeleton == null:
		return false
	src_player.stop()
	src_player.active = false
	target_player.root_node = target_player.get_path_to(glb_root)
	var skel_path: String = String(glb_root.get_path_to(skeleton))
	var library := _build_library(src_player, skeleton, skel_path, specs)
	if target_player.has_animation_library(&""):
		target_player.remove_animation_library(&"")
	target_player.add_animation_library(&"", library)
	return true


static func _find_skeleton(glb_root: Node3D) -> Skeleton3D:
	var direct := glb_root.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if direct != null:
		return direct
	var found: Array[Node] = glb_root.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null


static func _build_library(
	src_player: AnimationPlayer, skeleton: Skeleton3D, skel_path: String, specs: Dictionary
) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	var idle_src: Animation = src_player.get_animation(&"idle")
	var hips_idle: Vector3 = _hips_at(idle_src, 0.0)
	var motion_scale: float = maxf(skeleton.motion_scale, 0.001)
	var ctx: Dictionary = {
		"idle": idle_src,
		"skel_path": skel_path,
		"hips_idle": hips_idle,
		"phase_offset": 0.0,
	}
	for clip_name: StringName in specs.keys():
		var spec: Array = specs[clip_name] as Array
		var src: Animation = src_player.get_animation(spec[0] as StringName)
		ctx["phase_offset"] = WALK_PHASE_OFFSET if clip_name == &"walk" else 0.0
		var clip: Animation = _sample_spec(src, spec, ctx)
		_apply_overlay(clip_name, clip, idle_src, skeleton, motion_scale, hips_idle)
		lib.add_animation(clip_name, clip)
	ctx["phase_offset"] = 0.0
	var hit_src: Animation = src_player.get_animation(&"hit_react")
	var stagger_src: Animation = src_player.get_animation(&"stagger")
	var stagger_clip: Animation = GrukkAnimGrounding.build_stagger(
		hit_src, stagger_src, skel_path, 1.60, hips_idle, SAMPLE_FPS
	)
	lib.add_animation(&"stagger", stagger_clip)
	# Meshy exported `Armature|dying_backwards|baselayer` reversed (floor -> upright),
	# so sampling from upright collapse (1.56s) down to floor (0.15s) and holding stays still.
	var death_src: Animation = src_player.get_animation(&"death")
	var death_spec: Array = [
		&"death",
		1.80,
		false,
		-1.0,
		&"start",
		[Vector2(0.0, 1.56), Vector2(1.25, 0.25), Vector2(1.50, 0.15), Vector2(1.80, 0.15)],
	]
	ctx["fps"] = 60
	var death_clip: Animation = _sample_spec(death_src, death_spec, ctx)
	ctx.erase("fps")
	GrukkAnimGrounding.articulate_death_arms(death_clip, skeleton, motion_scale)
	lib.add_animation(&"death", death_clip)
	return lib


static func _apply_overlay(
	clip_name: StringName,
	clip: Animation,
	idle_src: Animation,
	skeleton: Skeleton3D,
	motion_scale: float,
	hips_idle: Vector3
) -> void:
	match clip_name:
		&"walk":
			GrukkAnimGrounding.apply_walk_posture(clip, idle_src, hips_idle)
		&"strafe_left":
			GrukkAnimGrounding.apply_strafe(clip, skeleton, motion_scale, 1.0)
		&"strafe_right":
			GrukkAnimGrounding.apply_strafe(clip, skeleton, motion_scale, -1.0)
		&"roar":
			GrukkAnimOverlays.apply_roar(clip, skeleton)
		&"attack_slam":
			GrukkAnimOverlays.apply_slam_smash(
				clip, idle_src, skeleton, motion_scale, [0.68, 0.84, 1.06, 1.44], 0.42, 0.36
			)
		&"attack_sweep":
			var sw_coil: Array[float] = [0.04, 0.42, 0.56, 0.66]
			var sw_hit: Array[float] = [0.54, 0.68, 0.88, 1.18]
			GrukkAnimOverlays.apply_horizontal_swing(
				clip, skeleton, motion_scale, sw_coil, sw_hit, 1.0
			)
		&"attack_combo":
			var cb_coil: Array[float] = [0.02, 0.20, 0.31, 0.37]
			var cb_hit: Array[float] = [0.31, 0.39, 0.49, 0.60]
			GrukkAnimOverlays.apply_horizontal_swing(
				clip, skeleton, motion_scale, cb_coil, cb_hit, -1.0
			)
		&"attack_grab":
			GrukkAnimOverlays.apply_grab(clip, skeleton, motion_scale)
		&"attack_stomp":
			GrukkAnimOverlays.apply_stomp(clip, skeleton, motion_scale)
		&"attack_leap":
			GrukkAnimOverlays.apply_leap(clip, idle_src, skeleton, motion_scale)


static func _bone_name(path: NodePath) -> String:
	var text: String = String(path)
	var colon: int = text.find(":")
	return text.substr(colon + 1) if colon >= 0 else text


static func _hips_at(anim: Animation, t: float) -> Vector3:
	var ti: int = _find_track(anim, "Hips", Animation.TYPE_POSITION_3D)
	if ti < 0:
		return Vector3.ZERO
	return anim.position_track_interpolate(ti, clampf(t, 0.0, anim.length))


static func _find_track(anim: Animation, bone: String, track_type: int) -> int:
	if anim == null:
		return -1
	for ti: int in range(anim.get_track_count()):
		if anim.track_get_type(ti) == track_type and _bone_name(anim.track_get_path(ti)) == bone:
			return ti
	return -1


static func _remap_time(t: float, knots: Array, phase_offset: float, src_len: float) -> float:
	if knots.is_empty():
		return fposmod(t + phase_offset, src_len) if phase_offset > 0.0 and src_len > 0.0 else t
	var first: Vector2 = knots[0] as Vector2
	if t <= first.x:
		return first.y
	for i: int in range(knots.size() - 1):
		var a: Vector2 = knots[i] as Vector2
		var b: Vector2 = knots[i + 1] as Vector2
		if t <= b.x:
			return lerpf(a.y, b.y, clampf((t - a.x) / maxf(b.x - a.x, 0.0001), 0.0, 1.0))
	return (knots[knots.size() - 1] as Vector2).y


static func _sample_spec(src: Animation, spec: Array, ctx: Dictionary) -> Animation:
	var length: float = float(spec[1])
	if length <= 0.0 and src != null:
		length = src.length
	var out := Animation.new()
	out.length = length
	out.loop_mode = Animation.LOOP_LINEAR if bool(spec[2]) else Animation.LOOP_NONE
	if src == null:
		return out
	var recovery: float = float(spec[3])
	var recenter: StringName = spec[4] as StringName
	var knots: Array = spec[5] as Array
	var phase_offset: float = float(ctx.get("phase_offset", 0.0))
	var fps: int = int(ctx.get("fps", SAMPLE_FPS))
	var steps: int = maxi(2, int(round(length * float(fps))))
	var hips_idle: Vector3 = ctx["hips_idle"] as Vector3
	var xz_offset: Vector3 = _compute_xz_offset(
		src, knots, steps, length, recenter, hips_idle, phase_offset
	)
	var idle: Animation = ctx["idle"] as Animation
	var skel_path: String = String(ctx["skel_path"])
	for ti: int in range(src.get_track_count()):
		var ttype: int = src.track_get_type(ti)
		if (
			ttype
			not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]
		):
			continue
		var bone: String = _bone_name(src.track_get_path(ti))
		var dst_ti: int = out.add_track(ttype)
		out.track_set_path(dst_ti, NodePath(skel_path + ":" + bone))
		var tc: Dictionary = {
			"ttype": ttype,
			"src": src,
			"src_ti": ti,
			"idle": idle,
			"idle_ti": _find_track(idle, bone, ttype),
			"bone": bone,
			"xz_offset": xz_offset,
		}
		for si: int in range(steps + 1):
			var t: float = length * float(si) / float(steps)
			var st: float = clampf(_remap_time(t, knots, phase_offset, src.length), 0.0, src.length)
			var blend: float = (
				smoothstep(recovery, length, t) if recovery >= 0.0 and t > recovery else 0.0
			)
			_insert_key(out, dst_ti, t, st, blend, tc)
	return out


static func _compute_xz_offset(
	src: Animation,
	knots: Array,
	steps: int,
	length: float,
	recenter: StringName,
	hips_idle: Vector3,
	phase_offset: float
) -> Vector3:
	if recenter == &"start":
		var ref: Vector3 = _hips_at(src, _remap_time(0.0, knots, phase_offset, src.length))
		return Vector3(ref.x - hips_idle.x, 0.0, ref.z - hips_idle.z)
	if recenter == &"mean":
		var sum := Vector3.ZERO
		for si: int in range(steps + 1):
			var st: float = _remap_time(
				length * float(si) / float(steps), knots, phase_offset, src.length
			)
			sum += _hips_at(src, st)
		var avg: Vector3 = sum / float(steps + 1)
		return Vector3(avg.x - hips_idle.x, 0.0, avg.z - hips_idle.z)
	return Vector3.ZERO


static func _insert_key(
	out: Animation, dst_ti: int, t: float, src_t: float, blend: float, tc: Dictionary
) -> void:
	var ttype: int = int(tc["ttype"])
	var src: Animation = tc["src"] as Animation
	var src_ti: int = int(tc["src_ti"])
	var idle: Animation = tc["idle"] as Animation
	var idle_ti: int = int(tc["idle_ti"])
	var can_blend: bool = blend > 0.0 and idle != null and idle_ti >= 0
	if ttype == Animation.TYPE_POSITION_3D:
		var pos: Vector3 = src.position_track_interpolate(src_ti, src_t)
		if String(tc["bone"]) == "Hips":
			pos -= tc["xz_offset"] as Vector3
		if can_blend:
			pos = pos.lerp(idle.position_track_interpolate(idle_ti, 0.0), blend)
		out.position_track_insert_key(dst_ti, t, pos)
	elif ttype == Animation.TYPE_ROTATION_3D:
		var rot: Quaternion = src.rotation_track_interpolate(src_ti, src_t).normalized()
		if can_blend:
			rot = rot.slerp(idle.rotation_track_interpolate(idle_ti, 0.0).normalized(), blend)
		out.rotation_track_insert_key(dst_ti, t, rot)
	elif ttype == Animation.TYPE_SCALE_3D:
		var scl: Vector3 = src.scale_track_interpolate(src_ti, src_t)
		if can_blend:
			scl = scl.lerp(idle.scale_track_interpolate(idle_ti, 0.0), blend)
		out.scale_track_insert_key(dst_ti, t, scl)
