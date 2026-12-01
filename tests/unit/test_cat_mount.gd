extends GutTest
## Cat mount import: clip list, saddle bone, tail chain and the rim-light pass.

const CAT_SCENE: String = "res://assets/characters/cat_mount/cat_mount.glb"
const REQUIRED_CLIPS: Array[StringName] = [
	&"idle", &"walk", &"run", &"gallop", &"pounce", &"hit", &"flee", &"sit"
]
const MAX_TRIANGLES: int = 30000
const CAT_FUR_SHADER: String = "res://fx/shaders/cat_fur.gdshader"
const FUR_TINT_MAX_LUMINANCE: float = 0.15
const FUR_RIM_STRENGTH_MIN: float = 0.1

var _cat: Node3D


func before_each() -> void:
	_cat = (load(CAT_SCENE) as PackedScene).instantiate() as Node3D
	add_child_autofree(_cat)


func test_required_clips_present_and_named() -> void:
	var player: AnimationPlayer = _cat.find_child("AnimationPlayer", true, false) as AnimationPlayer
	assert_not_null(player, "cat has an AnimationPlayer")
	for clip: StringName in REQUIRED_CLIPS:
		assert_true(player.has_animation(clip), "clip %s" % clip)


func test_cycles_loop_and_one_shots_do_not() -> void:
	var player: AnimationPlayer = _cat.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip: StringName in [&"idle", &"walk", &"run", &"gallop", &"flee", &"sit"]:
		assert_eq(player.get_animation(clip).loop_mode, Animation.LOOP_LINEAR, "%s loops" % clip)
	for clip: StringName in [&"pounce", &"hit"]:
		assert_eq(
			player.get_animation(clip).loop_mode, Animation.LOOP_NONE, "%s is one-shot" % clip
		)


func _bone_rotations(animation: Animation, bone: String, time: float) -> Quaternion:
	for track in animation.get_track_count():
		if (
			animation.track_get_type(track) == Animation.TYPE_ROTATION_3D
			and str(animation.track_get_path(track)).ends_with(":" + bone)
		):
			return animation.rotation_track_interpolate(track, time)
	fail_test("rotation track for %s" % bone)
	return Quaternion.IDENTITY


func test_loops_close_on_their_starting_pose() -> void:
	var player: AnimationPlayer = _cat.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var expected_seconds: Dictionary = {
		&"idle": 3.0, &"walk": 1.2, &"run": 0.8, &"gallop": 0.6, &"flee": 0.8, &"sit": 2.0
	}
	for clip: StringName in expected_seconds:
		var animation: Animation = player.get_animation(clip)
		assert_almost_eq(animation.length, float(expected_seconds[clip]), 0.005, "%s length" % clip)
		for bone: String in ["spine_02", "front_upper_l", "rear_shin_r", "tail_03"]:
			var start: Quaternion = _bone_rotations(animation, bone, 0.0)
			var end: Quaternion = _bone_rotations(animation, bone, animation.length)
			assert_lt(start.angle_to(end), 0.02, "%s %s closes its loop" % [clip, bone])


func test_sit_loop_stays_seated_and_sit_down_holds() -> void:
	var player: AnimationPlayer = _cat.find_child("AnimationPlayer", true, false) as AnimationPlayer
	assert_true(player.has_animation(&"sit_down"), "sit_down transition clip")
	var sit: Animation = player.get_animation(&"sit")
	var down: Animation = player.get_animation(&"sit_down")
	assert_eq(down.loop_mode, Animation.LOOP_NONE, "sit_down is a one-shot")
	var standing: Quaternion = _bone_rotations(down, "rear_shin_l", 0.0)
	var seated: Quaternion = _bone_rotations(down, "rear_shin_l", down.length)
	assert_gt(standing.angle_to(seated), 0.5, "sit_down changes pose")
	for time: float in [0.0, sit.length * 0.5, sit.length]:
		var pose: Quaternion = _bone_rotations(sit, "rear_shin_l", time)
		assert_lt(pose.angle_to(seated), 0.05, "sit loop holds the seated pose at %.2fs" % time)


func test_saddle_bone_and_tail_chain() -> void:
	var skeleton: Skeleton3D = _cat.find_child("Skeleton3D", true, false) as Skeleton3D
	assert_not_null(skeleton, "cat has a Skeleton3D")
	assert_gt(skeleton.find_bone(&"saddle"), -1, "saddle socket bone")
	assert_gt(skeleton.find_bone(&"head"), -1, "head bone")
	assert_gt(skeleton.find_bone(&"jaw"), -1, "jaw bone")
	for paw: StringName in [&"front_paw_l", &"front_paw_r", &"rear_paw_l", &"rear_paw_r"]:
		assert_gt(skeleton.find_bone(paw), -1, "paw bone %s" % paw)
	var tail_bones: int = 0
	for index in skeleton.get_bone_count():
		if skeleton.get_bone_name(index).begins_with("tail_"):
			tail_bones += 1
	assert_gte(tail_bones, 5, "tail chain has at least five bones")


func test_triangle_budget_and_rim_light() -> void:
	var triangles: int = 0
	for node: Node in _cat.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (node as MeshInstance3D).mesh
		for surface in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(surface)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			triangles += indices.size() / 3
			var material: Material = mesh.surface_get_material(surface)
			assert_not_null(material, "surface %d has a material" % surface)
			if material is ShaderMaterial:
				var fur: ShaderMaterial = material as ShaderMaterial
				assert_eq(
					fur.shader.resource_path,
					CAT_FUR_SHADER,
					"cat fur shader on surface %d" % surface
				)
			else:
				assert_not_null(
					(material as BaseMaterial3D).next_pass, "rim-light pass on surface %d" % surface
				)
	assert_lte(triangles, MAX_TRIANGLES, "hero triangle budget")


func _surface_material(surface: int) -> Material:
	for node: Node in _cat.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (node as MeshInstance3D).mesh
		if mesh != null and mesh.get_surface_count() > surface:
			return mesh.surface_get_material(surface)
	fail_test("surface %d has no material" % surface)
	return null


func test_cat_albedo_is_dark_and_opaque() -> void:
	var material: Material = _surface_material(0)
	assert_not_null(material)
	var fur: ShaderMaterial = material as ShaderMaterial
	assert_not_null(fur, "cat uses the dedicated fur shader")
	if fur == null or fur.shader == null:
		return
	var tint: Color = fur.get_shader_parameter("tint")
	assert_lte(tint.get_luminance(), FUR_TINT_MAX_LUMINANCE, "fur tint reads black")
	var albedo: Texture2D = fur.get_shader_parameter("albedo")
	assert_not_null(albedo, "cat has an albedo texture")
	if albedo == null:
		return
	var image: Image = albedo.get_image()
	assert_not_null(image, "albedo image decodes")
	if image == null:
		return
	var total: Color = Color.BLACK
	var samples: int = 0
	var step_x: int = maxi(1, image.get_width() / 8)
	var step_y: int = maxi(1, image.get_height() / 8)
	for y in range(0, image.get_height(), step_y):
		for x in range(0, image.get_width(), step_x):
			total += image.get_pixel(x, y)
			samples += 1
	var average: Color = total / float(samples)
	assert_lt(average.get_luminance(), 0.35, "cat albedo stays dark")


func test_fur_rim_is_lit_and_tuned_for_dark_actors() -> void:
	var material: Material = _surface_material(0)
	var fur: ShaderMaterial = material as ShaderMaterial
	assert_not_null(fur, "cat uses the dedicated fur shader")
	if fur == null or fur.shader == null:
		return
	assert_eq(fur.shader.resource_path, CAT_FUR_SHADER, "fur uses the dedicated shader")
	var strength: float = float(fur.get_shader_parameter("rim_strength"))
	var power: float = float(fur.get_shader_parameter("rim_power"))
	assert_gt(strength, FUR_RIM_STRENGTH_MIN, "rim stays visible against the ground")
	assert_gt(power, 1.0, "rim stays on grazing angles")
	var source: String = FileAccess.get_file_as_string(CAT_FUR_SHADER)
	assert_false(source.contains("unshaded"), "fur is scene-lit, not a flat glow")
	assert_true(source.contains("fog_disabled"), "sky/fog does not wash the fur pale")
	assert_true(source.contains("ambient_light_disabled"), "SDFGI does not lift black fur")
	assert_true(source.contains("EMISSION"), "rim is emitted in-material")
