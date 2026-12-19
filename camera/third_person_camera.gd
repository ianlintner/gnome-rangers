class_name ThirdPersonCamera
extends Node3D
## Orbit camera on a SpringArm3D. Follows `target`, reads mouse and stick look,
## collides with the `world` layer and eases into a lock-on framing.
##
## It updates in the physics tick, not per rendered frame: its yaw is the player's movement
## basis and its ray is the bow's aim, so both must be frame-rate independent.
##
## Look sensitivity and invert-Y are read from `user://settings.cfg` (section
## `controls`, keys `look_sensitivity` and `invert_y`) with defaults 1.0 / false;
## card 9 owns the settings screen that writes them.

const SETTINGS_PATH: String = "user://settings.cfg"
const SETTINGS_SECTION: String = "controls"

## Feel numbers; see `default_camera_tuning.tres`.
@export var tuning: CameraTuning
## The node to follow (normally the player).
@export var target_path: NodePath

## Heading in radians; the flat basis of this angle defines camera-relative movement.
var yaw: float = 0.0
## Pitch in radians; negative looks down at the player.
var pitch: float = 0.0
var look_sensitivity: float = 1.0
var invert_y: bool = false
## Node being framed while locked on, or null.
var lock_target: Node3D = null
## True while the bow is aimed: over-the-shoulder framing, lock-on framing is suspended.
var aiming: bool = false
## Current hit-shake offset magnitude (m), decayed every physics tick.
var shake_strength: float = 0.0

var _target: Node3D = null
var _base_arm: float = 0.0
var _base_fov: float = 65.0

@onready var camera: Camera3D = $SpringArm3D/Camera3D
@onready var _arm: SpringArm3D = $SpringArm3D


func _ready() -> void:
	if tuning == null:
		tuning = CameraTuning.new()
	top_level = true
	_load_settings()
	_base_arm = tuning.arm_length
	_arm.spring_length = _base_arm
	_arm.margin = tuning.collision_margin
	pitch = deg_to_rad(tuning.default_pitch_degrees)
	if not target_path.is_empty():
		set_target(get_node_or_null(target_path) as Node3D)
	_base_fov = camera.fov
	EventBus.lock_on_changed.connect(_on_lock_on_changed)
	EventBus.aim_changed.connect(set_aim_mode)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_apply_rotation()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		var captured: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if captured else Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		var scale_factor: float = tuning.mouse_radians_per_pixel * look_sensitivity
		look(-motion.relative.x * scale_factor, -motion.relative.y * scale_factor)


func _physics_process(delta: float) -> void:
	if _target != null:
		var goal: Vector3 = _target.global_position + Vector3.UP * _pivot_height()
		global_position = global_position.lerp(goal, 1.0 - exp(-tuning.follow_smoothing * delta))
	if is_instance_valid(lock_target) and _target != null and not aiming:
		_frame_lock_target(delta)
	else:
		var stick: Vector2 = Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
		var speed: float = tuning.stick_radians_per_second * look_sensitivity * delta
		look(-stick.x * speed, -stick.y * speed)
	_ease_aim_framing(delta)
	_apply_rotation()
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


func _ease_aim_framing(delta: float) -> void:
	var blend: float = 1.0 - exp(-tuning.aim_smoothing * delta)
	_arm.spring_length = lerpf(_arm.spring_length, _desired_arm(), blend)
	camera.h_offset = lerpf(camera.h_offset, _desired_h_offset(), blend)
	camera.fov = lerpf(camera.fov, tuning.aim_fov if aiming else _base_fov, blend)


## True while the followed player is riding the cat (set from the mounting start to the
## dismount or knock-off, so the framing restores itself on foot).
func is_mounted() -> bool:
	var rider := _target as Player
	return rider != null and rider.mount != null


func _pivot_height() -> float:
	return tuning.pivot_height + (tuning.mounted_pivot_lift if is_mounted() else 0.0)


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
	return _base_arm + extra


func _apply_rotation() -> void:
	rotation.y = yaw
	_arm.rotation.x = pitch


func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	look_sensitivity = sanitize_sensitivity(
		config.get_value(SETTINGS_SECTION, "look_sensitivity", 1.0)
	)
	var invert: Variant = config.get_value(SETTINGS_SECTION, "invert_y", false)
	invert_y = invert if invert is bool else false


## Returns `value` when it is a finite, positive number, otherwise the default 1.0.
static func sanitize_sensitivity(value: Variant) -> float:
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return 1.0
	var number: float = float(value)
	if is_nan(number) or is_inf(number) or number <= 0.0:
		return 1.0
	return number


func _on_lock_on_changed(target: Node) -> void:
	lock_target = target as Node3D
