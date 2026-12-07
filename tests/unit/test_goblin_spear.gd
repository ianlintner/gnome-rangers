extends GutTest
## Goblin spear: the spot-2 escalation. It must be a MobBase with its own slower,
## longer-reach moves, a distinct palette tint, and it must die in 3–6 player light
## hits, poise-break once, never mark the run won.

const MOB_SCRIPT: Script = preload("res://actors/enemies/mob_base/mob_base.gd")
const STATS: CombatStats = preload("res://actors/enemies/goblin_spear/spear_stats.tres")
const LUNGE: BossMoveData = preload("res://actors/enemies/goblin_spear/moves/lunge.tres")
const POKE: BossMoveData = preload("res://actors/enemies/goblin_spear/moves/poke.tres")
const SKIRMISHER_STATS: CombatStats = preload(
	"res://actors/enemies/goblin_skirmisher/skirmisher_stats.tres"
)
const LIGHT_1: AttackData = preload("res://actors/player/attacks/light_1.tres")
const LIGHT_2: AttackData = preload("res://actors/player/attacks/light_2.tres")
const LIGHT_3: AttackData = preload("res://actors/player/attacks/light_3.tres")
const SPEAR_SCENE: PackedScene = preload("res://actors/enemies/goblin_spear/goblin_spear.tscn")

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
	body.name = "GoblinSpear"
	body.collision_layer = 4
	body.collision_mask = 1
	body.set_script(MOB_SCRIPT)
	body.set("stats", STATS)
	body.set("base_moves", [POKE, LUNGE] as Array[BossMoveData])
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


func _damage_mob(amount: float, poise_damage: float = 0.0) -> void:
	var info := DamageInfo.new()
	info.amount = amount
	info.poise_damage = poise_damage
	(_mob.get_node("HurtboxBody") as BossHurtbox).receive_damage(info)


func test_spear_stats_differ_from_skirmisher_and_stay_in_mob_band() -> void:
	assert_almost_eq(STATS.max_health, 55.0, 15.0, "spear starts around 55 HP")
	assert_almost_eq(STATS.poise_max, 15.0, 5.0, "spear starts around 15 poise")
	assert_lt(STATS.max_health, SKIRMISHER_STATS.max_health, "spear is a lighter variant")


func test_lunge_reaches_further_and_is_slower_than_the_short_poke() -> void:
	assert_gt(LUNGE.max_range, POKE.max_range, "longer-reach lunge")
	assert_gt(LUNGE.attack.windup, POKE.attack.windup, "lunge has a clear windup")
	assert_gt(LUNGE.attack.recovery, POKE.attack.recovery, "lunge is punishable on recovery")
	assert_gt(LUNGE.cooldown, POKE.cooldown)


func test_spear_scene_uses_mob_base_and_own_stats() -> void:
	var spear := SPEAR_SCENE.instantiate() as MobBase
	assert_not_null(spear, "scene instantiates a MobBase")
	assert_not_null(spear.get_node("Health"))
	assert_not_null(spear.get_node("Poise"))
	assert_eq(spear.stats, STATS, "scene carries the spear stats resource")
	assert_eq(spear.base_moves.size(), 2, "poke and lunge")
	assert_gt(spear.leash_radius, 0.0)
	spear.free()


func test_player_light_chain_kills_a_spear_in_three_to_six_hits_and_breaks_poise_once() -> void:
	var hits: int = 0
	var chain: Array[AttackData] = [LIGHT_1, LIGHT_2, LIGHT_3]
	watch_signals(_mob.poise)
	while not _mob.health.is_dead() and hits < 10:
		var attack: AttackData = chain[hits % chain.size()]
		_damage_mob(attack.damage, attack.poise_damage)
		hits += 1
		await wait_physics_frames(1)
	assert_true(_mob.health.is_dead(), "light chain did not kill the spear")
	assert_between(hits, 3, 6, "light hits needed to kill the spear")
	assert_signal_emit_count(_mob.poise, "poise_broken", 1, "spear breaks poise once")


func test_killing_a_spear_never_marks_the_run_won() -> void:
	watch_signals(EventBus)
	_mob.health.take_damage(_mob.health.current)
	assert_true(_mob.health.is_dead())
	assert_false(GameState.is_won(), "spear death must not win the run")
	assert_signal_not_emitted(EventBus, "boss_defeated")
	assert_signal_emit_count(EventBus, "actor_died", 1)
