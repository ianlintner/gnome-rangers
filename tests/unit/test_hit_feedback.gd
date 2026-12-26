extends GutTest
## Hit feedback: one listener handles a synthetic DamageInfo; camera shake is damage-scaled
## and clamped. No gameplay state is touched.

const FEEDBACK_SCENE: PackedScene = preload("res://fx/hit_feedback/hit_feedback.tscn")
const BURST_SCENE: PackedScene = preload("res://fx/hit_feedback/spark_burst.tscn")
const CAMERA_SCENE: PackedScene = preload("res://camera/third_person_camera.tscn")

var _feedback: HitFeedback = null


func before_each() -> void:
	_feedback = add_child_autofree(FEEDBACK_SCENE.instantiate()) as HitFeedback


func after_each() -> void:
	if EventBus.hit_feedback.is_connected(_feedback._on_hit_feedback):
		EventBus.hit_feedback.disconnect(_feedback._on_hit_feedback)


func test_subscriber_exists_and_handles_synthetic_hit() -> void:
	assert_true(
		EventBus.hit_feedback.is_connected(_feedback._on_hit_feedback),
		"level listener is connected exactly once"
	)
	assert_eq(_feedback._pool.size(), 10, "spark bursts are pooled, not spawned per actor")
	var info: DamageInfo = DamageInfo.new()
	info.amount = 18.0
	info.final_amount = 18.0
	info.hit_position = Vector3(2.0, 3.0, -4.0)
	EventBus.hit_feedback.emit(info)
	assert_almost_eq(_feedback.last_hit_amount, 18.0, 0.001)
	assert_eq(_feedback.last_hit_position, Vector3(2.0, 3.0, -4.0))


func test_shake_scales_with_damage_and_clamps() -> void:
	assert_almost_eq(HitFeedback.shake_for_damage(10.0), 0.035, 0.0001)
	assert_almost_eq(HitFeedback.shake_for_damage(20.0), 0.07, 0.0001)
	assert_almost_eq(HitFeedback.shake_for_damage(1000.0), HitFeedback.SHAKE_MAX, 0.0001)
	assert_eq(HitFeedback.shake_for_damage(-5.0), 0.0)


func test_camera_shake_clamps_and_decays() -> void:
	var rig: ThirdPersonCamera = add_child_autofree(CAMERA_SCENE.instantiate()) as ThirdPersonCamera
	rig.shake(100.0)
	assert_almost_eq(rig.shake_strength, rig.tuning.max_shake, 0.0001)
	rig.decay_shake(1.0)
	assert_almost_eq(rig.shake_strength, 0.0, 0.001)


func test_overlapping_hits_restore_original_material() -> void:
	var target: Node3D = Node3D.new()
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var original: StandardMaterial3D = StandardMaterial3D.new()
	original.resource_name = "victim_original"
	mesh.material_override = original
	target.add_child(mesh)
	add_child_autofree(target)

	EventBus.hit_feedback.emit(_hit(target, 10.0))
	assert_eq(mesh.material_override, _feedback._flash_material, "first hit flashes the victim")
	assert_eq(_feedback._flash_originals[mesh], original, "true original recorded on first hit")

	EventBus.hit_feedback.emit(_hit(target, 14.0))
	assert_eq(mesh.material_override, _feedback._flash_material, "second hit keeps the flash")
	assert_eq(
		_feedback._flash_originals[mesh],
		original,
		"overlapping hit does not overwrite the original with the flash material"
	)

	_feedback._restore_flash()
	assert_eq(mesh.material_override, original, "restore puts the real material back once")
	assert_false(_feedback._flash_originals.has(mesh), "flash state is cleared")


func test_cpu_emitter_is_configured_from_gpu() -> void:
	var burst: SparkBurst = add_child_autofree(BURST_SCENE.instantiate()) as SparkBurst
	var cpu: CPUParticles3D = burst.get_node("CPU") as CPUParticles3D
	assert_eq(cpu.direction, Vector3(0.0, 1.0, 0.0), "sparks fan upward, not +X")
	assert_almost_eq(cpu.initial_velocity_min, 1.5, 0.001, "CPU emitter has real velocity")
	assert_almost_eq(cpu.initial_velocity_max, 4.0, 0.001)
	assert_almost_eq(cpu.spread, 180.0, 0.001)
	assert_eq(cpu.gravity, Vector3(0.0, -3.0, 0.0))
	assert_eq(cpu.process_mode, Node.PROCESS_MODE_ALWAYS, "particles run during normal play")


func test_poise_break_spawns_a_ring_that_frees_itself() -> void:
	var actor := Node3D.new()
	add_child_autofree(actor)
	actor.global_position = Vector3(2.0, 0.0, 3.0)
	var before: int = _feedback.get_child_count()
	EventBus.poise_broken.emit(actor)
	assert_eq(_feedback.get_child_count(), before + 1)
	var ring: StaggerRing = _feedback.get_child(before) as StaggerRing
	assert_eq(ring.global_position, Vector3(2.0, HitFeedback.CHEST_HEIGHT, 3.0))
	await wait_seconds(StaggerRing.LIFETIME + 0.3)
	assert_eq(_feedback.get_child_count(), before)


func _hit(target: Node, amount: float) -> DamageInfo:
	var info: DamageInfo = DamageInfo.new()
	info.target = target
	info.amount = amount
	info.final_amount = amount
	info.hit_position = Vector3.ZERO
	return info
