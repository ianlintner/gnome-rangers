extends GutTest
## Boss telegraph VFX: data-driven paths, ground placement, growth, interruption and cleanup.

const TELEGRAPH_SCENE: PackedScene = preload("res://fx/telegraph/telegraph.tscn")
const GRUKK_SCENE: PackedScene = preload("res://actors/bosses/orc_brute/grukk.tscn")
const MOVE_PATHS: Array[String] = [
	"res://actors/bosses/orc_brute/moves/slam.tres",
	"res://actors/bosses/orc_brute/moves/stomp.tres",
	"res://actors/bosses/orc_brute/moves/leaping_slam.tres",
]


func _boss() -> BossBase:
	var boss: BossBase = GRUKK_SCENE.instantiate() as BossBase
	add_child_autofree(boss)
	return boss


func _decal(boss: BossBase, move: BossMoveData) -> BossTelegraph:
	var telegraph: BossTelegraph = TELEGRAPH_SCENE.instantiate() as BossTelegraph
	add_child_autofree(telegraph)
	telegraph.configure(boss, move)
	return telegraph


func _first_telegraph(boss: BossBase) -> BossTelegraph:
	for child: Node in boss.get_children():
		if child is BossTelegraph:
			return child as BossTelegraph
	return null


func test_all_three_moves_have_a_loadable_windup_vfx_path() -> void:
	for path: String in MOVE_PATHS:
		var move: BossMoveData = load(path) as BossMoveData
		assert_not_null(move, path)
		assert_ne(move.windup_vfx_path, "", path)
		assert_true(ResourceLoader.exists(move.windup_vfx_path), path)
		var packed: PackedScene = load(move.windup_vfx_path) as PackedScene
		assert_not_null(packed, path)
		var instance: Node = packed.instantiate()
		assert_true(instance is BossTelegraph, path)
		instance.free()


func test_radius_and_duration_come_from_the_ground_hit_area() -> void:
	var boss: BossBase = _boss()
	# slam has a BOX 2.4x2.4 at z=-1.4: a 1.2 m ring at the strike point in front.
	var slam: BossMoveData = load(MOVE_PATHS[0]) as BossMoveData
	var slam_decal: BossTelegraph = _decal(boss, slam)
	assert_almost_eq(slam_decal.radius, 1.2, 0.001, "slam uses half the box width")
	assert_almost_eq(slam_decal.duration, slam.attack.windup, 0.001)
	var slam_strike: Vector3 = boss.global_transform * Vector3(0, BossTelegraph.GROUND_OFFSET, -1.4)
	assert_almost_eq(slam_decal.global_position.distance_to(slam_strike), 0.0, 0.001)
	# stomp has no box: radius 3.2 from its own capsule, centred on Grukk.
	var stomp: BossMoveData = load(MOVE_PATHS[1]) as BossMoveData
	var stomp_decal: BossTelegraph = _decal(boss, stomp)
	assert_almost_eq(stomp_decal.radius, 3.2, 0.001, "stomp uses its capsule radius")
	assert_almost_eq(stomp_decal.duration, stomp.attack.windup, 0.001)
	assert_almost_eq(
		stomp_decal.global_position.distance_to(
			boss.global_transform * Vector3(0, BossTelegraph.GROUND_OFFSET, 0)
		),
		0.0,
		0.001
	)
	# leaping_slam's hit_offset z=-2 is the landing target.
	var leap: BossMoveData = load(MOVE_PATHS[2]) as BossMoveData
	var leap_decal: BossTelegraph = _decal(boss, leap)
	assert_almost_eq(leap_decal.radius, 3.6, 0.001, "leap uses its capsule radius")
	assert_almost_eq(leap_decal.duration, leap.attack.windup, 0.001)
	var landing: Vector3 = boss.global_transform * Vector3(0, BossTelegraph.GROUND_OFFSET, -2)
	assert_almost_eq(leap_decal.global_position.distance_to(landing), 0.0, 0.001)


func test_ring_centres_on_strike_point_in_boss_local_space_when_rotated() -> void:
	# Grukk yaws toward the player. hit_offset is in HIS local space, so the ring
	# must follow that yaw; world-axis placement lands it beside the real hitbox.
	var boss: BossBase = _boss()
	boss.rotate_y(PI * 0.5)
	var slam: BossMoveData = load(MOVE_PATHS[0]) as BossMoveData
	var slam_decal: BossTelegraph = _decal(boss, slam)
	var slam_strike: Vector3 = boss.global_transform * Vector3(0, BossTelegraph.GROUND_OFFSET, -1.4)
	assert_almost_eq(slam_decal.global_position.distance_to(slam_strike), 0.0, 0.001)
	var leap: BossMoveData = load(MOVE_PATHS[2]) as BossMoveData
	var leap_decal: BossTelegraph = _decal(boss, leap)
	var landing: Vector3 = boss.global_transform * Vector3(0, BossTelegraph.GROUND_OFFSET, -2)
	assert_almost_eq(leap_decal.global_position.distance_to(landing), 0.0, 0.001)


func test_ring_grows_over_the_windup_and_reaches_full_radius() -> void:
	var boss: BossBase = _boss()
	var move: BossMoveData = load(MOVE_PATHS[0]) as BossMoveData
	var telegraph: BossTelegraph = _decal(boss, move)
	var fill: MeshInstance3D = telegraph.get_node("Fill") as MeshInstance3D
	assert_almost_eq(fill.scale.x, 0.0, 0.001, "starts empty")
	telegraph._process(move.attack.windup * 0.5)
	assert_almost_eq(fill.scale.x, telegraph.radius * 0.5, 0.01, "half windup, half radius")
	telegraph._process(move.attack.windup * 0.5)
	assert_almost_eq(fill.scale.x, telegraph.radius, 0.01, "full windup, full radius")
	assert_almost_eq(telegraph.elapsed, move.attack.windup, 0.001)


func test_starting_a_move_spawns_exactly_one_telegraph() -> void:
	var boss: BossBase = _boss()
	var move: BossMoveData = load(MOVE_PATHS[0]) as BossMoveData
	assert_true(boss.start_move(move))
	var telegraph: BossTelegraph = _first_telegraph(boss)
	assert_not_null(telegraph)
	assert_eq(telegraph.duration, move.attack.windup)
	var count: int = 0
	for child: Node in boss.get_children():
		if child is BossTelegraph:
			count += 1
	assert_eq(count, 1, "one windup spawns one decal")


func test_cancelling_the_move_frees_the_telegraph() -> void:
	var boss: BossBase = _boss()
	assert_true(boss.start_move(load(MOVE_PATHS[0]) as BossMoveData))
	var telegraph: BossTelegraph = _first_telegraph(boss)
	assert_not_null(telegraph)
	boss.runner.cancel()
	assert_true(telegraph.is_queued_for_deletion(), "cancel frees the decal immediately")


func test_boss_death_frees_the_telegraph() -> void:
	var boss: BossBase = _boss()
	assert_true(boss.start_move(load(MOVE_PATHS[1]) as BossMoveData))
	var telegraph: BossTelegraph = _first_telegraph(boss)
	assert_not_null(telegraph)
	boss.health.died.emit()
	assert_true(telegraph.is_queued_for_deletion(), "death frees the decal immediately")


func test_full_move_leaves_no_telegraph_behind() -> void:
	var boss: BossBase = _boss()
	boss.runner.process_mode = Node.PROCESS_MODE_DISABLED
	var move: BossMoveData = load(MOVE_PATHS[0]) as BossMoveData
	assert_true(boss.start_move(move))
	var telegraph: BossTelegraph = _first_telegraph(boss)
	assert_not_null(telegraph)
	var steps: int = ceili(move.attack.total_duration() / 0.05) + 2
	for _i: int in range(steps):
		boss.runner.tick(0.05)
	assert_false(boss.runner.is_busy())
	assert_true(telegraph.is_queued_for_deletion(), "impact flash ends the decal")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(get_tree().get_nodes_in_group(BossTelegraph.GROUP).size(), 0, "no decals leak")
