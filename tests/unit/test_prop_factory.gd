extends GutTest
## PropFactory: giant trunks get a matte world-triplanar bark override so their detail survives
## being scaled ~18x; other props keep the imported Meshy material.

var _factory := PropFactory.new()


func _first_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child: Node in node.get_children():
		var found: MeshInstance3D = _first_mesh(child)
		if found != null:
			return found
	return null


func test_giant_trunk_uses_matte_world_triplanar_bark() -> void:
	var body: StaticBody3D = _factory.make_body(
		"trunk_giant_a", "Trunk", Vector3.ZERO, 0.0, PropFactory.Collision.NONE
	)
	add_child_autofree(body)
	var mesh: MeshInstance3D = _first_mesh(body)
	assert_not_null(mesh, "trunk has a mesh")
	var bark := mesh.material_override as StandardMaterial3D
	assert_not_null(bark, "bark override is applied")
	assert_true(bark.uv1_triplanar, "triplanar bark")
	assert_true(bark.uv1_world_triplanar, "texture density independent of the 18x prop scale")
	assert_almost_eq(bark.uv1_scale.x, PropFactory.BARK_TRIPLANAR_SCALE, 0.0001)
	assert_not_null(bark.albedo_texture, "bark uses the GLB's albedo")
	assert_eq(bark.metallic, 0.0, "bark is not metallic")
	assert_gt(bark.roughness, 0.8, "bark is matte")
	assert_gt(bark.albedo_color.r, 1.0, "the dark bark albedo must be contrast-lifted")


func test_other_props_keep_their_imported_material() -> void:
	var body: StaticBody3D = _factory.make_body(
		"mushroom_ring", "Ring", Vector3.ZERO, 0.0, PropFactory.Collision.NONE
	)
	add_child_autofree(body)
	var mesh: MeshInstance3D = _first_mesh(body)
	assert_not_null(mesh, "mushroom ring has a mesh")
	assert_null(mesh.material_override, "only giant trunks get the bark override")
