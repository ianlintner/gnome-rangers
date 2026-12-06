extends GutTest
## Mob actor contract: a MobBase must not win the run on death, must not subscribe
## to the global reset signals, honours an attack gate, leashes to home and revives.

const MOB_SCRIPT: Script = preload("res://actors/enemies/mob_base/mob_base.gd")
const STATS: CombatStats = preload("res://actors/enemies/goblin_skirmisher/skirmisher_stats.tres")
const LIGHT_1: AttackData = preload("res://actors/player/attacks/light_1.tres")
const LIGHT_2: AttackData = preload("res://actors/player/attacks/light_2.tres")
const LIGHT_3: AttackData = preload("res://actors/player/attacks/light_3.tres")
const SKIRMISHER_MOVE: BossMoveData = preload(
	"res://actors/enemies/goblin_skirmisher/moves/light_1.tres"
)

var _mob: BossBase = null
var _floor: StaticBody3D = null


func before_each() -> void:
	GameState.clear()
	_floor = StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 120)
	floor_shape.shape = box
	_floor.add_child(floor_shape)
	_floor.position = Vector3(0, -0.5, 0)
	add_child_autofree(_floor)
	_mob = _make_mob()
	add_child_autofree(_mob)
	_mob.global_position = Vector3(0, 0, 0)
	await wait_physics_frames(2)


func after_each() -> void:
	GameState.clear()


func _make_mob() -> BossBase:
	var body := CharacterBody3D.new()
	body.name = "Skirmisher"
	body.collision_layer = 4
	body.collision_mask = 1
	body.set_script(MOB_SCRIPT)
	var stats := STATS
	body.set("stats", stats)
	var moves: Array[BossMoveData] = [SKIRMISHER_MOVE]
	body.set("base_moves", moves)
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.6
	collision.shape = capsule
	collision.position = Vector3(0, 0.8, 0)
	body.add_child(collision)
	var model := Node3D.new()
	model.name = "Model"
	body.add_child(model)
	var anim := AnimationPlayer.new()
	anim.name = "AnimationPlayer"
	model.add_child(anim)
	for component: Array in [
		["Health", "res://core/components/health_component.gd"],
		["Poise", "res://core/components/poise_component.gd"],
		["AttackRunner", "res://core/components/attack_runner.gd"],
		["BossBrain", "res://actors/bosses/boss_base/boss_brain.gd"],
		["PhaseController", "res://actors/bosses/boss_base/boss_phase_controller.gd"],
	]:
		var node := Node.new()
		node.name = component[0]
		node.set_script(load(component[1]) as Script)
		body.add_child(node)
	var hitbox := Area3D.new()
	hitbox.name = "Hitbox"
	hitbox.set_script(load("res://core/components/hitbox_component.gd") as Script)
	body.add_child(hitbox)
	var hurtbox := Area3D.new()
	hurtbox.name = "HurtboxBody"
	hurtbox.set_script(load("res://actors/bosses/boss_base/boss_hurtbox.gd") as Script)
	body.add_child(hurtbox)
	var shape := CollisionShape3D.new()
	var hit_shape := CapsuleShape3D.new()
	hit_shape.radius = 0.4
	hit_shape.height = 1.6
	shape.shape = hit_shape
	shape.position = Vector3(0, 0.8, 0)
	hurtbox.add_child(shape)
	var sm := StateMachine.new()
	sm.name = "StateMachine"
	body.add_child(sm)
	for state_name: String in [
		"Idle", "Approach", "Strafe", "Attack", "Staggered", "PhaseTransition", "Dead"
	]:
		var state := Node.new()
		state.name = state_name
		var path: String = state_name
		if state_name == "PhaseTransition":
			path = "phase_transition"
		state.set_script(
			load("res://actors/bosses/boss_base/states/%s_state.gd" % path.to_lower()) as Script
		)
		sm.add_child(state)
	var lock := Node3D.new()
	lock.name = "LockOnTarget"
	lock.set_script(load("res://core/components/lock_on_target.gd") as Script)
	body.add_child(lock)
	return body as BossBase


func _target_at(position: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = "Player"
	body.collision_layer = 2
	var health := HealthComponent.new()
	health.name = "Health"
	health.max_health = 100.0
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
	capsule.radius = 0.3
	capsule.height = 1.0
	shape.shape = capsule
	shape.position = Vector3(0, 0.5, 0)
	hurtbox.add_child(shape)
	add_child_autofree(body)
	body.global_position = position
	return body


func _damage_mob(amount: float, poise_damage: float = 0.0) -> void:
	var info := DamageInfo.new()
	info.amount = amount
	info.poise_damage = poise_damage
	(_mob.get_node("HurtboxBody") as BossHurtbox).receive_damage(info)


func test_killing_a_mob_does_not_mark_won_or_emit_boss_defeated() -> void:
	watch_signals(EventBus)
	_mob.health.take_damage(_mob.health.current)
	assert_true(_mob.health.is_dead())
	assert_false(GameState.is_won(), "mob death must not win the run")
	assert_signal_not_emitted(EventBus, "boss_defeated")
	assert_signal_emit_count(EventBus, "actor_died", 1)


func test_player_died_and_run_reset_do_not_revive_a_mob() -> void:
	_mob.health.take_damage(_mob.health.current)
	EventBus.player_died.emit()
	await wait_physics_frames(2)
	assert_true(_mob.health.is_dead(), "player death must not revive a mob")
	GameState.reset_run()
	await wait_physics_frames(2)
	assert_true(_mob.health.is_dead(), "run reset alone must not revive a mob")


func test_attack_gate_false_keeps_the_mob_out_of_attack_state() -> void:
	var target := _target_at(Vector3(0, 0, -2.0))
	watch_signals(_mob)
	_mob.attack_gate = func() -> bool: return false
	_mob.engage(target)
	for _i: int in range(60 * 4):
		await wait_physics_frames(1)
		assert_ne(_mob.state_machine.current_state_name, &"Attack")
	assert_lt(_mob.distance_to_target(), 3.0, "mob closed to attack range")
	assert_signal_not_emitted(_mob, "windup_started")


func test_attack_gate_true_lets_the_mob_attack() -> void:
	var target := _target_at(Vector3(0, 0, -2.0))
	watch_signals(_mob)
	_mob.attack_gate = func() -> bool: return true
	_mob.engage(target)
	var saw_attack: bool = false
	for _i: int in range(60 * 4):
		await wait_physics_frames(1)
		if _mob.state_machine.current_state_name == &"Attack":
			saw_attack = true
			break
	assert_true(
		saw_attack or get_signal_emit_count(_mob, "windup_started") > 0,
		"mob never entered Attack with an open gate"
	)


func test_leash_disengages_and_returns_home() -> void:
	_mob.home_position = Vector3(10, 0, 0)
	_mob.global_position = _mob.home_position
	_mob.leash_radius = 3.0
	var target := _target_at(Vector3(0, 0, 0))
	_mob.engage(target)
	await wait_physics_frames(10)
	target.global_position = Vector3(-30, 0, 0)
	for _i: int in range(60 * 8):
		await wait_physics_frames(1)
		if _mob.global_position.distance_to(_mob.home_position) < 1.0:
			break
	assert_false(_mob.engaged, "mob should disengage when the target leaves the leash")
	assert_null(_mob.target, "mob should drop its target when leashed")
	assert_lt(_mob.global_position.distance_to(_mob.home_position), 1.0, "mob did not walk home")


func test_dead_mob_does_not_slide_home_after_target_leaves_leash() -> void:
	_mob.home_position = Vector3(10, 0, 0)
	_mob.global_position = Vector3(12, 0, 0)
	_mob.leash_radius = 3.0
	var target := _target_at(_mob.global_position + Vector3(0, 0, 1))
	_mob.engage(target)
	await wait_physics_frames(2)
	_mob.health.take_damage(_mob.health.current)
	await wait_physics_frames(2)
	var corpse_position: Vector3 = _mob.global_position
	target.global_position = Vector3(40, 0, 0)
	for _i: int in range(60):
		await wait_physics_frames(1)
	assert_lt(
		_mob.global_position.distance_to(corpse_position),
		0.05,
		"a dead mob must stay where it fell, not slide home"
	)
	assert_false(_mob.returning_home, "a corpse must never enter the return-home path")


func test_reengaging_while_returning_home_cancels_the_return() -> void:
	_mob.home_position = Vector3(10, 0, 0)
	_mob.global_position = Vector3(11.8, 0, 0)
	_mob.leash_radius = 3.0
	var target := _target_at(_mob.global_position + Vector3(0, 0, 1))
	_mob.engage(target)
	await wait_physics_frames(10)
	target.global_position = Vector3(40, 0, 0)
	for _i: int in range(20):
		await wait_physics_frames(1)
		if _mob.returning_home:
			break
	assert_true(_mob.returning_home, "mob should be walking home after a leash-out")
	var fresh_target := _target_at(_mob.global_position + Vector3(1, 0, 0))
	_mob.engage(fresh_target)
	assert_false(_mob.returning_home, "re-engaging must cancel the walk home")
	for _i: int in range(30):
		await wait_physics_frames(1)
	assert_false(_mob.returning_home, "mob resumed walking home after re-engage")
	assert_true(_mob.engaged, "mob stayed engaged after re-engage")
	assert_eq(_mob.target, fresh_target)


func test_player_light_chain_kills_a_skirmisher_in_three_to_six_hits() -> void:
	var total: float = 0.0
	var hits: int = 0
	var chain: Array[AttackData] = [LIGHT_1, LIGHT_2, LIGHT_3]
	watch_signals(_mob.poise)
	while not _mob.health.is_dead() and hits < 10:
		var attack: AttackData = chain[hits % chain.size()]
		total += attack.damage
		_damage_mob(attack.damage, attack.poise_damage)
		hits += 1
		await wait_physics_frames(1)
	assert_true(_mob.health.is_dead(), "light chain did not kill the skirmisher")
	assert_between(hits, 3, 6, "light hits needed to kill")
	assert_signal_emitted(_mob.poise, "poise_broken")


func test_dead_mob_stops_blocking_movement_and_revive_restores_collision() -> void:
	assert_eq(_mob.collision_layer, 4, "live mob occupies the mob collision layer")
	_mob.health.take_damage(_mob.health.current)
	await wait_physics_frames(2)
	assert_eq(_mob.collision_layer, 0, "a dead mob must not block the cat or player")
	_mob.revive_at_home()
	await wait_physics_frames(2)
	assert_eq(_mob.collision_layer, 4, "revive must make the mob solid again")


func test_revive_at_home_restores_health_idle_and_position() -> void:
	_mob.home_position = Vector3(5, 0, 5)
	_mob.global_position = _mob.home_position
	_mob.health.take_damage(_mob.health.current)
	_mob.engaged = true
	_mob.target = _target_at(Vector3(0, 0, 0))
	await wait_physics_frames(2)
	_mob.revive_at_home()
	await wait_physics_frames(2)
	assert_false(_mob.health.is_dead(), "revive restored health")
	assert_almost_eq(_mob.health.current, _mob.health.max_health, 0.01)
	assert_eq(_mob.state_machine.current_state_name, &"Idle")
	assert_almost_eq(_mob.global_position.distance_to(Vector3(5, 0, 5)), 0.0, 0.01)
	assert_false(_mob.engaged)
	assert_null(_mob.target)
