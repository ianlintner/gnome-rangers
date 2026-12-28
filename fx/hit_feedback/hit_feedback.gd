class_name HitFeedback
extends Node3D
## Single per-level listener for [signal EventBus.hit_feedback]. Owns a small pool of spark
## bursts, a brief emissive flash on the victim and a clamped nudge to the player camera.
## It never touches health, timing or hit detection.

const BURST_SCENE: PackedScene = preload("res://fx/hit_feedback/spark_burst.tscn")
const STAGGER_SCENE: PackedScene = preload("res://fx/hit_feedback/stagger_ring.tscn")
## Ring height for actors without a lock-on point to mark their chest.
const CHEST_HEIGHT: float = 0.8
const POOL_SIZE: int = 10
const SHAKE_PER_DAMAGE: float = 0.0035
const SHAKE_MAX: float = 0.14
const FLASH_SECONDS: float = 0.09

## Last processed hit, exposed for tests and capture diagnostics.
var last_hit_position: Vector3 = Vector3.ZERO
var last_hit_amount: float = 0.0

var _pool: Array[SparkBurst] = []
var _cursor: int = 0
var _flash_material: StandardMaterial3D = null
## Mesh -> its real material before flashing. The first hit on a mesh records the
## original; overlapping hits must not overwrite it with the flash material.
var _flash_originals: Dictionary = {}
var _flashing_meshes: Array[MeshInstance3D] = []
var _flash_timer: SceneTreeTimer = null


func _ready() -> void:
	if not EventBus.hit_feedback.is_connected(_on_hit_feedback):
		EventBus.hit_feedback.connect(_on_hit_feedback)
	if not EventBus.poise_broken.is_connected(_on_poise_broken):
		EventBus.poise_broken.connect(_on_poise_broken)
	for index: int in POOL_SIZE:
		var burst: SparkBurst = BURST_SCENE.instantiate() as SparkBurst
		add_child(burst)
		_pool.append(burst)
	_flash_material = make_flash_material()


func _exit_tree() -> void:
	if EventBus.hit_feedback.is_connected(_on_hit_feedback):
		EventBus.hit_feedback.disconnect(_on_hit_feedback)
	if EventBus.poise_broken.is_connected(_on_poise_broken):
		EventBus.poise_broken.disconnect(_on_poise_broken)


## The victim's hit flash; also drawn once by the browser warmup.
static func make_flash_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.85, 0.6)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.45, 0.15)
	material.emission_energy_multiplier = 2.0
	return material


## Maps damage to a small, clamped camera shake. Falls back to the raw amount when a
## synthetic DamageInfo has no final_amount set.
static func shake_for_damage(amount: float) -> float:
	return clampf(maxf(amount, 0.0) * SHAKE_PER_DAMAGE, 0.0, SHAKE_MAX)


func _on_hit_feedback(info: DamageInfo) -> void:
	last_hit_position = info.hit_position
	last_hit_amount = info.final_amount
	var damage: float = info.final_amount if info.final_amount > 0.0 else info.amount
	if not _pool.is_empty():
		var burst_position: Vector3 = info.hit_position
		# The contact point can sit inside the target's collision shell; nudge the burst
		# back towards the attacker so the sparks are not hidden inside the mesh.
		if info.direction.length_squared() > 0.001:
			burst_position -= info.direction.normalized() * 0.18
		var burst: SparkBurst = _pool[_cursor]
		_cursor = (_cursor + 1) % _pool.size()
		burst.play(burst_position, damage)
	_flash(info.target)
	var camera_rig: ThirdPersonCamera = (
		get_tree().get_first_node_in_group(&"player_camera") as ThirdPersonCamera
	)
	if camera_rig != null:
		camera_rig.shake(shake_for_damage(damage))


func _on_poise_broken(actor: Node) -> void:
	var body := actor as Node3D
	if body == null or not body.is_inside_tree():
		return
	var chest := body.get_node_or_null("LockOnTarget") as Node3D
	var ring := STAGGER_SCENE.instantiate() as StaggerRing
	add_child(ring)
	ring.global_position = (
		chest.global_position if chest != null else body.global_position + Vector3.UP * CHEST_HEIGHT
	)


func _flash(target: Node) -> void:
	if target == null or not is_instance_valid(target) or not target is Node3D:
		return
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(target, meshes)
	if meshes.is_empty():
		return
	# Record each mesh's real material only once. A second hit inside the flash
	# window must not capture the flash material as the "original", otherwise the
	# victim stays permanently lit after the two restore timers race.
	for mesh: MeshInstance3D in meshes:
		if not _flash_originals.has(mesh):
			_flash_originals[mesh] = mesh.material_override
			_flashing_meshes.append(mesh)
		mesh.material_override = _flash_material
	# Refresh one shared restore timer instead of stacking a timer per hit. Ignore
	# time scale so HitStop cannot stretch the window, and keep it running while
	# paused so a paused game cannot strand the flash material.
	if _flash_timer != null and _flash_timer.timeout.is_connected(_restore_flash):
		_flash_timer.timeout.disconnect(_restore_flash)
	_flash_timer = get_tree().create_timer(FLASH_SECONDS, true, false, true)
	_flash_timer.timeout.connect(_restore_flash)


func _restore_flash() -> void:
	if _flash_timer != null and _flash_timer.timeout.is_connected(_restore_flash):
		_flash_timer.timeout.disconnect(_restore_flash)
	_flash_timer = null
	for mesh: MeshInstance3D in _flashing_meshes:
		if is_instance_valid(mesh):
			mesh.material_override = _flash_originals[mesh] as Material
	_flashing_meshes.clear()
	_flash_originals.clear()


func _collect_meshes(node: Node, output: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		output.append(node as MeshInstance3D)
	for child: Node in node.get_children():
		_collect_meshes(child, output)
