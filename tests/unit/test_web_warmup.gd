extends GutTest
## The browser's frame pacing: everything a fight needs is loaded and drawn before it starts.

const DIRECTOR_SCRIPT: Script = preload("res://core/audio/music_director.gd")
const BURST_SCENE: PackedScene = preload("res://fx/hit_feedback/spark_burst.tscn")
const RING_SCENE: PackedScene = preload("res://fx/hit_feedback/stagger_ring.tscn")
const LANE_SCENE: PackedScene = preload("res://fx/telegraph/lane_telegraph.tscn")
const SKARN_SCENE: PackedScene = preload("res://actors/bosses/briar_hunter/skarn.tscn")
const GRUKK_SCENE: PackedScene = preload("res://actors/bosses/orc_brute/grukk.tscn")


func test_warmup_finishes_and_leaves_no_nodes_behind() -> void:
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var warmup: WebWarmup = add_child_autofree(WebWarmup.new()) as WebWarmup
	await wait_for_signal(warmup.finished, 60.0)
	assert_true(warmup.is_done)
	assert_eq(warmup.get_child_count(), 0, "rig and cover are freed")
	# At most: orphans left by earlier scripts may be freed while the warmup runs.
	assert_lte(
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		orphans,
		"the off-tree level instances are freed"
	)
	var shaders: Array[String] = []
	for material: Material in warmup.retained_materials():
		var shaded := material as ShaderMaterial
		if shaded != null:
			shaders.append(shaded.shader.resource_path)
	for path: String in WebWarmup.SHADER_PATHS:
		assert_has(shaders, path)
	assert_has(shaders, "res://fx/telegraph/lane_fill.gdshader")


func test_sparks_use_cpu_particles_in_the_browser() -> void:
	assert_true(SparkBurst._needs_cpu_particles(true, "forward_plus", "Apple M4"))
	assert_true(SparkBurst._needs_cpu_particles(false, "gl_compatibility", "Apple M4"))
	assert_true(SparkBurst._needs_cpu_particles(false, "forward_plus", "llvmpipe (LLVM 19)"))
	assert_false(SparkBurst._needs_cpu_particles(false, "forward_plus", "Apple M4"))
	var burst: SparkBurst = add_child_autofree(BURST_SCENE.instantiate()) as SparkBurst
	assert_not_null(burst)


func test_stagger_rings_copy_one_kept_material() -> void:
	var first: StaggerRing = add_child_autofree(RING_SCENE.instantiate()) as StaggerRing
	var template: StandardMaterial3D = StaggerRing._template
	var second: StaggerRing = add_child_autofree(RING_SCENE.instantiate()) as StaggerRing
	assert_not_null(template)
	assert_same(StaggerRing._template, template)
	assert_ne(first._material, second._material, "each ring fades on its own")


func test_both_boss_loops_are_loaded_before_any_fight() -> void:
	var director: Node = add_child_autofree(DIRECTOR_SCRIPT.new())
	var streams: Dictionary = director.get(&"_streams")
	for path: String in ["res://assets/audio/boss_loop.wav", "res://assets/audio/skarn_loop.wav"]:
		assert_not_null(streams.get(path), path)


func test_boss_effects_are_loaded_in_ready() -> void:
	for scene: PackedScene in [SKARN_SCENE, GRUKK_SCENE]:
		var boss: BossBase = add_child_autofree(scene.instantiate()) as BossBase
		var cache: Dictionary = boss.get(&"_vfx_scenes")
		var paths: Array[String] = [boss.get(&"roar_vfx_path"), boss.get(&"death_vfx_path")]
		for move: BossMoveData in boss.base_moves:
			if not move.windup_vfx_path.is_empty():
				paths.append(move.windup_vfx_path)
		for path: String in paths:
			assert_true(cache.get(path) is PackedScene, "%s: %s" % [boss.name, path])


func test_lane_fill_grows_without_rebuilding_meshes() -> void:
	var lane: LaneTelegraph = add_child_autofree(LANE_SCENE.instantiate()) as LaneTelegraph
	lane.preview()
	var meshes: Array[Mesh] = []
	for node: Node in lane.find_children("*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh
		assert_true(mesh is ArrayMesh)
		meshes.append(mesh)
	lane.duration = 1.0
	lane._process(0.25)
	assert_almost_eq(float(lane._fill_material.get_shader_parameter(&"reach")), 0.5, 0.001)
	lane._process(0.25)
	assert_almost_eq(float(lane._fill_material.get_shader_parameter(&"reach")), 1.0, 0.001)
	var after: Array[Mesh] = []
	for node: Node in lane.find_children("*", "MeshInstance3D", true, false):
		after.append((node as MeshInstance3D).mesh)
	assert_eq(after, meshes, "the same static meshes")
