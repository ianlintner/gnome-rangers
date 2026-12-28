class_name Grukk
extends BossBase
## Grukk the Ironjaw: the first boss. All numbers and move choices live in `.tres`;
## this script only binds Grukk-specific presentation and the roar's player stagger.

@export_range(0.0, 20.0, 0.1) var roar_radius: float = 7.0
@export_range(0.0, 200.0, 1.0) var roar_poise_damage: float = 40.0
@export var roar_vfx_path: String = ""
@export var death_vfx_path: String = ""


func _ready() -> void:
	roar_started.connect(_on_roar_started)
	super._ready()
	_vfx_scene(roar_vfx_path)
	_vfx_scene(death_vfx_path)
	# After the base class, so the defeat is already latched and announced.
	health.died.connect(_spawn_death_vfx)


func _on_roar_started() -> void:
	var wave: Node = _make_vfx(roar_vfx_path)
	if wave != null:
		add_child(wave)
	if target == null:
		return
	var delta: Vector3 = target.global_position - global_position
	delta.y = 0.0
	if delta.length() > roar_radius:
		return
	var player_poise: PoiseComponent = target.get_node_or_null("Poise") as PoiseComponent
	if player_poise != null:
		player_poise.take_poise_damage(roar_poise_damage)


## Parented beside Grukk, not to him, so the burst finishes on its own.
func _spawn_death_vfx() -> void:
	if get_parent() == null:
		return
	var burst := _make_vfx(death_vfx_path) as Node3D
	if burst == null:
		return
	get_parent().add_child(burst)
	burst.global_position = global_position


func _make_vfx(path: String) -> Node:
	var packed: PackedScene = _vfx_scene(path)
	return packed.instantiate() if packed != null else null
