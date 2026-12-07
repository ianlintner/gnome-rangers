extends GutTest
## Integration coverage for the real goblin skirmisher scene: it must behave as a
## mob in combat (real moves, real hurtboxes, lock-on) without winning the run.

const SKIRMISHER_SCENE: PackedScene = preload(
	"res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn"
)

var _arena: Node3D = null
var _mob: MobBase = null


func before_each() -> void:
	GameState.clear()
	_arena = Node3D.new()
	add_child_autofree(_arena)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	_arena.add_child(floor_body)
	_mob = SKIRMISHER_SCENE.instantiate() as MobBase
	_arena.add_child(_mob)
	_mob.global_position = Vector3.ZERO
	await wait_physics_frames(3)


func after_each() -> void:
	GameState.clear()


func _make_player() -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = "Player"
	body.collision_layer = 2
	var health := HealthComponent.new()
	health.name = "Health"
	health.max_health = 60.0
	body.add_child(health)
	health.reset()
	var poise := PoiseComponent.new()
	poise.name = "Poise"
	poise.max_poise = 100.0
	body.add_child(poise)
	poise.reset()
	var hurtbox := HurtboxComponent.new()
	hurtbox.name = "Hurtbox"
	hurtbox.faction = &"player"
	body.add_child(hurtbox)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.2
	shape.shape = capsule
	shape.position = Vector3(0, 0.6, 0)
	hurtbox.add_child(shape)
	_arena.add_child(body)
	body.global_position = Vector3(0, 0, -2.2)
	return body


func test_real_skirmisher_has_lock_on_and_one_phase() -> void:
	assert_not_null(_mob.lock_target, "player needs a lock-on target on the skirmisher")
	assert_true(_mob.lock_target is LockOnTarget)
	assert_eq(_mob.phases.size(), 0, "mobs stay in one phase")
	assert_eq(_mob.brain.active_moves.size(), 3, "two light hits and one punishable heavy")
	assert_almost_eq(_mob.health.max_health, 70.0, 0.01)
	assert_almost_eq(_mob.poise.max_poise, 20.0, 0.01)


func test_real_skirmisher_lands_an_attack_without_ending_the_run() -> void:
	var player := _make_player()
	watch_signals(EventBus)
	watch_signals(_mob)
	_mob.engage(player)
	var player_health := player.get_node("Health") as HealthComponent
	var landed: bool = false
	# Give the real AI enough time to close and commit to a move: pathing can stall a
	# few seconds, but the assertion still requires an actual landed hit.
	for _i: int in range(60 * 10):
		await wait_physics_frames(1)
		if player_health.current < player_health.max_health:
			landed = true
			break
	assert_true(landed, "skirmisher never landed a hit on a stationary player")
	assert_false(GameState.is_won(), "mob attack must not win the run")
	assert_signal_not_emitted(EventBus, "boss_defeated")


func test_killing_the_real_skirmisher_releases_lock_on_and_emits_one_death() -> void:
	watch_signals(EventBus)
	var lock := _mob.lock_target
	var info := DamageInfo.new()
	info.amount = 1000.0
	_mob.get_node("HurtboxBody").receive_damage(info)
	await wait_physics_frames(2)
	assert_true(_mob.health.is_dead())
	assert_false(GameState.is_won())
	assert_signal_not_emitted(EventBus, "boss_defeated")
	assert_signal_emit_count(EventBus, "actor_died", 1)
	assert_false(lock.enabled, "dead mob must release lock-on")
	assert_eq(_mob.state_machine.current_state_name, &"Dead")


func test_revive_at_home_restores_the_real_scene() -> void:
	_mob.home_position = Vector3(4, 0, 4)
	_mob.global_position = _mob.home_position
	var info := DamageInfo.new()
	info.amount = 1000.0
	_mob.get_node("HurtboxBody").receive_damage(info)
	await wait_physics_frames(2)
	_mob.revive_at_home()
	await wait_physics_frames(2)
	assert_false(_mob.health.is_dead())
	assert_almost_eq(_mob.health.current, 70.0, 0.01)
	assert_almost_eq(_mob.poise.current, 0.0, 0.01)
	assert_true(_mob.lock_target.enabled)
	assert_eq(_mob.state_machine.current_state_name, &"Idle")
	assert_lt(_mob.global_position.distance_to(Vector3(4, 0, 4)), 0.01)
