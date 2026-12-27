extends GutTest
## Briar Hollow: landmarks, navmesh, vanguard glade, Skarn's arena and the render tiers.

const LEVEL: PackedScene = preload("res://levels/briar_hollow/briar_hollow.tscn")

var _level: BriarHollow = null
var _map: RID


func before_each() -> void:
	GameState.clear()
	_level = LEVEL.instantiate() as BriarHollow
	add_child_autofree(_level)
	_map = (_level.get_node("NavigationRegion3D") as NavigationRegion3D).get_navigation_map()
	# Headless async map builds can lag indefinitely; sync them, as `test_bot_fight.gd` does.
	NavigationServer3D.map_set_use_async_iterations(_map, false)
	for _frame: int in range(120):
		await get_tree().physics_frame
		if NavigationServer3D.map_get_iteration_id(_map) == 0:
			continue
		if NavigationServer3D.map_get_closest_point(_map, Vector3(10, 0, -22)) != Vector3.ZERO:
			break


func after_each() -> void:
	EventBus.boss_defeated.emit(null)
	GameState.clear()


func _gate() -> FogGate:
	return _level.get_node("FogGate") as FogGate


func test_landmarks_spawn_and_layout() -> void:
	for landmark: String in [
		"Player",
		"PlayerCamera",
		"CatMount",
		"PlayerStart",
		"ArenaCenter",
		"Checkpoint",
		"ForwardCheckpoint",
		"VanguardEncounter",
		"FogGate",
		"ArenaWall",
		"Boundary",
		"AmbientLoop",
	]:
		assert_not_null(_level.get_node_or_null(landmark), landmark)
	assert_almost_eq(BriarLayout.path_length(), 190.0, 5.0)
	assert_true(_gate().boss is Skarn)
	assert_eq(
		GameState.spawn_transform.origin, (_level.get_node("PlayerStart") as Node3D).global_position
	)


func test_navmesh_is_walkable_from_camp_to_arena_and_flanks() -> void:
	NavigationServer3D.map_force_update(_map)
	var targets: Array[Vector3] = [
		BriarLayout.FORWARD_CHECKPOINT_POS,
		BriarLayout.ARENA_CENTER,
		BriarLayout.ARENA_CENTER + Vector3(15.0, 0.0, 0.0),
		BriarLayout.ARENA_CENTER + Vector3(-15.0, 0.0, 0.0),
		BriarLayout.ARENA_CENTER + Vector3(0.0, 0.0, -15.0),
	]
	for index: int in range(BriarLayout.PATH_XZ.size()):
		targets.append(BriarLayout.path_point(index))
	for target: Vector3 in targets:
		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			_map, BriarLayout.CHECKPOINT_POS, target, true
		)
		assert_gt(path.size(), 0, str(target))
		if path.size() > 0:
			var end: Vector3 = path[path.size() - 1]
			assert_lt(Vector2(end.x - target.x, end.z - target.z).length(), 1.0, str(target))


## No prop or wall collider reaches into the inner 32 m of the arena.
func test_inner_arena_has_no_snags() -> void:
	var shape := CylinderShape3D.new()
	shape.radius = BriarLayout.ARENA_CLEAR_RADIUS
	shape.height = 3.0
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY, BriarLayout.ARENA_CENTER + Vector3.UP * 2.0)
	query.collision_mask = 1
	var hits: Array[Dictionary] = _level.get_world_3d().direct_space_state.intersect_shape(query)
	assert_eq(hits.size(), 0, str(hits))


## The ground is a finite box, so every edge needs a wall the player cannot walk through.
func test_every_map_edge_is_walled() -> void:
	var player: Player = _level.get_node("Player") as Player
	var rect: Rect2 = BriarLayout.GROUND_RECT
	var centre: Vector2 = rect.get_center()
	var edges: Dictionary = {
		Vector3.LEFT: Vector3(rect.position.x + 3.0, 0.1, centre.y),
		Vector3.RIGHT: Vector3(rect.end.x - 3.0, 0.1, centre.y),
		Vector3.FORWARD: Vector3(centre.x, 0.1, rect.position.y + 3.0),
		Vector3.BACK: Vector3(centre.x, 0.1, rect.end.y - 3.0),
	}
	for direction: Vector3 in edges:
		var from := Transform3D(Basis.IDENTITY, edges[direction])
		assert_true(player.test_move(from, direction * 6.0), "open edge %s" % direction)


func test_generator_reports_resources_it_cannot_save() -> void:
	var builder: Node = (load("res://tools/level/build_briar_hollow.gd") as GDScript).new() as Node
	builder.mask_path = "res://missing_dir/ground_mask.res"
	builder.navmesh_path = "res://missing_dir/navmesh.res"
	assert_null(builder._ground_material())
	var level := Node3D.new()
	var region := NavigationRegion3D.new()
	region.name = "NavigationRegion3D"
	level.add_child(region)
	add_child_autofree(level)
	assert_false(builder._bake_briar_navigation(level))
	assert_push_error("failed to save res://missing_dir/ground_mask.res")
	assert_push_error("failed to save res://missing_dir/navmesh.res")
	assert_engine_error_count(2, "ResourceSaver rejects both paths")
	builder.free()


func test_vanguard_clears_and_resets_on_a_new_run() -> void:
	var spot: EncounterSpot = _level.get_node("VanguardEncounter") as EncounterSpot
	assert_eq(spot.mobs.size(), 2)
	assert_ne(spot.mobs[0].stats, spot.mobs[1].stats, "skirmisher and spear")
	for mob: MobBase in spot.mobs:
		mob.health.take_damage(mob.health.max_health)
	assert_true(spot.is_cleared())
	GameState.reset_run()
	assert_false(spot.is_cleared())
	for mob: MobBase in spot.mobs:
		assert_false(mob.health.is_dead())


func test_skarn_gate_seals_keeps_music_and_opens_on_defeat() -> void:
	var gate: FogGate = _gate()
	var ambient: AudioStreamPlayer = _level.get_node("AmbientLoop") as AudioStreamPlayer
	assert_not_null(ambient.stream)
	assert_eq(ambient.bus, &"Music")
	gate._on_body_entered(_level.get_node("Player") as Player)
	assert_true(gate.is_sealed())
	await wait_process_frames(3)
	assert_true(MusicDirector.is_boss_active())
	assert_eq(
		MusicDirector.boss_player().stream.resource_path, (gate.boss as Skarn).music_stream_path
	)
	gate.boss.health.take_damage(gate.boss.health.max_health)
	assert_false(gate.is_sealed())


func test_the_cat_wears_a_dusk_sheen_without_editing_its_materials() -> void:
	var cat: CatMount = _level.mount
	var meshes: Array[Node] = cat.model.find_children("*", "MeshInstance3D", true, false)
	assert_gt(meshes.size(), 0)
	for node: Node in meshes:
		var sheen := (node as MeshInstance3D).material_overlay as ShaderMaterial
		assert_not_null(sheen, node.name)
		assert_eq(sheen.shader, ActorFigureGround.RIM_SHADER)
	var plain: CatMount = load("res://actors/mount/cat_mount.tscn").instantiate() as CatMount
	add_child_autofree(plain)
	for node: Node in plain.model.find_children("*", "MeshInstance3D", true, false):
		assert_null((node as MeshInstance3D).material_overlay, "other cats are untouched")


func test_quality_tiers_take_ints_and_keep_dusk_private() -> void:
	var shared: Environment = load("res://fx/environment/forest_day.tres") as Environment
	var shared_ambient: Color = shared.ambient_light_color
	for tier: int in [RootfallHollow.QualityTier.DEV, RootfallHollow.QualityTier.HIGH]:
		_level.call(&"apply_quality_tier", tier)
		var environment: Environment = (
			(_level.get_node("WorldEnvironment") as WorldEnvironment).environment
		)
		assert_ne(environment, shared)
		assert_eq(environment.ambient_light_color, BriarHollow.DUSK_AMBIENT_COLOR)
		assert_eq(environment.ambient_light_source, Environment.AMBIENT_SOURCE_COLOR)
		assert_almost_eq(environment.ambient_light_energy, BriarHollow.DUSK_AMBIENT_ENERGY, 0.0001)
		assert_eq(environment.fog_light_color, BriarHollow.DUSK_FOG_LIGHT_COLOR)
		assert_eq(environment.sdfgi_enabled, tier == RootfallHollow.QualityTier.HIGH)
		var fill := _level.get_node(^"DuskFill") as DirectionalLight3D
		assert_false(fill.shadow_enabled, "the fill never casts a second shadow")
	assert_eq(_level.find_children("DuskFill*", "DirectionalLight3D", false, false).size(), 1)
	assert_eq(shared.ambient_light_color, shared_ambient)
	assert_eq(shared.ambient_light_source, Environment.AMBIENT_SOURCE_SKY, "shared untouched")
