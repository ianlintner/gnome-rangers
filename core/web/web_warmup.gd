class_name WebWarmup
extends Node
## Draws every shader, material and effect of both acts once at boot, behind a loading cover,
## so the browser compiles them before a fight instead of in the middle of one.
##
## Effects, actors and levels enter a tiny rig in its own world with their scripts running, so
## the materials and meshes they create in `_ready` exist. Each piece of geometry is copied in
## front of the camera with its own mesh, overrides and instancing, and drawn under each
## level's real lights. Every drawn material stays referenced for the rest of the run: once the
## last material of a kind is freed, Godot frees its shader and the browser compiles it again.

signal finished

## Samples added per frame.
const BATCH: int = 8
## Frames a finished stage stays on screen.
const SETTLE_FRAMES: int = 2
## Where the rig draws: far above the level geometry.
const STAGE := Vector3(0.0, 300.0, 0.0)
const SAMPLE_SIZE: float = 0.4
const SHADER_PATHS: Array[String] = [
	"res://fx/shaders/forest_floor.gdshader",
	"res://fx/shaders/foliage_wind.gdshader",
	"res://fx/shaders/cat_fur.gdshader",
	"res://fx/shaders/rim_light.gdshader",
	"res://fx/shaders/web_tree_ring.gdshader",
	"res://fx/shaders/web_sun_shaft.gdshader",
	"res://fx/fog_gate/fog_curtain.gdshader",
]
const LEVEL_PATHS: Array[String] = [
	"res://levels/rootfall_hollow/rootfall_hollow.tscn",
	"res://levels/briar_hollow/briar_hollow.tscn",
]
const ACTOR_PATHS: Array[String] = [
	"res://actors/player/player.tscn",
	"res://actors/mount/cat_mount.tscn",
	"res://actors/bosses/orc_brute/grukk.tscn",
	"res://actors/bosses/briar_hunter/skarn.tscn",
	"res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn",
	"res://actors/enemies/goblin_spear/goblin_spear.tscn",
	"res://actors/projectiles/arrow.tscn",
]
const EFFECT_PATHS: Array[String] = [
	"res://actors/projectiles/javelin.tscn",
	"res://fx/telegraph/telegraph.tscn",
	"res://fx/telegraph/lane_telegraph.tscn",
	"res://fx/boss_vfx/roar_wave.tscn",
	"res://fx/boss_vfx/death_burst.tscn",
	"res://fx/hit_feedback/stagger_ring.tscn",
	"res://fx/hit_feedback/spark_burst.tscn",
]

var is_done: bool = false
## Whether sounds are copied into WebAudio here, and how; tests replace both.
var registers_sounds: bool = OS.has_feature("web")
var sound_registrar: Callable = _register_stream

## Geometry configurations already sampled, see [method signature].
var _drawn: Dictionary = {}
## Keeps the drawn materials, and so their compiled shaders, alive.
var _retained: Array[Material] = []
var _cover: CanvasLayer = null
var _viewport: SubViewport = null
var _camera: Camera3D = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_add_cover()
	_run()


func _input(_event: InputEvent) -> void:
	# The cover takes the mouse; keys and pads must not press the title buttons under it.
	if not is_done:
		get_viewport().set_input_as_handled()


## The materials kept alive for the rest of the run.
func retained_materials() -> Array[Material]:
	return _retained


## The [method signature] of everything drawn.
func drawn_signatures() -> Array:
	return _drawn.keys()


## What makes `node` need its own shader program or draw path: its mesh, instancing, shadow
## casting and every material (with next passes), by what each one compiles to.
static func signature(node: GeometryInstance3D) -> String:
	var mesh: Mesh = _mesh_of(node)
	var parts: PackedStringArray = [node.get_class(), str(node.cast_shadow)]
	parts.append(str(mesh.get_class() if mesh != null else "none"))
	for material: Material in _materials_of(node):
		var pass_material: Material = material
		while pass_material != null:
			parts.append(_material_kind(pass_material))
			pass_material = pass_material.next_pass
		parts.append("|")
	return ",".join(parts)


static func sound_paths() -> Array[String]:
	var paths: Array[String] = MusicDirector.ARENA_STREAM_PATHS.duplicate()
	for path: String in SFX.BANK.values():
		paths.append(path)
	return paths


func _run() -> void:
	var mouse: Input.MouseMode = Input.mouse_mode
	var spawn: Transform3D = GameState.spawn_transform
	_add_rig()
	await _settle()
	await _draw_shaders()
	for path: String in EFFECT_PATHS:
		await _add_effect(path)
	for path: String in ACTOR_PATHS:
		await _add_actor(path)
	_register_sounds()
	for path: String in LEVEL_PATHS:
		await _draw_level(path)
	GameState.spawn_transform = spawn
	Input.mouse_mode = mouse
	_viewport.free()
	_viewport = null
	_cover.free()
	_cover = null
	is_done = true
	set_process_input(false)
	finished.emit()


func _settle() -> void:
	for _frame: int in SETTLE_FRAMES:
		await get_tree().process_frame


func _add_cover() -> void:
	_cover = CanvasLayer.new()
	_cover.layer = 100
	var back := ColorRect.new()
	back.color = Palette.FOREST_SHADOW
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(back)
	var label := Label.new()
	label.text = "Loading..."
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cover.add_child(label)
	add_child(_cover)


func _add_rig() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(64, 64)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.position = STAGE + Vector3(0.0, 1.0, 4.0)
	_viewport.add_child(_camera)
	_camera.make_current()


## Every project shader, plain and instanced, plus the two materials no scene holds.
func _draw_shaders() -> void:
	var materials: Array[Material] = []
	for path: String in SHADER_PATHS:
		var material := ShaderMaterial.new()
		material.shader = load(path) as Shader
		materials.append(material)
	materials.append(load("res://fx/materials/rim_light_pass.tres") as Material)
	materials.append(HitFeedback.make_flash_material())
	var quad := BoxMesh.new()
	for material: Material in materials:
		var single := MeshInstance3D.new()
		single.mesh = quad
		single.material_override = material
		_add_sample(single)
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = quad
		var many := MultiMeshInstance3D.new()
		many.multimesh = multimesh
		many.material_override = material
		_add_sample(many)
		single.free()
		many.free()
	await _settle()


## Samples what an effect draws and frees it: most effects free themselves mid-warmup anyway.
func _add_effect(path: String) -> void:
	var effect: Node = (load(path) as PackedScene).instantiate()
	_viewport.add_child(effect)
	# Never configured by a boss: a telegraph growing over a zero-length windup is NaN.
	effect.set_process(false)
	var lane := effect as LaneTelegraph
	if lane != null:
		lane.preview()
	await _sample_tree(effect)
	effect.free()


## Actors stay in front of the camera, frozen, so their skinned meshes are drawn too.
func _add_actor(path: String) -> void:
	var actor: Node = (load(path) as PackedScene).instantiate()
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	_viewport.add_child(actor)
	var body := actor as Node3D
	if body != null:
		body.global_position = STAGE
	# An actor's own lamp (Grukk's rim light) would light every sample, and the unlit variants
	# would never be drawn; the lamp pass of each level covers the lit ones.
	for node: Node in actor.find_children("*", "OmniLight3D", true, false):
		(node as OmniLight3D).visible = false
	# An actor's own camera must not take the rig over.
	_camera.make_current()
	await _sample_tree(actor)


## Builds a whole level as the game does (actors, scatter, browser look), samples it and draws
## every sample so far under its lights, with and without a lamp nearby (rim and stagger
## flashes pick another variant).
func _draw_level(path: String) -> void:
	var level: Node = (load(path) as PackedScene).instantiate()
	level.process_mode = Node.PROCESS_MODE_DISABLED
	for node: Node in level.find_children("*", "AudioStreamPlayer", true, false):
		(node as AudioStreamPlayer).autoplay = false
	_viewport.add_child(level)
	_camera.make_current()
	await _sample_tree(level)
	await _settle()
	var lamp := OmniLight3D.new()
	lamp.omni_range = 8.0
	lamp.position = STAGE + Vector3(0.0, 1.0, 1.0)
	_viewport.add_child(lamp)
	await _settle()
	lamp.free()
	level.free()


func _sample_tree(root: Node) -> void:
	var found: Array[Node] = root.find_children("*", "GeometryInstance3D", true, false)
	found.append(root)
	var added: int = 0
	for node: Node in found:
		if node is GeometryInstance3D and _add_sample(node as GeometryInstance3D):
			added += 1
			if added % BATCH == 0:
				await get_tree().process_frame


## Copies `source`'s draw configuration in front of the camera; false when already there.
func _add_sample(source: GeometryInstance3D) -> bool:
	var mesh: Mesh = _mesh_of(source)
	if mesh == null:
		return false
	var key: String = signature(source)
	for material: Material in _materials_of(source):
		key += ",%d" % (0 if material == null else material.get_instance_id())
		_retain(material)
	if _drawn.has(signature(source)) and _drawn.has(key):
		return false
	_drawn[signature(source)] = true
	_drawn[key] = true
	var sample: GeometryInstance3D = _copy_of(source)
	if sample == null:
		return false
	sample.material_override = source.material_override
	sample.material_overlay = source.material_overlay
	sample.cast_shadow = source.cast_shadow
	# Shrunk and centred on the stage, so no mesh is culled for its size or offset.
	var box: AABB = mesh.get_aabb()
	var scale: float = SAMPLE_SIZE / maxf(box.get_longest_axis_size(), SAMPLE_SIZE)
	sample.transform = Transform3D(
		Basis.from_scale(Vector3.ONE * scale), STAGE - box.get_center() * scale
	)
	_viewport.add_child(sample)
	return true


func _copy_of(source: GeometryInstance3D) -> GeometryInstance3D:
	if source is MeshInstance3D:
		var original := source as MeshInstance3D
		var single := MeshInstance3D.new()
		single.mesh = original.mesh
		for surface: int in original.mesh.get_surface_count():
			single.set_surface_override_material(
				surface, original.get_surface_override_material(surface)
			)
		return single
	if source is MultiMeshInstance3D:
		var original_many: MultiMesh = (source as MultiMeshInstance3D).multimesh
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = original_many.use_colors
		multimesh.use_custom_data = original_many.use_custom_data
		multimesh.mesh = original_many.mesh
		multimesh.instance_count = 1
		multimesh.set_instance_transform(0, Transform3D.IDENTITY)
		if multimesh.use_colors:
			multimesh.set_instance_color(0, Color.WHITE)
		var many := MultiMeshInstance3D.new()
		many.multimesh = multimesh
		return many
	if source is CPUParticles3D:
		var particles := source.duplicate(0) as CPUParticles3D
		particles.process_mode = Node.PROCESS_MODE_ALWAYS
		particles.visible = true
		particles.one_shot = false
		particles.emitting = true
		return particles
	return null


func _retain(material: Material) -> void:
	var pass_material: Material = material
	while pass_material != null and not _retained.has(pass_material):
		_retained.append(pass_material)
		pass_material = pass_material.next_pass


static func _mesh_of(node: GeometryInstance3D) -> Mesh:
	if node is MeshInstance3D:
		return (node as MeshInstance3D).mesh
	if node is MultiMeshInstance3D:
		var multimesh: MultiMesh = (node as MultiMeshInstance3D).multimesh
		return null if multimesh == null else multimesh.mesh
	if node is CPUParticles3D:
		return (node as CPUParticles3D).mesh
	return null


## The override, the overlay and each surface's active material.
static func _materials_of(node: GeometryInstance3D) -> Array[Material]:
	var materials: Array[Material] = [node.material_override, node.material_overlay]
	var mesh: Mesh = _mesh_of(node)
	for surface: int in 0 if mesh == null else mesh.get_surface_count():
		var instance := node as MeshInstance3D
		materials.append(
			(
				instance.get_active_material(surface)
				if instance != null
				else mesh.surface_get_material(surface)
			)
		)
	return materials


## A shader material compiles from its shader; a standard one from its switches and which
## textures it has.
static func _material_kind(material: Material) -> String:
	var shaded := material as ShaderMaterial
	if shaded != null:
		return "" if shaded.shader == null else shaded.shader.resource_path
	var kind: PackedStringArray = [material.get_class()]
	for property: Dictionary in material.get_property_list():
		if not int(property["usage"]) & PROPERTY_USAGE_STORAGE:
			continue
		var name: String = property["name"]
		if name == "render_priority" or name.begins_with("resource_"):
			continue
		match int(property["type"]):
			TYPE_BOOL, TYPE_INT:
				kind.append("%s=%d" % [name, int(material.get(name))])
			TYPE_OBJECT:
				if material.get(name) is Texture:
					kind.append(name)
	return ";".join(kind)


## The browser copies a sound into WebAudio on its first play; do that now.
func _register_sounds() -> void:
	for path: String in sound_paths():
		var stream := load(path) as AudioStream
		if registers_sounds and stream != null:
			sound_registrar.call(stream)


func _register_stream(stream: AudioStream) -> void:
	if not AudioServer.is_stream_registered_as_sample(stream):
		AudioServer.register_stream_as_sample(stream)
