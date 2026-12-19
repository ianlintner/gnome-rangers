extends GutTest
## ActorFigureGround: role-specific edge light as instance-private surface overrides. The shared
## GLB materials (and the shared rim-light pass) must never be mutated, and `clear()` must put
## every surface back exactly as imported.

const SCENES: Dictionary = {
	ActorFigureGround.Role.RANGER: "res://actors/player/player.tscn",
	ActorFigureGround.Role.SKIRMISHER:
	"res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn",
	ActorFigureGround.Role.SPEAR: "res://actors/enemies/goblin_spear/goblin_spear.tscn",
	ActorFigureGround.Role.GRUKK: "res://actors/bosses/orc_brute/grukk.tscn",
}
const SHARED_RIM: ShaderMaterial = preload("res://fx/materials/rim_light_pass.tres")


func before_each() -> void:
	GameState.clear()


func after_each() -> void:
	GameState.clear()


func _spawn(scene_path: String) -> Node:
	var actor: Node = (load(scene_path) as PackedScene).instantiate()
	add_child_autofree(actor)
	return actor


func _figure(actor: Node) -> ActorFigureGround:
	return actor.get_node("FigureGround") as ActorFigureGround


func _meshes(actor: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	var model: Node = _figure(actor).get_node(_figure(actor).model_path)
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		found.append(node as MeshInstance3D)
	return found


func test_every_actor_scene_declares_its_role_and_gets_overrides() -> void:
	for role: int in SCENES.keys():
		var actor: Node = _spawn(SCENES[role] as String)
		var figure: ActorFigureGround = _figure(actor)
		assert_not_null(figure, "%s has a FigureGround node" % SCENES[role])
		assert_eq(figure.role, role, "%s role" % SCENES[role])
		assert_gt(figure.override_count(), 0, "%s has private surface overrides" % SCENES[role])


func test_overrides_are_private_and_shared_materials_are_untouched() -> void:
	for role: int in SCENES.keys():
		var actor: Node = _spawn(SCENES[role] as String)
		for instance: MeshInstance3D in _meshes(actor):
			for surface: int in range(instance.mesh.get_surface_count()):
				var shared: StandardMaterial3D = (
					instance.mesh.surface_get_material(surface) as StandardMaterial3D
				)
				var private: Material = instance.get_surface_override_material(surface)
				if shared == null:
					continue
				assert_not_null(private, "surface %d is overridden" % surface)
				assert_ne(private, shared, "override is a duplicate, not the shared resource")
				assert_ne(
					(private as StandardMaterial3D).next_pass,
					shared.next_pass,
					"private edge light, not the GLB's pass"
				)
	# The shared pass resource keeps its authored strength.
	assert_almost_eq(float(SHARED_RIM.get_shader_parameter(&"rim_strength")), 0.18, 0.0001)


func test_clear_restores_imported_surfaces_and_apply_is_idempotent() -> void:
	var actor: Node = _spawn(SCENES[ActorFigureGround.Role.GRUKK] as String)
	var figure: ActorFigureGround = _figure(actor)
	var count: int = figure.override_count()
	figure.apply()
	assert_eq(figure.override_count(), count, "re-applying does not stack overrides")
	figure.clear()
	assert_eq(figure.override_count(), 0)
	for instance: MeshInstance3D in _meshes(actor):
		for surface: int in range(instance.mesh.get_surface_count()):
			assert_null(instance.get_surface_override_material(surface), "restored")
	figure.apply()
	assert_eq(figure.override_count(), count, "HIGH -> clear -> HIGH style round trip")


func test_second_actor_instance_is_not_affected_by_the_first() -> void:
	var first: Node = _spawn(SCENES[ActorFigureGround.Role.SPEAR] as String)
	var second: Node = _spawn(SCENES[ActorFigureGround.Role.SKIRMISHER] as String)
	var a: Material = (_meshes(first)[0] as MeshInstance3D).get_surface_override_material(0)
	var b: Material = (_meshes(second)[0] as MeshInstance3D).get_surface_override_material(0)
	assert_ne(a, b)
	var rim_a: ShaderMaterial = (a as StandardMaterial3D).next_pass as ShaderMaterial
	var rim_b: ShaderMaterial = (b as StandardMaterial3D).next_pass as ShaderMaterial
	assert_ne(
		rim_a.get_shader_parameter(&"rim_color"),
		rim_b.get_shader_parameter(&"rim_color"),
		"spear and skirmisher read as different variants"
	)


func test_spear_shaft_and_blade_carry_the_spear_edge_light() -> void:
	var actor: Node = _spawn(SCENES[ActorFigureGround.Role.SPEAR] as String)
	for part: String in ["Shaft", "Blade"]:
		var mesh: MeshInstance3D = actor.get_node("Model/%s" % part) as MeshInstance3D
		var material: StandardMaterial3D = mesh.material_override as StandardMaterial3D
		assert_not_null(material.next_pass, "%s has an edge light" % part)
		var rim: ShaderMaterial = material.next_pass as ShaderMaterial
		assert_eq(
			rim.get_shader_parameter(&"rim_color"),
			ActorFigureGround.PROFILES[ActorFigureGround.Role.SPEAR]["rim_color"]
		)


func test_profiles_stay_restrained_and_grounded() -> void:
	for role: int in ActorFigureGround.PROFILES.keys():
		var profile: Dictionary = ActorFigureGround.PROFILES[role]
		assert_lte(float(profile["rim_strength"]), 0.6, "no glowing outline (role %d)" % role)
		assert_gte(float(profile["rim_power"]), 2.0, "edge stays narrow (role %d)" % role)
		var tint: Color = profile["tint"]
		assert_lte(maxf(tint.r, maxf(tint.g, tint.b)), 1.1, "no global brightening")


func test_black_cat_is_not_given_a_figure_ground_node() -> void:
	var cat: Node = (load("res://actors/mount/cat_mount.tscn") as PackedScene).instantiate()
	add_child_autofree(cat)
	assert_null(cat.get_node_or_null("FigureGround"), "cat fur/rig untouched")
