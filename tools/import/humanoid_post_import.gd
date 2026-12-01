@tool
extends EditorScenePostImport
## Project-wide post-import for Meshy humanoids: clip names, loop modes and the rim-light pass.
##
## Reads `import.json` next to the imported GLB (written by tools/meshy/meshy.py from the manifest):
##   clips: [{name, meshy_clip, loop, ...}]  `meshy_clip` is the name inside the GLB and `name`
##          the project name (`idle`, `walk`, `attack_light_1`, ...).
##   rim_light: true for dark actors; adds the shared rim-light next pass (PLAN art direction).
##   matte_black: true for the cat mount; replaces Meshy's material with a dedicated
##               black-fur shader that ignores sky/fog wash and keeps a lit rim.

const RIM_PASS: String = "res://fx/materials/rim_light_pass.tres"
const CAT_FUR_SHADER: String = "res://fx/shaders/cat_fur.gdshader"
## Kept explicit on the material (not just shader defaults) so imports stay inspectable.
const FUR_TINT: Color = Color(0.10, 0.11, 0.13, 1.0)
const FUR_RIM_COLOR: Color = Color(0.62, 0.75, 0.80, 1.0)
const FUR_RIM_STRENGTH: float = 0.42
const FUR_RIM_POWER: float = 4.0


func _post_import(scene: Node) -> Object:
	var doc: Dictionary = _load_document(get_source_file().get_base_dir().path_join("import.json"))
	if doc.is_empty():
		push_warning("humanoid_post_import: no import.json for %s" % get_source_file())
		return scene
	for node: Node in scene.find_children("*", "AnimationPlayer", true, true):
		_rename_clips(node as AnimationPlayer, doc.get("clips", []))
	if doc.get("rim_light", false):
		_add_rim_light(scene)
	if doc.get("matte_black", false):
		_apply_matte_black(scene)
	return scene


func _load_document(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _rename_clips(player: AnimationPlayer, clips: Array) -> void:
	var library: AnimationLibrary = player.get_animation_library(&"")
	if library == null:
		return
	for entry: Dictionary in clips:
		var source := StringName(String(entry["meshy_clip"]))
		var target := StringName(String(entry["name"]))
		if not library.has_animation(source):
			push_warning("humanoid_post_import: clip '%s' not in GLB" % source)
			continue
		if source != target:
			library.rename_animation(source, target)
		var anim: Animation = library.get_animation(target)
		anim.loop_mode = Animation.LOOP_LINEAR if entry.get("loop", false) else Animation.LOOP_NONE


func _apply_matte_black(scene: Node) -> void:
	## Meshy writes its orange albedo variant into both METALLIC and ROUGHNESS and leaves the
	## glTF material at metallic=1.0. Tinting that StandardMaterial3D still reads tan under
	## the HIGH-tier sky/SDFGI/fog, so use a dedicated fur shader that keeps only the dark
	## albedo detail, scene-lit diffuse and a small grazing rim for ground separation.
	var shader: Shader = load(CAT_FUR_SHADER) as Shader
	if shader == null:
		push_warning("humanoid_post_import: missing %s" % CAT_FUR_SHADER)
		return
	for node: Node in scene.find_children("*", "MeshInstance3D", true, true):
		var instance: MeshInstance3D = node as MeshInstance3D
		var mesh: Mesh = instance.mesh
		if mesh == null:
			continue
		for surface: int in range(mesh.get_surface_count()):
			var material: StandardMaterial3D = (
				mesh.surface_get_material(surface) as StandardMaterial3D
			)
			if material == null:
				continue
			var albedo: Texture2D = material.get_texture(BaseMaterial3D.TEXTURE_ALBEDO)
			if albedo == null:
				continue
			var fur: ShaderMaterial = ShaderMaterial.new()
			fur.shader = shader
			fur.set_shader_parameter(&"albedo", albedo)
			fur.set_shader_parameter(&"tint", FUR_TINT)
			fur.set_shader_parameter(&"rim_color", FUR_RIM_COLOR)
			fur.set_shader_parameter(&"rim_strength", FUR_RIM_STRENGTH)
			fur.set_shader_parameter(&"rim_power", FUR_RIM_POWER)
			mesh.surface_set_material(surface, fur)


func _add_rim_light(scene: Node) -> void:
	var rim := load(RIM_PASS) as Material
	for node: Node in scene.find_children("*", "MeshInstance3D", true, true):
		var mesh: Mesh = (node as MeshInstance3D).mesh
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as BaseMaterial3D
			if material != null:
				material.next_pass = rim
