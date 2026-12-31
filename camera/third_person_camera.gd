class_name ThirdPersonCamera
extends Node3D
## Orbit camera on a SpringArm3D. Follows `target`, reads mouse and stick look,
## collides with the `world` layer and eases into a lock-on framing.
##
## It updates in the physics tick, not per rendered frame: its yaw is the player's movement
## basis and its ray is the bow's aim, so both must be frame-rate independent.
##
## GameFlow applies the menu's settings when play begins and as they change.
## Standalone scenes keep the rig's authored framing.

## Feel numbers; see `default_camera_tuning.tres`.
@export var tuning: CameraTuning
## The node to follow (normally the player).
@export var target_path: NodePath

## Heading in radians; the flat basis of this angle defines camera-relative movement.
var yaw: float = 0.0
## Pitch in radians; negative looks down at the player.
var pitch: float = 0.0
## Mouse and stick use independent multipliers.
var look_sensitivity: float = 1.0
var stick_sensitivity: float = 1.0
var invert_y: bool = false
## Node being framed while locked on, or null.
var lock_target: Node3D = null
## True while the bow is aimed: over-the-shoulder framing, lock-on framing is suspended.
var aiming: bool = false
## Current hit-shake offset magnitude (m), decayed every physics tick.
var shake_strength: float = 0.0

var _target: Node3D = null
var _shoulder: float = 1.0
var _melee_tilt: float = 0.0
var _close: float = 0.0
var _tall: float = 0.0
var _contact: float = 0.0
var _base_arm: float = 0.0
var _base_fov: float = 65.0
var _lens := SphereShape3D.new()

@onready var camera: Camera3D = $SpringArm3D/Camera3D
@onready var _arm: SpringArm3D = $SpringArm3D


func _ready() -> void:
	if tuning == null:
		tuning = CameraTuning.new()
	top_level = true
	_base_arm = tuning.arm_length
	_arm.spring_length = _base_arm
	_arm.margin = tuning.collision_margin
	_lens.radius = 0.16
	pitch = deg_to_rad(tuning.default_pitch_degrees)
	if not target_path.is_empty():
		set_target(get_node_or_null(target_path) as Node3D)
	_base_fov = camera.fov
	EventBus.lock_on_changed.connect(_on_lock_on_changed)
	EventBus.aim_changed.connect(set_aim_mode)
	# For scenes run without GameFlow; in the game WebInputBridge owns the mouse. A browser
	# only grants capture to a click, so it is never asked for here.
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_apply_rotation()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		var scale_factor: float = tuning.mouse_radians_per_pixel * look_sensitivity
		look(-motion.relative.x * scale_factor, -motion.relative.y * scale_factor)


func _physics_process(delta: float) -> void:
	_measure_pair()
	if _target != null:
		var goal: Vector3 = _target.global_position + Vector3.UP * _pivot_height()
		global_position = global_position.lerp(goal, 1.0 - exp(-tuning.follow_smoothing * delta))
	if is_instance_valid(lock_target) and _target != null and not aiming:
		_frame_lock_target(delta)
	else:
		var stick: Vector2 = Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
		var speed: float = tuning.stick_radians_per_second * stick_sensitivity * delta
		look(-stick.x * speed, -stick.y * speed)
	_ease_aim_framing(delta)
	_apply_rotation()
	_guard_shoulder()
	decay_shake(delta)


## Adds a brief positional shake. Larger requests win; the tuning clamps the magnitude.
func shake(strength: float) -> void:
	shake_strength = maxf(shake_strength, clampf(strength, 0.0, tuning.max_shake))


## Decays the shake and jitters the camera slightly. Called from the physics tick;
## separated out so tests can verify the decay without a running scene.
func decay_shake(delta: float) -> void:
	shake_strength *= exp(-tuning.shake_decay * delta)
	if shake_strength < 0.0005:
		shake_strength = 0.0
		camera.position = Vector3.ZERO
		return
	var jitter := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0)
	camera.position = jitter.normalized() * shake_strength


## Sets the node to follow and snaps the rig onto it.
func set_target(target: Node3D) -> void:
	_release_melee_view()
	_target = target
	if _target != null:
		global_position = _target.global_position + Vector3.UP * tuning.pivot_height


## Adds a yaw/pitch delta in radians, applying the invert-Y setting and pitch limits.
func look(yaw_delta: float, pitch_delta: float) -> void:
	yaw = wrapf(yaw + yaw_delta, -PI, PI)
	var sign_y: float = -1.0 if invert_y else 1.0
	pitch = clampf(
		pitch + pitch_delta * sign_y,
		deg_to_rad(tuning.pitch_min_degrees),
		deg_to_rad(tuning.pitch_max_degrees)
	)
	_apply_rotation()


## Yaw-only basis: camera-relative movement is built from this, ignoring pitch.
func get_flat_basis() -> Basis:
	return Basis(Vector3.UP, yaw)


func _frame_lock_target(delta: float) -> void:
	var to_target: Vector3 = lock_target.global_position - _target.global_position
	to_target.y = 0.0
	if to_target.length_squared() > 0.0001:
		var goal_yaw: float = atan2(-to_target.x, -to_target.z)
		var blend: float = 1.0 - exp(-tuning.lock_on_smoothing * delta)
		yaw = lerp_angle(yaw, goal_yaw, blend)
		var goal_pitch: float = deg_to_rad(tuning.lock_on_pitch_degrees)
		pitch = lerpf(pitch, goal_pitch, blend)


## Switches over-the-shoulder aim framing on or off (driven by `EventBus.aim_changed`).
func set_aim_mode(active: bool) -> void:
	aiming = active
	if active:
		_release_melee_view()


func _ease_aim_framing(delta: float) -> void:
	var blend: float = 1.0 - exp(-tuning.aim_smoothing * delta)
	_arm.spring_length = lerpf(_arm.spring_length, _desired_arm(), blend)
	camera.h_offset = lerpf(camera.h_offset, _desired_h_offset(), blend)
	camera.fov = lerpf(camera.fov, tuning.aim_fov if aiming else _base_fov, blend)
	_ease_melee_framing(blend)


## SpringArm3D sweeps its centre line, but bow and saddle framing translate
## the rendered eye sideways. Limit that translation in world space, including
## the blend out of aim. Keep lens direction, reticle and control yaw intact.
func _guard_shoulder() -> void:
	if absf(camera.h_offset) < 0.001:
		return
	var space := get_world_3d().direct_space_state
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = _arm.shape
	probe.collision_mask = _arm.collision_mask
	probe.transform = Transform3D(Basis.IDENTITY, global_position)
	var back := _arm.global_basis.z
	probe.motion = back * _arm.spring_length
	var sweep := space.cast_motion(probe)
	var distance := _arm.spring_length
	if not sweep.is_empty() and sweep[0] < 1.0:
		distance *= sweep[0]
	# A shaped arm already stops at the safe fraction, with no additional
	# subtraction for margin. Start the second cast strictly inside its ball:
	# physics ignores contacts already overlapping the start of a sweep.
	probe.shape = _lens
	probe.transform = Transform3D(Basis.IDENTITY, global_position + back * distance)
	probe.motion = camera.global_basis.x * camera.h_offset
	var room := space.cast_motion(probe)
	if not room.is_empty():
		camera.h_offset *= room[0]


## Use the actor's authored focus height, not a boss name, to allow for
## overhead attacks. Never reframe a manual shot or an unselected opponent.
func _measure_pair() -> void:
	_close = 0.0
	_tall = 0.0
	_contact = 0.0
	if not is_instance_valid(lock_target) or _target == null or aiming or is_mounted():
		_release_melee_view(not is_instance_valid(lock_target))
		return
	var delta := lock_target.global_position - _target.global_position
	var distance := Vector2(delta.x, delta.z).length()
	_close = 1.0 - smoothstep(1.65, 5.5, distance)
	var marker := lock_target.get_node_or_null(^"LockOnTarget") as LockOnTarget
	if marker != null:
		var height := marker.get_lock_position().y - lock_target.global_position.y
		# The overhead windup already starts several metres outside contact.
		# Ease the extra headroom later than the close-quarters orbit.
		var nearby := 1.0 - smoothstep(4.5, 9.0, distance)
		_tall = smoothstep(1.6, 2.6, height) * nearby
	# Small enemies can actually touch the ranger, well inside attack reach.
	_contact = (1.0 - smoothstep(0.65, 1.9, distance)) * (1.0 - _tall)


## Drop presentation offsets immediately. The bow reads the centre ray in
## the same tick as aim_changed. Only a defeated or removed target hands
## its visible direction to free look; deliberate changes keep control yaw.
func _release_melee_view(keep_view: bool = false) -> void:
	if keep_view and _arm != null and not is_zero_approx(_arm.rotation.y):
		if not aiming and _target != null and not is_mounted():
			# An involuntary drop at contact must not swing the view away from
			# the fall. Hand the visible ray to free look once, without drift.
			var front := -camera.global_basis.z
			yaw = atan2(-front.x, -front.z)
			pitch = clampf(
				asin(clampf(front.y, -1.0, 1.0)),
				deg_to_rad(tuning.pitch_min_degrees),
				deg_to_rad(tuning.pitch_max_degrees)
			)
			rotation.y = yaw
	_shoulder = 1.0
	_melee_tilt = 0.0
	if _arm != null:
		_arm.rotation.y = 0.0
		_arm.rotation.x = pitch
		camera.rotation.y = 0.0


## Probe the actual swept volume before committing to an orbit. The spring
## arm is still the final authority (including during a shoulder change).
func _clearance(angle: float, tilt: float) -> float:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _arm.shape
	query.collision_mask = _arm.collision_mask
	query.transform = Transform3D(Basis.IDENTITY, global_position)
	var basis := Basis(Vector3.UP, yaw + angle) * Basis(Vector3.RIGHT, pitch - tilt)
	query.motion = basis.z * _arm.spring_length
	var sweep := get_world_3d().direct_space_state.cast_motion(query)
	return sweep[0] if not sweep.is_empty() else 0.0


## A clear arm centre can still leave the ranger behind a column. Probe
## at the player's chest, slightly behind the shoulder, before a roll ends.
func _cover(side: float) -> float:
	var chest := _target.global_position + Vector3.UP
	var reach := get_flat_basis() * Vector3(side * 1.5, 0.0, 0.6)
	var ray := PhysicsRayQueryParameters3D.create(chest, chest + reach, _arm.collision_mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return 0.0
	return 1.0 - smoothstep(0.45, 1.6, chest.distance_to(hit.position))


func _open_orbit(orbit: float, tilt: float, room: float) -> float:
	# Give tall opponents' overhead attacks a clear foreground at arena cover.
	var nudge := 0.0
	if _tall > 0.0:
		nudge = (_cover(-1.0) - _cover(1.0)) * _tall * room * 0.66
	var angle := clampf(orbit * _shoulder + nudge, -1.25 * room, 1.25 * room)
	var fraction := _clearance(angle, tilt)
	if fraction >= 0.99:
		return angle
	# Preserve the same shoulder if we can keep a useful angle by giving
	# up a little distance. Reserve more distance with a narrow lens.
	var reserve := lerpf(1.0, 0.85, smoothstep(50.0, 70.0, _base_fov))
	var smaller := asin(clampf(sin(angle) * fraction / reserve, -1.0, 1.0))
	if absf(smaller) >= 0.42 * room and _clearance(smaller, tilt) >= 0.78:
		return smaller
	# Only swap when the opposite sweep is genuinely open. Retain the
	# chosen side until unlock to avoid oscillating along a wall.
	if _clearance(-angle, tilt) >= 0.99:
		_shoulder = -_shoulder
		return -angle
	return smaller


func _ease_melee_framing(blend: float) -> void:
	# Rotate the *swept* arm, never the player's movement basis. A fixed
	# camera offset can pass through walls and shifts both actors together.
	var orbit := 0.0
	var turn := 0.0
	var tilt := 0.0
	if _close > 0.0:
		var offset := lock_target.global_position - _target.global_position
		var distance := Vector2(offset.x, offset.z).length()
		var view := get_viewport().get_visible_rect().size
		var room := clampf(view.x / maxf(1.0, view.y), 0.35, 1.0)
		orbit = deg_to_rad(tuning.melee_orbit_degrees) * _close * room * (1.0 + 0.22 * _contact)
		tilt = deg_to_rad(tuning.melee_tilt_degrees) * _close * (1.0 - 0.5 * _tall)
		orbit = _open_orbit(orbit, tilt, room)
		# Look partway back across the orbit so each actor gets half the space.
		var side := distance * sin(orbit)
		var depth := _arm.get_hit_length() + distance * cos(orbit) * cos(pitch - tilt)
		turn = -0.5 * atan2(side, depth)
	_arm.rotation.y = lerpf(_arm.rotation.y, orbit, blend)
	_melee_tilt = lerpf(_melee_tilt, tilt, blend)
	camera.rotation.y = lerpf(camera.rotation.y, turn, blend)


## True while the followed player is riding the cat (set from the mounting start to the
## dismount or knock-off, so the framing restores itself on foot).
func is_mounted() -> bool:
	var rider := _target as Player
	return rider != null and rider.mount != null


func _pivot_height() -> float:
	var lift := tuning.mounted_pivot_lift if is_mounted() else tuning.tall_lock_lift * _tall
	return tuning.pivot_height + lift


func _desired_h_offset() -> float:
	if aiming:
		return tuning.aim_shoulder_offset
	return tuning.mounted_shoulder_offset if is_mounted() else 0.0


func _desired_arm() -> float:
	if aiming:
		return tuning.aim_arm_length
	var extra: float = tuning.lock_on_extra_arm if is_instance_valid(lock_target) else 0.0
	if is_mounted():
		extra = maxf(extra, tuning.mounted_extra_arm)
	# Keep contact large, but leave room for both silhouettes when the player
	# chooses a narrow lens. Move the swept arm rather than overriding FOV.
	var lens := 1.0 - smoothstep(50.0, 70.0, _base_fov)
	var push_in := (0.4 * _close + 1.05 * _contact) * (1.0 - lens)
	return _base_arm + extra - push_in + _tall * (1.1 + lens * 1.5)


func _apply_rotation() -> void:
	rotation.y = yaw
	_arm.rotation.x = pitch - _melee_tilt


## Update the idle framing even while paused, without changing aim or orientation.
func apply_settings(settings: Settings) -> void:
	look_sensitivity = sanitize_sensitivity(settings.mouse_sensitivity)
	stick_sensitivity = sanitize_sensitivity(settings.stick_sensitivity)
	invert_y = settings.invert_y
	_base_fov = settings.fov
	if not aiming:
		camera.fov = _base_fov


## Returns `value` when it is a finite, positive number, otherwise the default 1.0.
static func sanitize_sensitivity(value: Variant) -> float:
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return 1.0
	var number: float = float(value)
	if is_nan(number) or is_inf(number) or number <= 0.0:
		return 1.0
	return number


func _on_lock_on_changed(target: Node) -> void:
	if target == null:
		var defeated := not is_instance_valid(lock_target)
		if not defeated:
			var marker := lock_target.get_node_or_null(^"LockOnTarget") as LockOnTarget
			defeated = (
				lock_target.is_queued_for_deletion()
				or (marker != null and (not marker.enabled or marker.is_queued_for_deletion()))
			)
		_release_melee_view(defeated)
	lock_target = target as Node3D
