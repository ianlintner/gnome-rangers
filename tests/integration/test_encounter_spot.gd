extends GutTest
## Integration coverage for the reusable encounter spot: spawner + engagement,
## one-attacker token, cleared latch and the death/rest reset rules. No level is
## loaded; skirmishers are the real scene and the player is a minimal test body.

const SPOT_SCENE: PackedScene = preload("res://levels/encounters/encounter_spot.tscn")
const SKIRMISHER_SCENE: PackedScene = preload(
	"res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn"
)
const SPEAR_SCENE: PackedScene = preload("res://actors/enemies/goblin_spear/goblin_spear.tscn")

var _arena: Node3D = null
var _spot: EncounterSpot = null


func before_each() -> void:
	GameState.clear()
	_arena = Node3D.new()
	add_child_autofree(_arena)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 120)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	_arena.add_child(floor_body)


func after_each() -> void:
	GameState.clear()


func _make_spot(
	mob_count: int, position: Vector3 = Vector3.ZERO, pair: bool = false
) -> EncounterSpot:
	var spot := SPOT_SCENE.instantiate() as EncounterSpot
	var scenes: Array[PackedScene] = []
	var offsets: Array[Vector3] = []
	for i: int in range(mob_count):
		scenes.append(SPEAR_SCENE if pair and i == 1 else SKIRMISHER_SCENE)
		offsets.append(Vector3(float(i) * 2.0 - 1.0, 0.0, 0.0))
	spot.mob_scenes = scenes
	spot.spawn_offsets = offsets
	_arena.add_child(spot)
	spot.global_position = position
	return spot


func _make_player(position: Vector3 = Vector3(0, 0, -2.0)) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = "Player"
	body.add_to_group(&"player")
	body.collision_layer = 2
	body.collision_mask = 1
	var health := HealthComponent.new()
	health.name = "Health"
	health.max_health = 500.0
	body.add_child(health)
	health.reset()
	var poise := PoiseComponent.new()
	poise.name = "Poise"
	poise.max_poise = 500.0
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
	var body_shape := CollisionShape3D.new()
	var body_capsule := CapsuleShape3D.new()
	body_capsule.radius = 0.35
	body_capsule.height = 1.2
	body_shape.shape = body_capsule
	body_shape.position = Vector3(0, 0.6, 0)
	body.add_child(body_shape)
	_arena.add_child(body)
	body.global_position = position
	return body


func _kill(mob: MobBase) -> void:
	var info := DamageInfo.new()
	info.amount = 1000.0
	(mob.get_node("HurtboxBody") as BossHurtbox).receive_damage(info)


func test_spot_spawns_mobs_at_offsets_with_attack_gate_and_home() -> void:
	_spot = _make_spot(2)
	await wait_physics_frames(3)
	assert_eq(_spot.mobs.size(), 2, "spot spawned one mob per scene")
	var index: int = 0
	for mob: MobBase in _spot.mobs:
		assert_true(mob is MobBase)
		assert_true(mob.attack_gate.is_valid(), "spot supplied an attack gate")
		assert_almost_eq(
			mob.global_position.distance_to(
				_spot.global_position + Vector3(float(index) * 2.0 - 1.0, 0.0, 0.0)
			),
			0.0,
			0.6,
			"mob spawned at its offset"
		)
		assert_almost_eq(
			mob.home_position.distance_to(
				_spot.global_position + Vector3(float(index) * 2.0 - 1.0, 0.0, 0.0)
			),
			0.0,
			0.01,
			"spot seeded home_position"
		)
		index += 1


func test_player_entering_trigger_engages_all_live_mobs_once() -> void:
	_spot = _make_spot(2)
	await wait_physics_frames(3)
	watch_signals(_spot)
	_make_player()
	await wait_physics_frames(4)
	assert_true(_spot.is_engaged(), "spot engaged on player entry")
	assert_signal_emit_count(_spot, "engaged", 1)
	for mob: MobBase in _spot.mobs:
		assert_true(mob.engaged, "mob engaged by the spot")
		assert_not_null(mob.target, "mob was given the player as target")
	# Re-entering / staying in range must not re-engage a latched spot.
	await wait_physics_frames(10)
	assert_signal_emit_count(_spot, "engaged", 1)


func test_one_attacker_token_never_allows_two_simultaneous_attacks() -> void:
	_spot = _make_spot(2)
	await wait_physics_frames(3)
	_make_player()
	var saw_attack: Array[bool] = [false, false]
	for _i: int in range(60 * 10):
		await wait_physics_frames(1)
		var attackers: int = 0
		var index: int = 0
		for mob: MobBase in _spot.mobs:
			if mob.state_machine.current_state_name == &"Attack":
				attackers += 1
				saw_attack[index] = true
			index += 1
		assert_lte(attackers, 1, "two mobs attacked at once")
	assert_true(saw_attack[0] or saw_attack[1], "no mob ever attacked during the window")


func test_one_attacker_token_holds_with_a_skirmisher_spear_pair() -> void:
	_spot = _make_spot(2, Vector3.ZERO, true)
	await wait_physics_frames(3)
	assert_eq(_spot.mobs.size(), 2)
	assert_true(_spot.mobs[0].stats.max_health > _spot.mobs[1].stats.max_health)
	# Stand closer to the spear so it claims the one-attacker token first; the assertion
	# below then proves the new mob actually attacks, not just the skirmisher.
	_make_player(Vector3(1.0, 0.0, -1.0))
	var saw_attack: Array[bool] = [false, false]
	for _i: int in range(60 * 12):
		await wait_physics_frames(1)
		# The gate is sticky: the skirmisher keeps the token until it leaves Attack.
		# Kill it mid-window so the spear must take over, then verify it attacks.
		if _i == 60 * 5 and not _spot.mobs[0].health.is_dead():
			_kill(_spot.mobs[0])
		var attackers: int = 0
		var index: int = 0
		for mob: MobBase in _spot.mobs:
			if mob.state_machine.current_state_name == &"Attack":
				attackers += 1
				saw_attack[index] = true
			index += 1
		assert_lte(attackers, 1, "pair let two mobs attack at once")
	assert_true(saw_attack[1], "pair spear never attacked during the window")


func test_cleared_latch_when_all_mobs_die() -> void:
	_spot = _make_spot(2)
	await wait_physics_frames(3)
	watch_signals(_spot)
	watch_signals(EventBus)
	_kill(_spot.mobs[0])
	await wait_physics_frames(2)
	assert_false(_spot.is_cleared(), "one death is not a clear")
	_kill(_spot.mobs[1])
	await wait_physics_frames(2)
	assert_true(_spot.is_cleared(), "all mobs dead latches cleared")
	assert_signal_emit_count(_spot, "cleared", 1)
	assert_signal_emit_count(EventBus, "encounter_cleared", 1)
	_kill(_spot.mobs[1])
	await wait_physics_frames(2)
	assert_signal_emit_count(_spot, "cleared", 1, "clear latches once")


func test_player_died_revives_uncleared_spot_but_not_cleared_spot() -> void:
	var uncleared := _make_spot(2, Vector3(0, 0, 0))
	var cleared := _make_spot(2, Vector3(30, 0, 0))
	await wait_physics_frames(3)
	_kill(uncleared.mobs[0])
	_kill(cleared.mobs[0])
	_kill(cleared.mobs[1])
	await wait_physics_frames(2)
	assert_false(uncleared.is_cleared(), "one death left the spot uncleared")
	assert_true(cleared.is_cleared())
	EventBus.player_died.emit()
	await wait_physics_frames(3)
	assert_false(uncleared.mobs[0].health.is_dead(), "uncleared mob revived on death")
	assert_almost_eq(uncleared.mobs[0].health.current, 70.0, 0.01)
	assert_false(uncleared.mobs[0].engaged, "revived mob is disengaged")
	assert_lt(uncleared.mobs[0].global_position.distance_to(uncleared.mobs[0].home_position), 0.01)
	assert_true(cleared.mobs[0].health.is_dead(), "cleared spot stays cleared on death")


func test_run_reset_revives_cleared_spot_at_home() -> void:
	_spot = _make_spot(2)
	await wait_physics_frames(3)
	_make_player()
	await wait_physics_frames(3)
	_kill(_spot.mobs[0])
	_kill(_spot.mobs[1])
	await wait_physics_frames(2)
	assert_true(_spot.is_cleared())
	GameState.reset_run()
	await wait_physics_frames(3)
	assert_false(_spot.is_cleared(), "new run clears the latch")
	assert_false(_spot.is_engaged(), "spot is no longer engaged")
	for mob: MobBase in _spot.mobs:
		assert_false(mob.health.is_dead(), "run reset revived a cleared mob")
		assert_almost_eq(mob.health.current, 70.0, 0.01, "full HP after run reset")
		assert_false(mob.engaged, "mobs disengaged after run reset")
		assert_lt(mob.global_position.distance_to(mob.home_position), 0.01, "mobs back home")


func test_leashed_mobs_return_home_and_disengage_the_spot() -> void:
	_spot = _make_spot(1)
	await wait_physics_frames(3)
	var player := _make_player()
	await wait_physics_frames(4)
	assert_true(_spot.is_engaged())
	player.global_position = Vector3(0, 0, -90.0)
	for _i: int in range(60 * 12):
		await wait_physics_frames(1)
		if not _spot.is_engaged():
			break
	assert_false(_spot.is_engaged(), "spot disengaged when every live mob walked home")
	assert_false(_spot.mobs[0].engaged, "mob dropped its target after leash-out")
	assert_lt(
		_spot.mobs[0].global_position.distance_to(_spot.mobs[0].home_position),
		1.0,
		"mob returned to its home anchor"
	)
