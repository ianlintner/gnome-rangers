extends Node3D
## Presentation for the two glade enemies. AttackRunner owns all gameplay and
## damage timing. The imported player's tracks only drive this instance's skin;
## the sibling AnimationPlayer still contains the encounter's timing cues.

const FALL_SECONDS := 1.26
const SOLE_HEIGHT := 0.024
const RUN_BLEND := 0.22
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
var _left_elbow: int
var _left_fingers: int
var _left_toe: int
var _right_toe: int
var _left: GladeFoot
var _right: GladeFoot
var _sidestepping := false
var _lateral := 0.0
var _left_anchor := Vector3.INF
var _right_anchor := Vector3.INF
var _guard := 0.0
var _landing := Vector3.INF
var _left_swing := false
var _striking := false
var _previous_pose: Transform3D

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
	_left_elbow = _skin.find_bone("LeftLowerArm")
	_left_fingers = _skin.find_bone("mixamorig_LeftHandMiddle4")
	_left_toe = _skin.find_bone("LeftToes")
	_right_toe = _skin.find_bone("RightToes")
	_sample(&"idle", 0.0, 0.0)
	_place_skin()
	_previous_pose = global_transform
	_left = GladeFoot.new(_skin, _left_toe, -1.0)
	_right = GladeFoot.new(_skin, _right_toe, 1.0)


func _physics_process(delta: float) -> void:
	if _mob.defeated and _fall >= FALL_SECONDS:
		return
	_forward_step = 0.0
	_drive = 0.0
	var was_stepping := _sidestepping
	_sidestepping = false
	var attacking := not _mob.defeated and not _mob.poise.staggered and _mob.runner.is_busy()
	if attacking and not _striking:
		_begin_strike(was_stepping)
	elif not attacking and _right_anchor == Vector3.INF:
		_left_anchor = Vector3.INF
	_striking = attacking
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
	if not _sidestepping and was_stepping:
		_left.reset()
		_right.reset()
	var planted := attacking and _right_anchor != Vector3.INF
	var release := RUN_BLEND if not planted and _landing != Vector3.INF else 0.1
	_guard = move_toward(_guard, 1.0 if _sidestepping or planted else 0.0, delta / release)
	if _sidestepping or is_zero_approx(_guard):
		_right_anchor = Vector3.INF
		_landing = Vector3.INF
		if not attacking:
			_left_anchor = Vector3.INF
	_place_skin(delta)
	_previous_pose = global_transform


func _begin_strike(was_stepping: bool) -> void:
	# Freeze the actual contacts before sampling the windup. A new attack
	# can interrupt a release, so never reuse the previous pair of anchors.
	_right_anchor = Vector3.INF
	_landing = Vector3.INF
	if not was_stepping and _clip != &"run":
		_left_anchor = to_global(_point(_left_toe))
		return
	# The actor has already moved this tick. Use the previous rendered
	# transform so the planted boot does not slip one more physics step.
	var pose := _previous_pose
	if pose.origin.distance_to(global_position) > 0.2:
		pose = global_transform  # Teleport; leave the old stance behind.
	_left_anchor = pose * _point(_left_toe)
	_right_anchor = pose * _point(_right_toe)
	if was_stepping:
		return  # A lateral step already has the right guard width.

	# Either foot may still be in the air. Keep the lower foot where it is
	# and give the other one a landing on the opposite side of the stance.
	_left_swing = _left_anchor.y > _right_anchor.y
	if minf(_left_anchor.y, _right_anchor.y) - global_position.y > 0.06:
		# With both feet airborne, land on the leading leg. Pinning the foot
		# still trailing behind the hips would stretch that leg backwards.
		_left_swing = to_local(_right_anchor).z < to_local(_left_anchor).z
	var support := to_local(_right_anchor if _left_swing else _left_anchor)
	var size := _rig.scale.x
	var x := size * (-0.6 if _left_swing else 0.6)
	# Preserve the imported guard: the longer left boot faces forward,
	# the shorter boot plants turned out under the rear hip.
	var z := size * (-0.62 if _left_swing else 0.32)
	_landing = to_global(Vector3(x, _left.clearance() if _left_swing else _right.clearance(), z))
	# Blend back to the run on the new lead boot, not a stale airborne pose.
	_stride = 0.90 if _left_swing == (z < support.z) else 0.43


func _travel(delta: float) -> void:
	# Physics has resolved walls and the player at priority 0. Use actual
	# displacement in the actor frame, not velocity requested by the AI.
	var step := _mob.global_basis.inverse() * _mob.get_position_delta()
	var distance := Vector2(step.x, step.z).length()
	if distance < 0.08 * delta:
		_breath = fposmod(_breath + delta * 1.55, TAU)
		_sample(&"idle", 0.18 - 0.18 * cos(_breath), delta)
	elif absf(step.x) > absf(step.z):
		_sidestepping = true
		_lateral = fposmod(_lateral + step.x / (_rig.scale.x * 1.52), 1.0)
		_sample(&"idle", 0.11 + 0.08 * cos(TAU * _lateral), delta)
	else:
		# One cycle of the imported run covers seven unscaled rig units.
		_stride = fposmod(_stride - signf(step.z) * distance / (_rig.scale.x * 7.0), 1.0)
		_sample(&"run", _run_phase(_stride), delta, RUN_BLEND if _landing != Vector3.INF else 0.1)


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
	_drive = smoothstep(0.49, 1.17, wind + hit * 0.5) * (1.0 - smoothstep(0.0, 1.0, rest))
	var gather := smoothstep(0, 0.5, wind) * (1.0 - smoothstep(0.2, 1.0, rest))
	var hook := move.animation_name == &"attack_light_2"
	var long_reach := move.animation_name == &"attack_lunge"
	_sample(&"idle", 0.35 * _drive, delta)
	if long_reach:
		# Pitch the chest around the hips instead of sliding the stance forward.
		var pose := _skin.get_bone_global_pose(_spine)
		pose.basis = Basis(Vector3.RIGHT, 0.49 * _drive) * pose.basis
		_skin.set_bone_global_pose(_spine, pose)
	_forward_step = (0.14 if long_reach else 0.12) * _drive - 0.050 * (gather - _drive)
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


func _settle(toe: Vector3, swinging: bool, delta: float, height: float) -> Vector3:
	if _landing != Vector3.INF and swinging:
		return toe.move_toward(_landing, delta * 4.8)
	# A running heel can still touch while both toe markers are high.
	# Plant the lead boot as the heel rolls off, not several ticks later.
	var ground := global_position.y + height
	var braking := _landing != Vector3.INF and toe.y > ground
	var settle := move_toward(toe.y, ground, delta * 1.8)
	if braking:
		# Only speed up the free part of the step. Reaching farther would
		# pull the pelvis down with the boot while braking from a sprint.
		var lead := _right if _left_swing else _left
		toe.y = move_toward(toe.y, ground, delta * 6.2)
		settle = minf(settle, toe.y - lead.balance(toe).y)
	toe.y = settle
	return toe


func _hold_feet(delta: float) -> void:
	# Let the rear heel finish its running push-off as the hips settle into
	# guard, rather than snapping the whole body down on the first tick.
	_left.push_off = 1.0 - _guard if _striking and _landing != Vector3.INF else 0.0
	# A rear boot flexes through the ball, so the marker behind its cap
	# must rise by the depth of the sole as the ankle turns.
	var rear := smoothstep(-0.3, 0.1, to_local(_left_anchor).z / _rig.scale.x)
	var height := _left.clearance() + 0.032 * rear
	_left_anchor = _settle(_left_anchor, _left_swing, delta, height)
	_right_anchor = _settle(_right_anchor, not _left_swing, delta, _right.clearance())
	# Ease off the plant early: the authored run is already blending in.
	# Linear weights on both leave the entire lift for the last frame.
	var weight := 1.0 if _striking else _guard * _guard
	if _landing != Vector3.INF:
		var support := _right if _left_swing else _left
		var toe := _right_anchor if _left_swing else _left_anchor
		_rig.global_position += support.balance(toe) * weight
		if not _striking:
			_left.recover(_left_anchor, weight)
			_right.recover(_right_anchor, weight)
			return
	_left.brace(_left_anchor, weight)
	_right.brace(_right_anchor, weight)


func _place_skin(delta := 0.0) -> void:
	# Keep root travel inside the capsule. Honor the airborne part of a stride.
	var center := _point(_hips) - _rig.position
	var right_sole := minf(0.058, 0.137 * _rig.scale.x)
	var floor_y := (
		minf(_point(_left_toe).y - SOLE_HEIGHT, _point(_right_toe).y - right_sole) - _rig.position.y
	)
	_rig.position = Vector3(
		-center.x, -minf(floor_y, 0.075 - SOLE_HEIGHT), -center.z - _forward_step
	)
	if _guard > 0.0:
		var size := _rig.scale.x
		_rig.position.y -= _guard * size * (0.35 + 0.04 * cos(TAU * _lateral * 2.0))
		if _right_anchor != Vector3.INF:
			_hold_feet(delta)
		else:
			_left.step(_mob, _lateral, size, _guard)
			_right.step(_mob, _lateral, size, _guard)
	elif _left_anchor != Vector3.INF:
		_left.brace(_left_anchor)
	if _fall == 0.0 and _left:
		_left.roll_toes(global_position.y)
		_right.roll_toes(global_position.y)
	if _shaft:
		_carry_spear()
	elif _striking and _mob.runner.current.animation_name == &"attack_heavy":
		_ground_fist(_left_elbow, _left_fingers)
		_ground_fist(_lower, _fingers)


func _ground_fist(elbow: int, fingers: int) -> void:
	# The slam was authored at a different root height. Keep the whole
	# forearm rigid; swing it ahead of the elbow as the knuckles touch down.
	var margin := 0.128
	var tip := _point(fingers)
	if tip.y >= margin:
		return
	var pivot := _point(elbow)
	var arc := Vector2(pivot.y - tip.y, pivot.z - tip.z)
	var lift := acos(clampf((pivot.y - margin) / arc.length(), -1.0, 1.0)) - arc.angle()
	var pose := _skin.get_bone_global_pose(elbow)
	pose.basis = Basis(Vector3.RIGHT, -lift) * pose.basis
	_skin.set_bone_global_pose(elbow, pose)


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
