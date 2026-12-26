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

@export var roar_vfx_path: String = ""
@export var death_vfx_path: String = ""

@onready var javelins: JavelinPool = $JavelinPool


func _ready() -> void:
	roar_started.connect(_on_roar_started)
	super._ready()
	poise.apply_stats(stats)
	health.died.connect(_spawn_death_vfx)


func _on_move_active(move: BossMoveData) -> void:
	match move.id:
		&"javelin_throw":
			_throw(move.attack, [0.0])
		&"javelin_volley":
			_throw(move.attack, LaneTelegraph.FAN_DEGREES)


func attack_horizontal_velocity(_delta: float) -> Vector3:
	if current_move == null or runner.phase != AttackRunner.Phase.ACTIVE:
		return Vector3.ZERO
	match current_move.id:
		&"spear_lunge":
			return _forward() * LUNGE_SPEED
		&"backstep_vault":
			return -_forward() * VAULT_SPEED
	return Vector3.ZERO


func _forward() -> Vector3:
	var forward: Vector3 = -global_basis.z
	forward.y = 0.0
	return forward.normalized()


## Throws along the current facing (never re-aimed, so the lanes stay honest), pitched to
## reach the target's distance and height.
func _throw(attack: AttackData, fan_degrees: Array[float]) -> void:
	var origin: Vector3 = global_position + global_basis * THROW_OFFSET
	var reach: float = maxf(distance_to_target() + THROW_OFFSET.z, 2.0)
	var drop: float = 0.0
	if target != null:
		drop = origin.y - (target.global_position.y + AIM_HEIGHT)
	else:
		reach = 10.0
	for degrees: float in fan_degrees:
		var heading: Vector3 = _forward().rotated(Vector3.UP, deg_to_rad(degrees))
		var direction: Vector3 = heading * reach + Vector3.DOWN * drop
		javelins.launch(attack, origin, direction, JAVELIN_SPEED, self)


func _on_roar_started() -> void:
	var wave: Node = _make_vfx(roar_vfx_path)
	if wave != null:
		add_child(wave)


## Parented beside Skarn, not to him, so the burst finishes on its own.
func _spawn_death_vfx() -> void:
	var burst := _make_vfx(death_vfx_path) as Node3D
	if burst == null or get_parent() == null:
		return
	get_parent().add_child(burst)
	burst.global_position = global_position


func _make_vfx(path: String) -> Node:
	if path.is_empty():
		return null
	var packed := load(path) as PackedScene
	return packed.instantiate() if packed != null else null
