class_name BossTelegraph
extends Node3D
## Ground decal for a boss windup. Grows over the windup, flashes at impact, then frees.
##
## Spawned by `BossBase._spawn_windup_vfx` and configured from the move's data: the
## radius and strike point come from the move's main `AttackData`. For BOX hits the
## footprint is half the wider horizontal side; capsules/spheres use their radius.
## `hit_offset` is projected onto the ground in the boss's space, so slam rings the
## strike point in front of him, stomp rings his feet and leaping_slam rings its
## landing target 2 m ahead. The follow-up shockwave is a separate impact effect.

## Group used by capture tooling and tests to count live telegraphs.
const GROUP := &"boss_telegraph"
## Seconds the impact flash stays up before the decal frees itself.
const FLASH_SECONDS: float = 0.12
## Lift above the boss's feet so the flat decal never z-fights with the ground.
const GROUND_OFFSET: float = 0.06
const EMISSION_ENERGY: float = 1.8
const FLASH_ENERGY: float = 5.0
const EDGE_ALPHA: float = 0.9
const FILL_ALPHA: float = 0.5
const DISC_ALPHA: float = 0.16
const FLASH_DISC_ALPHA: float = 0.4

## Windup length in seconds, copied from the move's main attack.
var duration: float = 0.0
## Radius in metres, copied from the ground hit area.
var radius: float = 1.0
## Seconds elapsed since configure(); exposed so tests can check the growth curve.
var elapsed: float = 0.0

var _boss: BossBase = null
var _runner: AttackRunner = null
var _flashing: bool = false
var _edge_material: StandardMaterial3D = null
var _fill_material: StandardMaterial3D = null
var _disc_material: StandardMaterial3D = null

@onready var _edge: MeshInstance3D = $Edge
@onready var _fill: MeshInstance3D = $Fill
@onready var _disc: MeshInstance3D = $Disc


func _ready() -> void:
	add_to_group(GROUP)
	_edge_material = _make_material(Palette.BLANKET_RED, EDGE_ALPHA)
	_fill_material = _make_material(Palette.BLANKET_OCHRE, FILL_ALPHA)
	_disc_material = _make_material(Palette.BLANKET_RED, DISC_ALPHA)
	_edge.material_override = _edge_material
	_fill.material_override = _fill_material
	_disc.material_override = _disc_material
	_edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Wires the decal to the move. Call once, right after the scene is added to the tree.
func configure(boss: BossBase, move: BossMoveData) -> void:
	if move == null or move.attack == null or boss == null:
		queue_free()
		return
	_boss = boss
	_runner = boss.runner
	var attack: AttackData = move.attack
	if attack.hit_shape == AttackData.HitShape.BOX:
		radius = maxf(attack.hit_size.x, attack.hit_size.z) * 0.5
	else:
		radius = attack.hit_size.x
	radius = maxf(radius, 0.1)
	duration = maxf(attack.windup, 0.001)
	var strike: Vector3 = attack.hit_offset
	strike.y = 0.0
	# World-fixed: placed once at windup start from the boss's current transform, so
	# it never inherits his turn or leap drift (and does not chase him mid-windup).
	# hit_offset is boss-local (-Z forward); apply his basis before projecting to ground.
	top_level = true
	global_position = boss.global_position + boss.global_basis * strike + Vector3.UP * GROUND_OFFSET
	_set_fill(0.0)
	_edge.scale = Vector3(radius, 1.0, radius)
	if _runner != null:
		_runner.phase_changed.connect(_on_runner_phase_changed)
		_runner.cancelled.connect(_on_runner_cancelled)
		_runner.finished.connect(_on_runner_finished)
	if boss.health != null:
		boss.health.died.connect(_on_boss_died)


func _process(delta: float) -> void:
	if _flashing:
		return
	elapsed = minf(elapsed + delta, duration)
	_set_fill(clampf(elapsed / duration, 0.0, 1.0))


func _exit_tree() -> void:
	if _runner != null and is_instance_valid(_runner):
		_disconnect(_runner.phase_changed, _on_runner_phase_changed)
		_disconnect(_runner.cancelled, _on_runner_cancelled)
		_disconnect(_runner.finished, _on_runner_finished)
	if _boss != null and is_instance_valid(_boss) and _boss.health != null:
		_disconnect(_boss.health.died, _on_boss_died)


func _on_runner_phase_changed(phase: AttackRunner.Phase) -> void:
	if phase == AttackRunner.Phase.ACTIVE:
		_flash()


func _on_runner_cancelled(_attack: AttackData) -> void:
	_finish()


func _on_runner_finished(_attack: AttackData) -> void:
	_finish()


func _on_boss_died() -> void:
	_finish()


## Growth is the fill ring and disc; the outer edge marks the full danger radius.
func _set_fill(ratio: float) -> void:
	var size: float = radius * ratio
	_fill.scale = Vector3(size, 1.0, size)
	_disc.scale = Vector3(size, 1.0, size)


func _flash() -> void:
	if _flashing:
		return
	_flashing = true
	elapsed = duration
	_set_fill(1.0)
	_edge_material.emission_energy_multiplier = FLASH_ENERGY
	_fill_material.emission_energy_multiplier = FLASH_ENERGY
	_disc_material.albedo_color.a = FLASH_DISC_ALPHA
	var timer: SceneTreeTimer = get_tree().create_timer(FLASH_SECONDS, true, false, true)
	timer.timeout.connect(_finish)


func _finish() -> void:
	if is_inside_tree():
		queue_free()


func _disconnect(signal_value: Signal, callable_value: Callable) -> void:
	if signal_value.is_connected(callable_value):
		signal_value.disconnect(callable_value)


func _make_material(color: Color, alpha: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = EMISSION_ENERGY
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# The arena fog washes out unshaded decals; this tell must stay saturated.
	material.disable_fog = true
	return material
