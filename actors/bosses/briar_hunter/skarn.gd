class_name Skarn
extends BossBase
## Skarn the Briar-Hunter: the ranged second boss. Numbers and move choices live in `.tres`;
## this script throws the javelins and drives the lunge and backstep movement.

const LUNGE_SPEED: float = 11.0
const VAULT_SPEED: float = 10.5
const JAVELIN_SPEED: float = 22.0
## Release point in boss space; centred so javelins fly down their telegraph lanes.
const THROW_OFFSET := Vector3(0.0, 2.2, -1.2)
## Height above the target's feet that javelins are aimed at.
const AIM_HEIGHT: float = 0.5
## Steepest contact normal still counted as a wall that ends a lunge or vault.
const WALL_NORMAL_Y: float = 0.7

@export var roar_vfx_path: String = ""
@export var death_vfx_path: String = ""

## Lane length painted at windup start; the throw may not fly past it.
var _lane_length: float = LaneTelegraph.MIN_THROW_LENGTH
## Set once a wall ends this attack's dash, so he never slides out of his lane.
var _dash_blocked: bool = false

@onready var javelins: JavelinPool = $JavelinPool


func _ready() -> void:
	roar_started.connect(_on_roar_started)
	super._ready()
	poise.apply_stats(stats)
	health.died.connect(_spawn_death_vfx)
	poise.poise_broken.connect(_on_poise_broken)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	# Attack, roar, hit and death clips are started by events; this covers the rest.
	match state_machine.current_state_name:
		&"Idle":
			_loop_animation(&"idle")
		&"Approach", &"Strafe":
			_loop_animation(&"walk")


func start_move(move: BossMoveData) -> bool:
	# Snapshot before the telegraph spawns, from the same inputs it paints with.
	_lane_length = LaneTelegraph.throw_length(self)
	_dash_blocked = false
	return super.start_move(move)


func _on_move_active(move: BossMoveData) -> void:
	match move.id:
		&"javelin_throw":
			_throw(move.attack, [0.0])
		&"javelin_volley":
			_throw(move.attack, LaneTelegraph.FAN_DEGREES)


func attack_horizontal_velocity(delta: float) -> Vector3:
	if current_move == null or runner.phase != AttackRunner.Phase.ACTIVE or _dash_blocked:
		return Vector3.ZERO
	var dash := Vector3.ZERO
	match current_move.id:
		&"spear_lunge":
			dash = _forward() * LUNGE_SPEED
		&"backstep_vault":
			dash = -_forward() * VAULT_SPEED
	if dash != Vector3.ZERO and _hits_wall(dash * delta):
		_dash_blocked = true
		return Vector3.ZERO
	return dash


func _hits_wall(motion: Vector3) -> bool:
	var contact := KinematicCollision3D.new()
	if not test_move(global_transform, motion, contact):
		return false
	return contact.get_normal().y < WALL_NORMAL_Y


func _loop_animation(clip: StringName) -> void:
	if animation_player.current_animation != clip:
		_play_animation(clip)


func _on_poise_broken() -> void:
	if state_machine.current_state_name == &"Staggered":
		_play_animation(&"hit")


func _forward() -> Vector3:
	var forward: Vector3 = -global_basis.z
	forward.y = 0.0
	return forward.normalized()


## Throws along the current facing (never re-aimed, so the lanes stay honest), pitched to
## reach the target's distance and height.
func _throw(attack: AttackData, fan_degrees: Array[float]) -> void:
	var origin: Vector3 = global_position + global_basis * THROW_OFFSET
	var breech := Vector3(global_position.x, origin.y, global_position.z)
	var reach: float = clampf(distance_to_target() + THROW_OFFSET.z, 2.0, _lane_length)
	var drop: float = 0.0
	if target != null:
		drop = origin.y - (target.global_position.y + AIM_HEIGHT)
	else:
		reach = 10.0
	for degrees: float in fan_degrees:
		var heading: Vector3 = _forward().rotated(Vector3.UP, deg_to_rad(degrees))
		var direction: Vector3 = heading * reach + Vector3.DOWN * drop
		javelins.launch(attack, origin, direction, JAVELIN_SPEED, self, _lane_length, breech)


func _on_roar_started() -> void:
	var wave: Node = _make_vfx(roar_vfx_path)
	if wave != null:
		add_child(wave)


## Parented beside Skarn, not to him, so the burst finishes on its own.
func _spawn_death_vfx() -> void:
	if get_parent() == null:
		return
	var effect: Node = _make_vfx(death_vfx_path)
	var burst := effect as Node3D
	if burst == null:
		if effect != null:
			effect.free()
		return
	get_parent().add_child(burst)
	burst.global_position = global_position


func _make_vfx(path: String) -> Node:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	return packed.instantiate() if packed != null else null
