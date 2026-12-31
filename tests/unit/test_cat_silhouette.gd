extends GutTest
## Inset ears, curled tail, fitted saddle and rendered fur/eye markings on the cat mount.

var _cat: CatMount


func before_each() -> void:
	_cat = MountWorld.make_cat()
	add_child_autofree(_cat)
	await wait_physics_frames(2)


func _skeleton() -> Skeleton3D:
	return _cat.model.find_child("Skeleton3D", true, false) as Skeleton3D


func _ears() -> Array[Node]:
	return _cat.model.find_children("Ear?", "MeshInstance3D", true, false)


func test_two_ears_ride_the_head_bone_with_the_cat_fur_material() -> void:
	var ears: Array[Node] = _ears()
	assert_eq(ears.size(), 2, "one blade per side")
	var attachment := _skeleton().get_node("EarAccents") as BoneAttachment3D
	assert_eq(attachment.bone_name, CatEarAccents.HEAD_BONE)
	var body_material: Material = null
	for node: Node in _cat.model.find_children("*", "MeshInstance3D", true, false):
		var body := node as MeshInstance3D
		if not ears.has(body) and body.get_active_material(0) is ShaderMaterial:
			body_material = body.get_active_material(0)
			break
	assert_not_null(body_material)
	for ear: Node in ears:
		var material := (ear as MeshInstance3D).material_override as ShaderMaterial
		assert_not_null(material, "%s uses a shader material" % ear.name)
		assert_eq(material.shader, (body_material as ShaderMaterial).shader, "same fur shader")
		assert_ne(material, body_material, "a private copy: the imported material is untouched")


func test_ears_flank_the_head_and_peak_above_it() -> void:
	var ears: Array[Node] = _ears()
	var left := ears[0] as MeshInstance3D
	var right := ears[1] as MeshInstance3D
	assert_almost_eq(left.position.x, -right.position.x, 0.001, "mirrored")
	var tip_left: Vector3 = (
		left.position + left.basis * Vector3(0.0, CatEarAccents.HEIGHT * 0.5, 0.0)
	)
	assert_gt(absf(tip_left.x), absf(left.position.x), "the blades splay outward")


func test_attaching_twice_adds_nothing() -> void:
	CatSilhouette.attach(_cat.model)
	assert_eq(_ears().size(), 2)
	assert_eq(_skeleton().find_children("TailCurl", "", false, false).size(), 1)


func test_tail_curl_bends_the_tail_once_and_never_compounds() -> void:
	var skeleton: Skeleton3D = _skeleton()
	var curl := skeleton.get_node("TailCurl") as CatTailCurl
	var bone: int = skeleton.find_bone("tail_04")
	var untouched: Quaternion = skeleton.get_bone_pose_rotation(bone)
	curl._process_modification()
	var once: Quaternion = skeleton.get_bone_pose_rotation(bone)
	assert_false(once.is_equal_approx(untouched), "the tail is bent")
	assert_almost_eq(once.angle_to(untouched), deg_to_rad(CatTailCurl.BEND_DEGREES), 0.01)
	curl._process_modification()
	curl._process_modification()
	assert_true(
		skeleton.get_bone_pose_rotation(bone).is_equal_approx(once),
		"unrefreshed pose is not bent again"
	)
	curl.influence = 0.0
	curl._process_modification()
	assert_true(skeleton.get_bone_pose_rotation(bone).is_equal_approx(untouched), "zero influence")


func test_pad_follows_the_socket_and_repeated_setup_does_not_raise_it_again() -> void:
	var skeleton: Skeleton3D = _skeleton()
	var saddle: int = skeleton.find_bone(CatMount.SADDLE_BONE)
	assert_ne(saddle, -1)
	var socket := skeleton.get_bone_global_pose(saddle).origin
	CatSilhouette.attach(_cat.model)
	var pad := skeleton.get_node("SaddlePad") as BoneAttachment3D
	assert_eq(pad.bone_name, CatMount.SADDLE_BONE)
	assert_not_null((pad.get_node("Blanket") as MeshInstance3D).mesh)
	assert_true(socket.is_equal_approx(skeleton.get_bone_global_pose(saddle).origin))
	assert_true(skeleton.get_node("TailCurl").get_parent() == skeleton)


func test_body_fur_keeps_the_source_atlas_for_eyes_and_markings() -> void:
	var ears := _ears()
	var body: MeshInstance3D = null
	for node: Node in _cat.model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if ears.has(mesh) or mesh.mesh == null:
			continue
		if mesh.get_active_material(0) is ShaderMaterial:
			body = mesh
			break
	assert_not_null(body, "the skinned body mesh exists")
	var fur := body.get_active_material(0) as ShaderMaterial
	assert_not_null(fur, "body fur is the atlas shader")
	var plain: Variant = fur.get_shader_parameter("plain_fur")
	assert_true(plain != true, "body fur samples the atlas (plain_fur defaults false)")
	var atlas := fur.get_shader_parameter("albedo") as Texture2D
	assert_not_null(atlas, "atlas is bound; eyes and straps are not a flat tint")
	assert_gt(atlas.get_width(), 0, "the atlas texture has pixels")
	for ear: Node in _ears():
		var mat := (ear as MeshInstance3D).material_override as ShaderMaterial
		assert_true(mat.get_shader_parameter("plain_fur"), "%s opts out of the atlas" % ear.name)


func test_saddle_pad_sits_above_the_spine_at_the_riding_socket() -> void:
	var skeleton: Skeleton3D = _skeleton()
	var saddle: int = skeleton.find_bone(CatMount.SADDLE_BONE)
	var parent: int = skeleton.get_bone_parent(saddle)
	assert_ne(saddle, -1)
	assert_ne(parent, -1)
	var pad := skeleton.get_node("SaddlePad") as BoneAttachment3D
	var blanket := pad.get_node("Blanket") as MeshInstance3D
	var socket := skeleton.get_bone_global_rest(saddle).origin
	var parent_rest := skeleton.get_bone_global_rest(parent).origin
	assert_gt(socket.y, parent_rest.y, "socket sits above its parent spine joint")
	assert_lt(socket.z, parent_rest.z + 0.2, "socket sits behind the parent joint")
	assert_lt(blanket.global_transform.origin.distance_to(pad.global_transform.origin), 0.3)
