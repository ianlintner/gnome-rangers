extends GutTest
## The browser's frame pacing: everything a fight needs is loaded and drawn before it starts.

const DIRECTOR_SCRIPT: Script = preload("res://core/audio/music_director.gd")
const BURST_SCENE: PackedScene = preload("res://fx/hit_feedback/spark_burst.tscn")
const RING_SCENE: PackedScene = preload("res://fx/hit_feedback/stagger_ring.tscn")
const LANE_SCENE: PackedScene = preload("res://fx/telegraph/lane_telegraph.tscn")
const SKARN_SCENE: PackedScene = preload("res://actors/bosses/briar_hunter/skarn.tscn")
const GRUKK_SCENE: PackedScene = preload("res://actors/bosses/orc_brute/grukk.tscn")
const FrameStats := preload("res://tools/web_bench/frame_stats.gd")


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


## Every level and actor the game builds, compared with what the warmup drew, in the browser's
## tier: a mesh made in `_ready`, a MultiMesh or a next pass left out would compile mid-fight.
func test_warmup_draws_every_variant_the_game_builds() -> void:
	RootfallHollow.web_tier_override = 1
	var warmup: WebWarmup = add_child_autofree(WebWarmup.new()) as WebWarmup
	await wait_for_signal(warmup.finished, 60.0)
	var drawn: Array = warmup.drawn_signatures()
	for path: String in WebWarmup.LEVEL_PATHS + WebWarmup.ACTOR_PATHS:
		var scene: Node = add_child_autofree((load(path) as PackedScene).instantiate())
		var missing: Array[String] = []
		for node: Node in scene.find_children("*", "GeometryInstance3D", true, false):
			var geometry := node as GeometryInstance3D
			if geometry is GPUParticles3D or WebWarmup._mesh_of(geometry) == null:
				continue
			if not drawn.has(WebWarmup.signature(geometry)):
				missing.append(String(scene.get_path_to(node)))
		assert_eq(missing, [] as Array[String], path)
		scene.process_mode = Node.PROCESS_MODE_DISABLED
	RootfallHollow.web_tier_override = -1


func test_warmup_registers_every_sound_before_it_finishes() -> void:
	var registered: Array[AudioStream] = []
	var warmup := WebWarmup.new()
	warmup.registers_sounds = true
	warmup.sound_registrar = func(stream: AudioStream) -> void: registered.append(stream)
	add_child_autofree(warmup)
	await wait_for_signal(warmup.finished, 60.0)
	var paths: Array[String] = WebWarmup.sound_paths()
	assert_has(paths, "res://assets/audio/skarn_loop.wav")
	assert_eq(registered.size(), paths.size())
	for path: String in paths:
		assert_has(registered, load(path) as AudioStream, path)


func test_the_unused_spark_emitter_stays_idle() -> void:
	SparkBurst.cpu_override = 1
	var burst: SparkBurst = add_child_autofree(BURST_SCENE.instantiate()) as SparkBurst
	var gpu := burst.get_node(^"GPU") as GPUParticles3D
	var amount: int = gpu.amount
	assert_false(gpu.emitting, "idle from the start")
	burst.play(Vector3.ZERO, 20.0)
	assert_false(gpu.emitting)
	assert_false(gpu.visible)
	assert_eq(gpu.amount, amount, "its buffers are never rebuilt")
	assert_true((burst.get_node(^"CPU") as CPUParticles3D).emitting)
	SparkBurst.cpu_override = -1


func test_a_null_phase_does_not_stop_the_effect_preload() -> void:
	var boss: BossBase = SKARN_SCENE.instantiate() as BossBase
	var later := BossPhaseData.new()
	var move := BossMoveData.new()
	move.windup_vfx_path = "res://fx/boss_vfx/death_burst.tscn"
	later.moveset_override = [move] as Array[BossMoveData]
	boss.phases = [null, later] as Array[BossPhaseData]
	add_child_autofree(boss)
	var cache: Dictionary = boss.get(&"_vfx_scenes")
	assert_true(cache.get(move.windup_vfx_path) is PackedScene)
	for base: BossMoveData in boss.base_moves:
		if not base.windup_vfx_path.is_empty():
			assert_true(cache.get(base.windup_vfx_path) is PackedScene, base.windup_vfx_path)


func test_the_slowest_second_is_found_wherever_it_starts() -> void:
	var frames: Array[float] = []
	for _i: int in 90:
		frames.append(1000.0 / 60.0)
	for _i: int in 20:
		frames.append(50.0)
	for _i: int in 90:
		frames.append(1000.0 / 60.0)
	assert_almost_eq(FrameStats.min_one_second_fps(frames), 20.0, 0.01)


func test_a_slow_tail_counts_and_rates_are_never_rounded_up() -> void:
	var frames: Array[float] = []
	for _i: int in 60:
		frames.append(1000.0 / 60.0)
	for _i: int in 10:
		frames.append(100.0)
	assert_almost_eq(FrameStats.min_one_second_fps(frames), 10.0, 0.01)
	assert_eq(FrameStats.floor_2(29.999), "29.99")
	assert_eq(FrameStats.min_one_second_fps([] as Array[float]), 0.0)
