extends Node3D
## Presentation for the two glade enemies. AttackRunner owns all gameplay and
## damage timing. The imported player's tracks only drive this instance's skin;
## the sibling AnimationPlayer still contains the encounter's timing cues.

const FALL_SECONDS := 1.26
# Horizontal travel through the imported run. X is distance as a fraction of
# a stride; Y is normalized animation time. From contact to toe-off the hips
# move past the grounded toe at a nonuniform rate, different on each foot.
# Spend more time on the fast frames so the planted boot stays on the path.
const RUN_PHASE := [
	Vector2(0.0, 0.0),
	Vector2(0.048, 0.05),
	Vector2(0.086, 0.10),
	Vector2(0.115, 0.125),
	Vector2(0.149, 0.15),
	Vector2(0.192, 0.175),
	Vector2(0.500, 0.50),
	Vector2(0.561, 0.575),
	Vector2(0.612, 0.625),
	Vector2(0.673, 0.675),
	Vector2(0.706, 0.70),
	Vector2(1.0, 1.0),
]
const RIG_FORWARD := Vector3.BACK  # The imported skin looks along local +Z.

var _clip: StringName = &""
var _stride := 0.0
var _breath := 0.0
var _fall := 0.0
var _drive := 0.0
var _forward_step := 0.0
var _release: Transform3D
var _spine: int
var _hips: int
var _upper: int
var _lower: int
var _hand: int
var _fingers: int
var _left_toe: int
var _right_toe: int

@onready var _mob := get_parent() as MobBase
@onready var _shaft := get_node_or_null("Shaft") as MeshInstance3D
@onready var _blade := get_node_or_null("Blade") as MeshInstance3D
@onready var _rig := get_node("SpearGlb" if _shaft else "SkirmisherGlb") as Node3D
@onready var _skin := _rig.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
@onready var _anim := _rig.find_child("AnimationPlayer", true, false) as AnimationPlayer


func _ready() -> void:
	process_physics_priority = 1  # Sample the runner after the fixed combat tick.
	_rig.rotation.y = PI
	_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_spine = _skin.find_bone("Spine")
	_hips = _skin.find_bone("Hips")
	_upper = _skin.find_bone("RightUpperArm")
	_lower = _skin.find_bone("RightLowerArm")
	_hand = _skin.find_bone("RightHand")
	_fingers = _skin.find_bone("mixamorig_RightHandMiddle4")
	_left_toe = _skin.find_bone("LeftToes")
	_right_toe = _skin.find_bone("RightToes")
	_sample(&"idle", 0.0, 0.0)
	_place_skin()


func _physics_process(delta: float) -> void:
	if _mob.defeated and _fall >= FALL_SECONDS:
		return
	_forward_step = 0.0
	_drive = 0.0
	if _mob.defeated:
		# This take is a get-up: upright at the end, prone at frame zero.
		if _shaft and _fall == 0.0:
			_release = _shaft.transform
		_fall = minf(FALL_SECONDS, _fall + delta)
		_sample(&"death", 1.0 - _fall / FALL_SECONDS, delta)
	else:
		_fall = 0.0
		if _mob.poise.staggered:
			_sample(&"hit_react", 0.23, delta)
		elif _mob.runner.is_busy():
			_strike(_mob.runner, delta)
		else:
			_travel(delta)
	_place_skin()


func _travel(delta: float) -> void:
	var speed := Vector2(_mob.velocity.x, _mob.velocity.z).length()
	if speed > 0.08:
		# In the imported run, a planted toe moves back about seven rig units
		# per cycle relative to the hips. Match that speed to the capsule.
		var stride_length := _rig.scale.x * 7.0
		_stride = fposmod(_stride + speed * delta / stride_length, 1.0)
		_sample(&"run", _run_phase(_stride), delta)
	else:
		# Use the breathing part of idle, not the full look-behind flourish.
		_breath = fposmod(_breath + delta * 1.55, TAU)
		_sample(&"idle", 0.18 - 0.18 * cos(_breath), delta)


func _run_phase(distance: float) -> float:
	var previous := Vector2.ZERO
	for key: Vector2 in RUN_PHASE:
		if distance < key.x:
			return remap(distance, previous.x, key.x, previous.y, key.y)
		previous = key
	return 1.0


func _sample(clip: StringName, fraction: float, delta: float, blend_time := 0.1) -> void:
	if _clip != clip:
		var blend := 0.0 if _clip == &"" or _clip == &"death" else blend_time
		_anim.play(clip, blend, 0.0)
		_clip = clip
	_anim.seek(fraction * _anim.current_animation_length)
	_anim.advance(delta)


func _strike(runner: AttackRunner, delta: float) -> void:
	var move := runner.current
	var wind := clampf(runner.elapsed / move.windup, 0, 1)
	var hit := clampf((runner.elapsed - move.windup) / move.active, 0, 1)
	var rest := clampf((runner.elapsed - move.windup - move.active) / move.recovery, 0, 1)
	if move.animation_name == &"attack_heavy":
		# Hands overhead at 65%, crossing chest height at 83%, ground at 91%.
		var lift := 0.81 * wind + 0.10 * hit + 0.09 * minf(1, rest * 3.0)
		# The take ends crouched. Recover before the state can hand off to travel.
		if rest < 0.38:
			_sample(&"attack_slam", lift, delta)
		else:
			_sample(&"idle", 0.0, delta, move.recovery * 0.46)
		_forward_step = 0.16 * wind * (1.0 - rest)
		return

	# Twist the torso from guard into the swing. Aim the elbows in *rig*
	# space, preserving the length of each limb and the baked wrist motion.
	_drive = smoothstep(0.64, 1.12, wind + hit * 0.5) * (1.0 - smoothstep(0.0, 1.0, rest))
	var gather := smoothstep(0, 0.5, wind) * (1.0 - smoothstep(0.2, 1.0, rest))
	var hook := move.animation_name == &"attack_light_2"
	var long_reach := move.animation_name == &"attack_lunge"
	_sample(&"idle", 0.35 * _drive, delta)
	if long_reach:
		# Pitch the chest around the hips instead of sliding the stance forward.
		var pose := _skin.get_bone_global_pose(_spine)
		pose.basis = Basis(Vector3.RIGHT, 0.49 * _drive) * pose.basis
		_skin.set_bone_global_pose(_spine, pose)
	_forward_step = (0.14 if long_reach else 0.12) * _drive - 0.08 * (gather - _drive)
	var elbow := Vector3(-1.2, 0.08, -0.25) if hook else Vector3(-0.25, -0.75, -0.7)
	# Keep the elbow down at our flank for the close jab. Full extension
	# brings the palm almost to the target and points the spear at the floor.
	var close_jab := _shaft != null and not long_reach
	var upper := Vector3(-0.15, -1.0, 0.04) if close_jab else Vector3(0.22, -0.45, 1.0)
	var lower := Vector3(0.16, -0.25, 1.0) if close_jab else Vector3(0.22, -0.36, 1.0)
	if hook:
		# Sweep a bent arm across the body, not a second straight punch.
		var turn := lerpf(-0.20, 1.35, smoothstep(-0.07, 0.97, hit))
		upper = Vector3(-0.88, -0.14, 0.68).rotated(Vector3.UP, turn)
		lower = Vector3(0.66, -0.22, 0.86).rotated(Vector3.UP, turn)
	_aim(_upper, _lower, elbow.lerp(upper, _drive), gather)
	_aim(_lower, _hand, RIG_FORWARD.lerp(lower, _drive), gather)


func _aim(bone: int, child: int, goal: Vector3, weight: float) -> void:
	var pose := _skin.get_bone_global_pose(bone)
	var axis := _skin.get_bone_global_pose(child).origin - pose.origin
	var turn := Quaternion(axis.normalized(), goal.normalized())
	pose.basis = Basis(Quaternion.IDENTITY.slerp(turn, weight)) * pose.basis
	_skin.set_bone_global_pose(bone, pose)


func _point(bone: int) -> Vector3:
	return to_local(_skin.to_global(_skin.get_bone_global_pose(bone).origin))


func _place_skin() -> void:
	# Keep root travel inside the capsule. Honor the airborne part of a stride.
	var center := _point(_hips) - _rig.position
	var floor_y := minf(_point(_left_toe).y, _point(_right_toe).y) - _rig.position.y
	_rig.position = Vector3(-center.x, 0.024 - minf(floor_y, 0.075), -center.z - _forward_step)
	if _shaft:
		_carry_spear()


func _carry_spear() -> void:
	# The shaft and conical blade are centred meshes aligned along local +Y.
	var palm := _point(_hand).lerp(_point(_fingers), 0.38)
	var aim := Vector3(-0.06, 0.42, -1.0).normalized()
	var grip := 0.12
	if _drive > 0.0:
		var target := _mob.runner.current.hit_offset
		var thrust := 0.32
		if _mob.runner.current.animation_name != &"attack_lunge":
			# Choke up on the haft to put the point just inside the far edge.
			target += Vector3(0.14, 0.20, -0.33)
			thrust = clampf(palm.distance_to(target) - 1.45, -0.55, 0.12)
		grip = lerpf(grip, thrust, _drive)
		aim = aim.slerp(palm.direction_to(target), _drive)
	var center := palm + aim * grip
	if _fall > 0.0:
		# Release the shaft before the falling arm sweeps across the torso.
		# The tip's wider than the butt; rest both ends on the ground.
		var drop := minf(1.0, _fall / 0.48)
		var rest := Vector3(-0.15, 0.029, -1.0).normalized()
		aim = _release.basis.y.slerp(rest, drop * drop)
		center = _release.origin.lerp(Vector3(1.14, 0.066, -0.05), drop)
		center.y = lerpf(_release.origin.y, 0.066, drop * drop)
	var across := Vector3.UP.cross(aim).normalized()
	_shaft.basis = Basis(across, aim, across.cross(aim))
	_shaft.position = center
	_blade.basis = _shaft.basis
	_blade.position = _shaft.position + aim * 1.24
