class_name Javelin
extends Node3D
## A pooled enemy javelin: straight kinematic flight with a swept ray per tick, damage
## through its [HitboxComponent], and an immediate return to the pool on any contact.
## Its own faction's hurtboxes are passed through, like [Arrow].

## Emitted when the javelin hit something or timed out; the pool recycles it.
signal expired(javelin: Javelin)

const WORLD_MASK: int = 1 << 0
## Layers a javelin collides with: `world` (1) and `hurtbox` (7).
const HIT_MASK: int = (1 << 0) | (1 << 6)
const LIFETIME: float = 2.5
const SHAFT_LENGTH: float = 1.6
const TRAIL_LENGTH: float = 1.8
const TRAIL_ENERGY: float = 2.5

var active: bool = false
var velocity: Vector3 = Vector3.ZERO

var _time_left: float = 0.0
## Flat distance still to fly before the javelin drops out.
var _range_left: float = INF
## Thrower-side point checked for cover on the first tick, so a muzzle inside a wall still
## hits it. Damages nothing: the telegraph lane only starts at the muzzle.
var _breech: Vector3 = Vector3.INF

@onready var hitbox: HitboxComponent = $Hitbox


func _ready() -> void:
	_build_visuals()


func _physics_process(delta: float) -> void:
	if not active:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		_expire()
		return
	var from: Vector3 = global_position
	var step: Vector3 = velocity * delta
	var flat: float = Vector2(step.x, step.z).length()
	var spent: bool = flat >= _range_left
	if spent and flat > 0.0:
		step *= _range_left / flat
	_range_left -= flat
	var hit: Dictionary = {}
	if _breech != Vector3.INF:
		hit = _cast(_breech, from, WORLD_MASK)
		_breech = Vector3.INF
	if hit.is_empty():
		hit = _cast(from, from + step, HIT_MASK)
	if hit.is_empty():
		global_position = from + step
		if spent:
			_expire()
		return
	global_position = hit["position"]
	var hurtbox := hit["collider"] as HurtboxComponent
	if hurtbox != null:
		hitbox.apply_to(hurtbox, global_position)
	_expire()


## Throws the javelin from `origin` along `direction`, dealing `attack` damage. It flies at
## most `max_range` metres over the ground; `breech` is the thrower-side start of the sweep.
func launch(
	attack: AttackData,
	origin: Vector3,
	direction: Vector3,
	speed: float,
	shooter: Node,
	max_range: float = INF,
	breech: Vector3 = Vector3.INF
) -> void:
	hitbox.damage_type = &"javelin"
	hitbox.configure(attack, shooter, 0.0, false)
	hitbox.clear_hits()  # a recycled javelin must be able to hit its previous target again
	top_level = true
	global_position = origin
	velocity = direction.normalized() * speed
	look_at(origin + velocity, Vector3.UP)
	_time_left = LIFETIME
	_range_left = max_range
	_breech = breech
	visible = true
	active = true


## Returns the javelin to its idle pooled state.
func deactivate() -> void:
	active = false
	velocity = Vector3.ZERO
	visible = false


func _expire() -> void:
	if not active:
		return  # the hit itself may already have reset the pool (player death)
	deactivate()
	expired.emit(self)


## First thing on the segment that is not of the thrower's own faction. Every pass excludes
## one more friendly hurtbox, so the loop ends without a budget that could skip the rest.
func _cast(from: Vector3, to: Vector3, mask: int) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
	query.collide_with_areas = true
	query.hit_from_inside = true  # a target already on the muzzle counts
	var excluded: Array[RID] = []
	while true:
		query.exclude = excluded
		var hit: Dictionary = space.intersect_ray(query)
		var hurtbox := hit.get("collider") as HurtboxComponent
		if hurtbox == null or hurtbox.faction != hitbox.faction:
			return hit
		excluded.append(hit["rid"] as RID)
	return {}


## Dark shaft, iron tip and a bright amber streak so the throw reads in flight (-Z forward).
func _build_visuals() -> void:
	_add_box(Vector3(0.07, 0.07, SHAFT_LENGTH), 0.0, _material(Palette.BARK, 0.0))
	_add_box(Vector3(0.14, 0.14, 0.32), -SHAFT_LENGTH * 0.5, _material(Palette.IRON_EDGE, 0.4))
	var trail_centre: float = (SHAFT_LENGTH + TRAIL_LENGTH) * 0.5
	_add_box(
		Vector3(0.05, 0.05, TRAIL_LENGTH),
		trail_centre,
		_material(Palette.BLANKET_OCHRE, TRAIL_ENERGY)
	)
	_add_box(Vector3(0.11, 0.02, 0.4), SHAFT_LENGTH * 0.45, _material(Palette.RIM_LIGHT, 1.0))


func _add_box(size: Vector3, z: float, material: StandardMaterial3D) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position.z = z
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


func _material(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if energy > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = energy
	return material
