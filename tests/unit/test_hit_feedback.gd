extends GutTest
## Hit feedback: one listener handles a synthetic DamageInfo; camera shake is damage-scaled
## and clamped. No gameplay state is touched.

const FEEDBACK_SCENE: PackedScene = preload("res://fx/hit_feedback/hit_feedback.tscn")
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
