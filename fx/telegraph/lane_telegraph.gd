class_name LaneTelegraph
extends Node3D
## Directional ground lanes for a boss windup: one forward lane, or a three-lane fan for
## the volley. Fills outward over the windup, flashes when the hit window opens, then frees.
## Placed once at windup start, so it shows exactly where the attack will go: throw lanes
## start at the release point, and every lane is draped over the ground.

const GROUP := &"lane_telegraph"
const FAN_DEGREES: Array[float] = [-14.0, 0.0, 14.0]
const FLASH_SECONDS: float = 0.12
const GROUND_OFFSET: float = 0.06
const THROW_WIDTH: float = 0.8
const MIN_THROW_LENGTH: float = 12.0
const MAX_THROW_LENGTH: float = 30.0
## Metres the throw lane runs past the target.
const THROW_OVERSHOOT: float = 4.0
const EDGE_WIDTH: float = 0.1
## Ribbon sample spacing, and how far above and below the feet the ground is searched.
const SEGMENT: float = 0.5
const PROBE_UP: float = 4.0
const PROBE_DOWN: float = 6.0
const EMISSION_ENERGY: float = 1.8
const FLASH_ENERGY: float = 5.0
const EDGE_ALPHA: float = 0.9
const FILL_ALPHA: float = 0.4

var duration: float = 0.0
var length: float = 0.0
var width: float = 0.0
var elapsed: float = 0.0

var _runner: AttackRunner = null
var _flashing: bool = false
var _lanes: Array[Node3D] = []
var _fills: Array[ImmediateMesh] = []
## Per lane: ground height at each sample, relative to this node.
var _heights: Array[PackedFloat32Array] = []
var _edge_material: StandardMaterial3D = null
var _fill_material: StandardMaterial3D = null


func _ready() -> void:
	add_to_group(GROUP)
	_edge_material = _make_material(Palette.BLANKET_RED, EDGE_ALPHA)
	_fill_material = _make_material(Palette.BLANKET_OCHRE, FILL_ALPHA)


## Flat length of a throw lane from the release point, for the target as it stands now.
static func throw_length(boss: BossBase) -> float:
	if boss.target == null:
		return MIN_THROW_LENGTH
	var distance: float = boss.distance_to_target() + Skarn.THROW_OFFSET.z
	return clampf(distance + THROW_OVERSHOOT, MIN_THROW_LENGTH, MAX_THROW_LENGTH)


## Wires the lanes to the move. Call once, right after the scene is added to the tree.
func configure(boss: BossBase, move: BossMoveData) -> void:
	if boss == null or move == null or move.attack == null:
		queue_free()
		return
	var attack: AttackData = move.attack
	duration = maxf(attack.windup, 0.001)
	var pivot: Vector3 = boss.global_position
	if attack.melee_hitbox:
		# A lunge: the distance travelled plus the reach of the spear.
		width = attack.hit_size.x
		length = (
			Skarn.LUNGE_SPEED * attack.active + absf(attack.hit_offset.z) + attack.hit_size.z * 0.5
		)
	else:
		width = THROW_WIDTH
		length = throw_length(boss)
		pivot += boss.global_basis * Vector3(0.0, 0.0, Skarn.THROW_OFFSET.z)
	top_level = true
	global_transform = Transform3D(boss.global_basis, pivot + Vector3.UP * GROUND_OFFSET)
	var angles: Array[float] = [0.0]
	if move.id == &"javelin_volley":
		angles = FAN_DEGREES
	for degrees: float in angles:
		_add_lane(deg_to_rad(degrees))
	_set_fill(0.0)
	_runner = boss.runner
	_runner.phase_changed.connect(_on_runner_phase_changed)
	_runner.cancelled.connect(_on_runner_ended)
	_runner.finished.connect(_on_runner_ended)
	boss.health.died.connect(_finish)


func lane_count() -> int:
	return _lanes.size()


## Yaw of lane `index` relative to the thrower, in radians.
func lane_angle(index: int) -> float:
	return _lanes[index].rotation.y


func is_flashing() -> bool:
	return _flashing


func _process(delta: float) -> void:
	if _flashing or duration <= 0.0:
		return
	elapsed = minf(elapsed + delta, duration)
	_set_fill(elapsed / duration)


func _add_lane(yaw: float) -> void:
	var lane := Node3D.new()
	lane.rotation.y = yaw
	add_child(lane)
	_lanes.append(lane)
	var heights: PackedFloat32Array = _sample_ground(yaw)
	_heights.append(heights)
	for side: float in [-0.5, 0.5]:
		var edge: ImmediateMesh = _add_ribbon(lane, _edge_material)
		_draw_ribbon(edge, heights, side * width, EDGE_WIDTH, length)
	_fills.append(_add_ribbon(lane, _fill_material))


## Ground height along a lane, one sample per [constant SEGMENT]; flat where nothing is hit.
func _sample_ground(yaw: float) -> PackedFloat32Array:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var heading: Vector3 = -global_basis.z.rotated(Vector3.UP, yaw)
	var heights := PackedFloat32Array()
	for index: int in ceili(length / SEGMENT) + 1:
		var point: Vector3 = global_position + heading * minf(index * SEGMENT, length)
		var query := PhysicsRayQueryParameters3D.create(
			point + Vector3.UP * PROBE_UP, point + Vector3.DOWN * PROBE_DOWN, 1
		)
		var hit: Dictionary = space.intersect_ray(query)
		var y: float = 0.0
		if not hit.is_empty():
			y = (hit["position"] as Vector3).y + GROUND_OFFSET - global_position.y
		heights.append(y)
	return heights


func _add_ribbon(parent: Node3D, material: Material) -> ImmediateMesh:
	var mesh := ImmediateMesh.new()
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return mesh


## Rebuilds a strip of `strip_width` centred `offset` metres sideways, out to `reach` along -Z.
func _draw_ribbon(
	mesh: ImmediateMesh,
	heights: PackedFloat32Array,
	offset: float,
	strip_width: float,
	reach: float
) -> void:
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for index: int in heights.size():
		var along: float = minf(index * SEGMENT, reach)
		for half: float in [-0.5, 0.5]:
			mesh.surface_add_vertex(Vector3(offset + half * strip_width, heights[index], -along))
		if along >= reach:
			break
	mesh.surface_end()


func _set_fill(ratio: float) -> void:
	var reach: float = maxf(length * ratio, 0.01)
	for index: int in _fills.size():
		_draw_ribbon(_fills[index], _heights[index], 0.0, width, reach)


func _on_runner_phase_changed(phase: AttackRunner.Phase) -> void:
	if phase != AttackRunner.Phase.ACTIVE or _flashing:
		return
	_flashing = true
	elapsed = duration
	_set_fill(1.0)
	_edge_material.emission_energy_multiplier = FLASH_ENERGY
	_fill_material.emission_energy_multiplier = FLASH_ENERGY
	get_tree().create_timer(FLASH_SECONDS, true, false, true).timeout.connect(_finish)


func _on_runner_ended(_attack: AttackData) -> void:
	_finish()


func _finish() -> void:
	if is_inside_tree():
		queue_free()


func _make_material(color: Color, alpha: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = EMISSION_ENERGY
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_fog = true
	return material
