extends GutTest
## Skarn in an empty arena: range bands, lane telegraphs, javelins, movement, poise,
## death and music dispatch.

const SKARN: PackedScene = preload("res://actors/bosses/briar_hunter/skarn.tscn")
const MOVES: String = "res://actors/bosses/briar_hunter/moves/%s.tres"

var _boss: Skarn = null
var _player: Node3D = null


func before_each() -> void:
	GameState.clear()
	_boss = SKARN.instantiate() as Skarn
	_boss.gravity = 0.0
	add_child_autofree(_boss)
	_player = Node3D.new()
	add_child_autofree(_player)
	_player.global_position = Vector3(0.0, 0.0, -14.0)
	# Drive the moves by hand: the FSM must not pick its own.
	_boss.state_machine.process_mode = Node.PROCESS_MODE_DISABLED
	_boss.target = _player


func after_each() -> void:
	EventBus.boss_defeated.emit(null)
	GameState.clear()
	for child: Node in get_children():
		if child is DeathBurst:
			child.free()


func _move(id: String) -> BossMoveData:
	return load(MOVES % id) as BossMoveData


func _start(id: String) -> BossMoveData:
	var move: BossMoveData = _move(id)
	assert_true(_boss.start_move(move), id)
	return move


func _open_window(move: BossMoveData) -> void:
	_boss.runner.tick(move.attack.windup + 0.001)
	assert_eq(_boss.runner.phase, AttackRunner.Phase.ACTIVE)


func _ids(distance: float) -> Array[String]:
	var ids: Array[String] = []
	for move: BossMoveData in _boss.brain.available_moves(distance):
		ids.append(String(move.id))
	ids.sort()
	return ids


func _lane() -> LaneTelegraph:
	for child: Node in _boss.get_children():
		if child is LaneTelegraph and not child.is_queued_for_deletion():
			return child as LaneTelegraph
	return null


func _damage(amount: float, poise_damage: float = 0.0) -> void:
	var info := DamageInfo.new()
	info.amount = amount
	info.poise_damage = poise_damage
	(_boss.get_node("HurtboxBody") as BossHurtbox).receive_damage(info)


func test_scene_stats_and_silhouette() -> void:
	assert_almost_eq(_boss.health.max_health, 480.0, 0.01)
	assert_almost_eq(_boss.poise.max_poise, 45.0, 0.01)
	assert_eq(_boss.base_moves.size(), 5)
	assert_eq(_boss.javelins.idle_count(), JavelinPool.POOL_SIZE)
	assert_gt(_boss.get_node("Model/HunterGear").get_child_count(), 8)
	# The shared GLB faces +Z; Skarn's copy is turned to face the way he throws.
	assert_almost_eq((_boss.get_node("Model/GrukkGlb") as Node3D).basis.z.z, -1.0, 0.001)
	var figure: ActorFigureGround = _boss.get_node("FigureGround") as ActorFigureGround
	assert_eq(figure.role, ActorFigureGround.Role.HUNTER)
	assert_gt(figure.override_count(), 0)


func test_range_bands_pick_the_right_moves() -> void:
	assert_eq(_ids(2.5), ["backstep_vault", "briar_sweep"] as Array[String])
	assert_eq(_ids(7.0), ["javelin_throw", "spear_lunge"] as Array[String])
	assert_eq(_ids(14.0), ["javelin_throw"] as Array[String])
	_damage(480.0 * 0.5)
	assert_eq(_boss.phase_controller.phase, 2)
	assert_eq(_ids(14.0), ["javelin_throw", "javelin_volley"] as Array[String])


func test_throw_telegraphs_one_lane_then_launches_without_melee() -> void:
	var move: BossMoveData = _start("javelin_throw")
	var lane: LaneTelegraph = _lane()
	assert_not_null(lane)
	assert_eq(lane.lane_count(), 1)
	assert_almost_eq(lane.duration, move.attack.windup, 0.001)
	assert_eq(_boss.javelins.active_javelins().size(), 0, "nothing flies during windup")
	_open_window(move)
	assert_eq(_boss.javelins.active_javelins().size(), 1)
	assert_false(_boss.hitbox.active, "projectile moves never open the melee hitbox")
	assert_true(lane.is_flashing())
	await wait_seconds(LaneTelegraph.FLASH_SECONDS + 0.1)
	assert_false(is_instance_valid(lane), "freed after the flash")


func test_volley_fans_three_lanes_and_three_javelins() -> void:
	var move: BossMoveData = _start("javelin_volley")
	var lane: LaneTelegraph = _lane()
	assert_eq(lane.lane_count(), 3)
	_open_window(move)
	var thrown: Array[Javelin] = _boss.javelins.active_javelins()
	assert_eq(thrown.size(), 3)
	for index: int in 3:
		var flat: Vector3 = thrown[index].velocity
		flat.y = 0.0
		var yaw: float = Vector3.FORWARD.signed_angle_to(flat, Vector3.UP)
		assert_almost_eq(yaw, lane.lane_angle(index), 0.001, "javelin follows its lane")
		assert_almost_eq(rad_to_deg(yaw), LaneTelegraph.FAN_DEGREES[index], 0.1)


func test_cancel_frees_the_lane() -> void:
	_start("javelin_throw")
	var lane: LaneTelegraph = _lane()
	_boss.runner.cancel()
	assert_true(lane.is_queued_for_deletion())


func test_melee_moves_still_open_the_hitbox() -> void:
	_open_window(_start("briar_sweep"))
	assert_true(_boss.hitbox.active)


func _attack_velocity(id: String) -> Vector3:
	var move: BossMoveData = _start(id)
	assert_eq(_boss.attack_horizontal_velocity(0.016), Vector3.ZERO, "planted in windup")
	_open_window(move)
	_boss.state_machine.transition_to(&"Idle")
	var state: BossAttackState = _boss.state_machine.get_node("Attack") as BossAttackState
	state.physics_update(0.016)
	return _boss.velocity


func test_spear_lunge_bursts_forward() -> void:
	var velocity: Vector3 = _attack_velocity("spear_lunge")
	assert_almost_eq(velocity.z, -Skarn.LUNGE_SPEED, 0.01)
	assert_true(_boss.hitbox.active)


func test_backstep_vault_retreats_without_melee() -> void:
	var velocity: Vector3 = _attack_velocity("backstep_vault")
	assert_almost_eq(velocity.z, Skarn.VAULT_SPEED, 0.01)
	assert_false(_boss.hitbox.active)


func test_poise_breaks_at_45() -> void:
	_damage(1.0, 44.0)
	assert_false(_boss.poise.staggered)
	_damage(1.0, 1.0)
	assert_true(_boss.poise.staggered)


func test_death_clears_javelins_and_announces_once() -> void:
	_open_window(_start("javelin_throw"))
	watch_signals(EventBus)
	_damage(1000.0)
	assert_true(_boss.defeated)
	assert_signal_emit_count(EventBus, "boss_defeated", 1)
	assert_eq(_boss.javelins.active_javelins().size(), 0)


func test_engaging_skarn_plays_his_theme() -> void:
	EventBus.boss_engaged.emit(_boss)
	var director: Node = get_tree().root.get_node("MusicDirector")
	assert_eq(director.boss_player().stream.resource_path, _boss.music_stream_path)
