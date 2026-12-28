extends GutTest
## The browser storybook tier: what it installs, that it leaves the shared resources and the
## desktop tiers alone, and that it stays on through the game flow.

const ROOTFALL: PackedScene = preload("res://levels/rootfall_hollow/rootfall_hollow.tscn")
const BRIAR: PackedScene = preload("res://levels/briar_hollow/briar_hollow.tscn")
const MAIN: PackedScene = preload("res://main.tscn")
const CFG: String = "user://test_web_tier.cfg"
const FOREST_DAY: Environment = preload("res://fx/environment/forest_day.tres")


func before_each() -> void:
	GameState.clear()
	Settings.discard_test_config(CFG)
	Settings.configure_for_tests(CFG)


func after_each() -> void:
	RootfallHollow.web_tier_override = -1
	get_tree().paused = false
	GameState.clear()
	Settings.configure_for_tests(Settings.DEFAULT_PATH)
	Settings.discard_test_config(CFG)


func _level(scene: PackedScene) -> RootfallHollow:
	var level := scene.instantiate() as RootfallHollow
	level.spawn_actors = false
	add_child_autofree(level)
	return level


func _environment(level: Node) -> Environment:
	return (level.get_node(^"WorldEnvironment") as WorldEnvironment).environment


func _ground(level: Node) -> MeshInstance3D:
	return level.get_node(^"Ground/Mesh") as MeshInstance3D


func _shadowless_fills(level: Node, pattern: String) -> int:
	var count: int = 0
	for node: Node in level.find_children(pattern, "DirectionalLight3D", true, false):
		if not (node as DirectionalLight3D).shadow_enabled:
			count += 1
	return count


func _assert_web_look(level: RootfallHollow) -> void:
	var environment: Environment = _environment(level)
	assert_eq(environment.ambient_light_source, Environment.AMBIENT_SOURCE_COLOR)
	assert_eq(environment.fog_mode, Environment.FOG_MODE_DEPTH)
	assert_false(environment.volumetric_fog_enabled)
	assert_ne(environment.sky, FOREST_DAY.sky, "private sky")
	var web: Node = level.get_node(^"WebAtmosphere")
	var rings: Array[Node] = web.find_children("TreeRing*", "MultiMeshInstance3D", false, false)
	assert_eq(rings.size(), WebAtmosphere.RING_OFFSETS.size())
	for ring: Node in rings:
		assert_gt((ring as MultiMeshInstance3D).multimesh.instance_count, 20)
	assert_gt(web.find_children("SunShaft*", "MeshInstance3D", false, false).size(), 0)
	var material := _ground(level).material_override as ShaderMaterial
	assert_gt(float(material.get_shader_parameter(&"crown_shade_strength")), 0.0)
	assert_not_null(material.get_shader_parameter(&"crown_shade_mask"))
	assert_lt(_darkest((web as WebAtmosphere).crown_shade_image), 0.5, "some ground is shaded")


func _darkest(image: Image) -> float:
	var darkest: float = 1.0
	for y: int in range(0, image.get_height(), 2):
		for x: int in range(0, image.get_width(), 2):
			darkest = minf(darkest, image.get_pixel(x, y).r)
	return darkest


func test_web_tier_dresses_act_one_and_restores_the_desktop_tiers() -> void:
	RootfallHollow.web_tier_override = 0
	var forest_sky: Sky = FOREST_DAY.sky
	var forest_source: int = FOREST_DAY.ambient_light_source
	var level: RootfallHollow = _level(ROOTFALL)
	var desktop_sky: Sky = _environment(level).sky
	var desktop_sky_top: Color = (desktop_sky.sky_material as ProceduralSkyMaterial).sky_top_color
	var desktop_source: int = _environment(level).ambient_light_source
	var sun := level.get_node(^"Sun") as DirectionalLight3D
	var opacity: float = sun.shadow_opacity
	var material: Material = _ground(level).get_active_material(0)
	var mask: Variant = (material as ShaderMaterial).get_shader_parameter(&"blend_mask")

	level.apply_quality_tier(RootfallHollow.QualityTier.WEB)
	level.apply_quality_tier(RootfallHollow.QualityTier.WEB)
	_assert_web_look(level)
	assert_eq(_shadowless_fills(level, "WebSkyFill*"), 1)
	assert_almost_eq(sun.shadow_opacity, 0.7, 0.001)
	assert_eq(FOREST_DAY.sky, forest_sky)
	assert_eq(FOREST_DAY.ambient_light_source, forest_source)
	assert_eq((desktop_sky.sky_material as ProceduralSkyMaterial).sky_top_color, desktop_sky_top)
	var untouched := material as ShaderMaterial
	assert_null(untouched.get_shader_parameter(&"crown_shade_strength"))
	assert_eq(untouched.get_shader_parameter(&"blend_mask"), mask)

	for tier: RootfallHollow.QualityTier in [
		RootfallHollow.QualityTier.HIGH, RootfallHollow.QualityTier.DEV
	]:
		level.apply_quality_tier(tier)
		assert_null(level.get_node_or_null(^"WebAtmosphere"))
		assert_null(_ground(level).material_override)
		assert_eq(_ground(level).get_active_material(0), material)
		assert_eq(sun.shadow_opacity, opacity)
		assert_eq(_environment(level).ambient_light_source, desktop_source)
		assert_eq(_environment(level).sky, desktop_sky)


func test_web_tier_on_act_two_keeps_one_dusk_fill() -> void:
	RootfallHollow.web_tier_override = 1
	var level: RootfallHollow = _level(BRIAR)
	assert_eq(level.quality_tier, RootfallHollow.QualityTier.WEB)
	_assert_web_look(level)
	assert_eq(_shadowless_fills(level, "DuskFill*"), 1)
	assert_eq(_shadowless_fills(level, "WebSkyFill*"), 0)
	assert_eq(_environment(level).ambient_light_color, BriarHollow.DUSK_AMBIENT_COLOR)
	level.apply_quality_tier(RootfallHollow.QualityTier.HIGH)
	assert_null(level.get_node_or_null(^"WebAtmosphere"))
	assert_eq(_shadowless_fills(level, "DuskFill*"), 1)


## GLSL ES leaves `smoothstep` undefined unless the first edge is below the second.
func test_web_shaders_never_reverse_smoothstep_edges() -> void:
	var literal := RegEx.create_from_string("smoothstep\\(\\s*([0-9.]+)\\s*,\\s*([0-9.]+)\\s*,")
	for path: String in [
		"res://fx/shaders/web_tree_ring.gdshader", "res://fx/shaders/web_sun_shaft.gdshader"
	]:
		for found: RegExMatch in literal.search_all((load(path) as Shader).code):
			assert_lt(
				found.get_string(1).to_float(),
				found.get_string(2).to_float(),
				"%s: %s" % [path, found.get_string()]
			)


func _count_atmosphere(node: Node, built: Array[Node]) -> void:
	if node is WebAtmosphere:
		built.append(node)


func test_web_tier_persists_through_the_game_flow() -> void:
	RootfallHollow.web_tier_override = 1
	var built: Array[Node] = []
	var counter: Callable = _count_atmosphere.bind(built)
	get_tree().node_added.connect(counter)
	var main := MAIN.instantiate() as GameFlow
	add_child_autofree(main)
	built.clear()  # The title screen's backdrop is a level of its own.
	main.start_new_game()
	assert_eq((main.level() as RootfallHollow).quality_tier, RootfallHollow.QualityTier.WEB)
	assert_eq(built.size(), 1, "entering a level builds the look once")
	var atmosphere: Node = main.level().get_node(^"WebAtmosphere")
	main.pause()
	main.open_settings(&"paused")
	var menu: Node = main.current_menu()
	assert_eq(menu.option_labels()[7], "Graphics: Web")
	var saved := Settings.new()
	saved.load()
	var before: int = saved.quality_tier
	menu.buttons()[7].pressed.emit()
	saved.load()
	assert_eq(saved.quality_tier, before, "locked")
	menu.buttons()[0].pressed.emit()
	assert_eq((main.level() as RootfallHollow).quality_tier, RootfallHollow.QualityTier.WEB)
	assert_same(main.level().get_node(^"WebAtmosphere"), atmosphere, "kept, not rebuilt")
	built.clear()
	main.start_act_two()
	assert_eq((main.level() as RootfallHollow).quality_tier, RootfallHollow.QualityTier.WEB)
	assert_eq(built.size(), 1, "entering Act II builds the look once")
	get_tree().node_added.disconnect(counter)
