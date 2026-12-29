extends GutTest
## Living fog gate: the mist curtain's idle / sealed / defeated states and the run-reset restore.

const GATE: PackedScene = preload("res://levels/rootfall_hollow/fog_gate.tscn")

var _gate: FogGate = null


func before_each() -> void:
	GameState.clear()
	_gate = GATE.instantiate() as FogGate
	add_child_autofree(_gate)


func after_each() -> void:
	GameState.clear()


func _curtain() -> MeshInstance3D:
	return _gate.get_node("FogCurtain") as MeshInstance3D


func _wall() -> Node3D:
	return _gate.get_node("FogWall") as Node3D


func _shader_opacity() -> float:
	var material := _curtain().material_override as ShaderMaterial
	return material.get_shader_parameter("opacity")


func test_idle_curtain_invites_at_low_opacity() -> void:
	assert_almost_eq(_gate.curtain_opacity(), 0.42, 0.001)
	assert_almost_eq(_shader_opacity(), 0.42, 0.001)
	assert_true(_curtain().visible)
	assert_true(_wall().visible)


func test_sealing_thickens_the_curtain_and_unsealing_relaxes_it() -> void:
	_gate.sealed_changed.emit(true)
	assert_almost_eq(_gate.curtain_opacity(), 0.78, 0.001)
	assert_almost_eq(_shader_opacity(), 0.78, 0.001)
	_gate.sealed_changed.emit(false)
	assert_almost_eq(_gate.curtain_opacity(), 0.42, 0.001)


func test_colours_come_from_the_palette() -> void:
	var material := _curtain().material_override as ShaderMaterial
	assert_eq(material.get_shader_parameter("haze_color"), Palette.CANOPY_HAZE)
	assert_eq(material.get_shader_parameter("moss_color"), Palette.MOSS_BRIGHT)


func test_boss_defeat_clears_both_the_curtain_and_the_fog_wall() -> void:
	_gate.sealed_changed.emit(true)
	EventBus.boss_defeated.emit(null)
	# The gate unseals on defeat; that must not bring the curtain back.
	_gate.sealed_changed.emit(false)
	assert_almost_eq(_gate.curtain_opacity(), 0.0, 0.001)
	assert_false(_curtain().visible)
	assert_false(_wall().visible)


func test_run_reset_restores_the_curtain_and_the_fog_wall() -> void:
	EventBus.boss_defeated.emit(null)
	GameState.reset_run()
	assert_almost_eq(_gate.curtain_opacity(), 0.42, 0.001)
	assert_true(_curtain().visible)
	assert_true(_wall().visible)


func test_fog_wall_skips_fog_material_on_compatibility_renderer() -> void:
	var wall := _wall() as FogVolume
	var is_compat: bool = (
		OS.has_feature("web")
		or RenderingServer.get_current_rendering_method() == "gl_compatibility"
	)
	if is_compat:
		assert_null(wall.material, "gl_compatibility/web must not instantiate FogMaterial")
	else:
		assert_true(wall.material is FogMaterial, "desktop renderers keep volumetric FogMaterial")
		assert_almost_eq((wall.material as FogMaterial).density, 0.12, 0.001)
