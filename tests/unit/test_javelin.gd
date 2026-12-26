extends GutTest
## Pooled enemy javelins: reuse, faction pass-through, hit delivery and resets.

const THROW: AttackData = preload("res://actors/bosses/briar_hunter/attacks/javelin_throw.tres")
const MOUNT: PackedScene = preload("res://actors/mount/cat_mount.tscn")
const PLAYER: PackedScene = preload("res://actors/player/player.tscn")
const ORIGIN := Vector3(0.0, 0.5, 0.0)
const SPEED: float = 22.0

var _pool: JavelinPool = null
var _thrower: Node3D = null


func before_each() -> void:
	GameState.clear()
	_thrower = Node3D.new()
	add_child_autofree(_thrower)
	_pool = JavelinPool.new()
	add_child_autofree(_pool)


func after_each() -> void:
	GameState.clear()


func _dummy(faction: StringName, z: float) -> HurtboxComponent:
	var actor := Node3D.new()
	var health := HealthComponent.new()
	health.name = "Health"
	health.max_health = 100.0
	actor.add_child(health)
	var hurtbox := HurtboxComponent.new()
	hurtbox.faction = faction
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 1.0, 0.5)
	shape.shape = box
	hurtbox.add_child(shape)
	actor.add_child(hurtbox)
	actor.position = Vector3(0.0, ORIGIN.y, z)
	add_child_autofree(actor)
	health.reset()
	return hurtbox


func _launch() -> Javelin:
	return _pool.launch(THROW, ORIGIN, Vector3.FORWARD, SPEED, _thrower)


func test_pool_preallocates_and_reuses_javelins() -> void:
	assert_eq(_pool.idle_count(), JavelinPool.POOL_SIZE)
	var children: int = _pool.get_child_count()
	var first: Javelin = _launch()
	_pool.release(first)
	assert_same(_launch(), first, "the released javelin is thrown again")
	assert_eq(_pool.get_child_count(), children, "a throw allocates nothing")


func test_exhausted_pool_recycles_the_oldest_for_a_full_volley() -> void:
	var thrown: Array[Javelin] = []
	for _i: int in JavelinPool.POOL_SIZE:
		thrown.append(_launch())
	for index: int in 3:
		assert_same(_launch(), thrown[index], "oldest first")
	assert_eq(_pool.active_javelins().size(), JavelinPool.POOL_SIZE)
	assert_eq(_pool.get_child_count(), JavelinPool.POOL_SIZE)


func test_passes_friendly_hurtboxes_and_hits_the_player_side() -> void:
	var friend: HurtboxComponent = _dummy(&"enemy", -2.0)
	var victim: HurtboxComponent = _dummy(&"player", -4.0)
	await wait_physics_frames(2)
	var javelin: Javelin = _launch()
	await wait_physics_frames(30)
	assert_almost_eq(friend.health.current, 100.0, 0.01, "friendly untouched")
	assert_almost_eq(victim.health.current, 100.0 - THROW.damage, 0.01)
	assert_false(javelin.active, "returned to the pool on hit")
	assert_eq(_pool.idle_count(), JavelinPool.POOL_SIZE)


func test_a_crowd_of_friendlies_in_one_step_hides_nobody() -> void:
	var friends: Array[HurtboxComponent] = []
	for index: int in 6:
		friends.append(_dummy(&"enemy", -1.0 - index))
	var victim: HurtboxComponent = _dummy(&"player", -8.0)
	await wait_physics_frames(2)
	var javelin: Javelin = _pool.launch(THROW, ORIGIN, Vector3.FORWARD, 600.0, _thrower)
	await wait_physics_frames(3)
	assert_almost_eq(victim.health.current, 100.0 - THROW.damage, 0.01)
	assert_almost_eq(friends[5].health.current, 100.0, 0.01)
	assert_false(javelin.active)


func test_a_muzzle_inside_cover_hits_the_cover() -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 1.0)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0.0, ORIGIN.y, -1.2)
	add_child_autofree(wall)
	var victim: HurtboxComponent = _dummy(&"player", -4.0)
	await wait_physics_frames(2)
	var muzzle := Vector3(0.0, ORIGIN.y, -1.2)
	_pool.launch(THROW, muzzle, Vector3.FORWARD, SPEED, _thrower, INF, ORIGIN)
	await wait_physics_frames(30)
	assert_almost_eq(victim.health.current, 100.0, 0.01)


func test_no_number_of_friendlies_hides_the_target() -> void:
	for index: int in 40:
		_dummy(&"enemy", -1.0 - index * 0.1)
	var victim: HurtboxComponent = _dummy(&"player", -8.0)
	await wait_physics_frames(2)
	var javelin: Javelin = _pool.launch(THROW, ORIGIN, Vector3.FORWARD, 600.0, _thrower)
	await wait_physics_frames(3)
	assert_almost_eq(victim.health.current, 100.0 - THROW.damage, 0.01)
	assert_false(javelin.active)


func test_the_breech_sweep_only_stops_at_cover() -> void:
	var bystander: HurtboxComponent = _dummy(&"player", -0.6)
	await wait_physics_frames(2)
	var muzzle := Vector3(0.0, ORIGIN.y, -1.2)
	_pool.launch(THROW, muzzle, Vector3.FORWARD, SPEED, _thrower, INF, ORIGIN)
	await wait_physics_frames(30)
	assert_almost_eq(bystander.health.current, 100.0, 0.01, "behind the lane start")


func test_a_target_standing_on_the_muzzle_is_hit() -> void:
	var victim: HurtboxComponent = _dummy(&"player", -1.2)
	await wait_physics_frames(2)
	var muzzle := Vector3(0.0, ORIGIN.y, -1.2)
	_pool.launch(THROW, muzzle, Vector3.FORWARD, SPEED, _thrower, INF, ORIGIN)
	await wait_physics_frames(3)
	assert_almost_eq(victim.health.current, 100.0 - THROW.damage, 0.01)


func test_stops_at_its_maximum_range() -> void:
	var victim: HurtboxComponent = _dummy(&"player", -6.0)
	await wait_physics_frames(2)
	var javelin: Javelin = _pool.launch(THROW, ORIGIN, Vector3.FORWARD, SPEED, _thrower, 3.0)
	await wait_physics_frames(30)
	assert_false(javelin.active)
	assert_almost_eq(victim.health.current, 100.0, 0.01)


func _assert_real_actor_is_hit(scene: PackedScene) -> void:
	var actor: Node3D = scene.instantiate() as Node3D
	add_child_autofree(actor)
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	actor.global_position = Vector3(0.0, 0.0, -4.0)
	var health: HealthComponent = actor.get_node("Health") as HealthComponent
	var hurtbox: HurtboxComponent = actor.get_node("Hurtbox") as HurtboxComponent
	hurtbox.process_mode = Node.PROCESS_MODE_ALWAYS
	await wait_physics_frames(2)
	var before: float = health.current
	_launch()
	await wait_physics_frames(30)
	assert_lt(health.current, before, "%s takes the javelin" % actor.name)


func test_hits_the_player_scene() -> void:
	await _assert_real_actor_is_hit(PLAYER)


func test_hits_the_mount_scene() -> void:
	await _assert_real_actor_is_hit(MOUNT)


func test_times_out_back_into_the_pool() -> void:
	var javelin: Javelin = _launch()
	javelin._physics_process(Javelin.LIFETIME + 0.1)
	assert_false(javelin.active)
	assert_eq(_pool.idle_count(), JavelinPool.POOL_SIZE)


func test_run_reset_and_boss_defeat_clear_the_air() -> void:
	_launch()
	_launch()
	GameState.reset_run()
	assert_eq(_pool.active_javelins().size(), 0, "run reset")
	_launch()
	EventBus.boss_defeated.emit(null)
	assert_eq(_pool.active_javelins().size(), 0, "boss defeated")
	assert_eq(_pool.idle_count(), JavelinPool.POOL_SIZE)
