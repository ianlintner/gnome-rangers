class_name WebWarmup
extends Node
## Draws every shader, material and effect of both acts once at boot, behind a loading cover,
## so the browser compiles them before a fight instead of in the middle of one.
##
## The work is sliced over frames. A tiny rig in its own world is lit like each level; the
## level and actor scenes are only instantiated, never added to the tree, so none of their
## scripts run. Every drawn material stays referenced for the rest of the run: once the last
## material of a kind is freed, Godot frees its shader and the browser compiles it again.

signal finished

## Materials drawn per frame.
const BATCH: int = 8
## Frames a finished stage stays on screen.
const SETTLE_FRAMES: int = 2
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
	"res://fx/hit_feedback/hit_feedback.tscn",
]
## Effects add their materials in `_ready`, so these enter the rig's tree.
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

## Material instance ids, plus instancing, already drawn.
var _drawn: Dictionary = {}
## Keeps the drawn materials, and so their compiled shaders, alive.
var _retained: Array[Material] = []
var _cover: CanvasLayer = null
var _viewport: SubViewport = null
var _quad := BoxMesh.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_quad.size = Vector3.ONE * 0.4
	_add_cover()
	_run()


func _input(_event: InputEvent) -> void:
	# The cover takes the mouse; keys and pads must not press the title buttons under it.
	if not is_done:
		get_viewport().set_input_as_handled()


## The materials kept alive for the rest of the run.
func retained_materials() -> Array[Material]:
	return _retained


func _run() -> void:
	_add_rig()
	await _settle()
	await _draw(_shader_materials())
	for path: String in EFFECT_PATHS:
		_add_effect(path)
	await _settle()
	for path: String in LEVEL_PATHS:
		await _draw_scene(path, true)
	for path: String in ACTOR_PATHS:
		await _draw_scene(path, false)
	_register_sounds()
	await _draw_lit_and_unlit()
	_viewport.free()
	_viewport = null
	_cover.free()
	_cover = null
	is_done = true
	set_process_input(false)
	finished.emit()


## A lamp nearby (rim lights, the stagger flash) and the levels' unshadowed fill light each
## pick other variants, so everything in the rig is drawn with and without both. Burst
## effects are restarted each time.
func _draw_lit_and_unlit() -> void:
	for node: Node in _viewport.find_children("*", "OmniLight3D", true, false):
		(node as OmniLight3D).visible = false
	var lamp := OmniLight3D.new()
	lamp.omni_range = 8.0
	_viewport.add_child(lamp)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30.0, -120.0, 0.0)
	_viewport.add_child(fill)
	for pass_index: int in 4:
		lamp.visible = (pass_index & 1) != 0
		fill.visible = (pass_index & 2) != 0
		for node: Node in _viewport.find_children("*", "CPUParticles3D", true, false):
			(node as CPUParticles3D).restart()
		await _settle()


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
	var camera := Camera3D.new()
	camera.position = Vector3(0.0, 1.0, 4.0)
	_viewport.add_child(camera)
	camera.current = true
	# The same kind of sun, depth fog and post-processing as the levels: all three pick
	# shader variants.
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	_viewport.add_child(sun)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	environment.sky.sky_material = ProceduralSkyMaterial.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.glow_enabled = true
	environment.adjustment_enabled = true
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)


func _shader_materials() -> Array:
	var found: Array = []
	for path: String in SHADER_PATHS:
		var material := ShaderMaterial.new()
		material.shader = load(path) as Shader
		found.append([material, false])
		found.append([material, true])
	found.append([load("res://fx/materials/rim_light_pass.tres") as Material, false])
	found.append([HitFeedback.make_flash_material(), false])
	return found


func _add_effect(path: String) -> void:
	var effect: Node = (load(path) as PackedScene).instantiate()
	_viewport.add_child(effect)
	# Never configured by a boss: a telegraph growing over a zero-length windup is NaN.
	effect.set_process(false)
	var lane := effect as LaneTelegraph
	if lane != null:
		lane.preview()
	var burst := effect as SparkBurst
	if burst != null:
		burst.play(Vector3.ZERO, 20.0)
	for entry: Array in _materials_in(effect, false):
		_retain(entry[0] as Material)


## Instantiates a scene off the tree, draws what it is made of and frees it again.
func _draw_scene(path: String, instanced: bool) -> void:
	var scene: Node = (load(path) as PackedScene).instantiate()
	var found: Array = _materials_in(scene, instanced)
	scene.free()
	await _draw(found)


## `[material, instanced]` pairs below `node`. Level props are drawn both ways, because the
## foliage and tree rings come as MultiMeshes.
func _materials_in(node: Node, instanced: bool) -> Array:
	var found: Array = []
	var materials: Array[Material] = []
	var mesh_node := node as MeshInstance3D
	if mesh_node != null and mesh_node.mesh != null:
		materials.append(mesh_node.material_overlay)
		for surface: int in mesh_node.mesh.get_surface_count():
			materials.append(mesh_node.get_active_material(surface))
	var particles := node as CPUParticles3D
	if particles != null and particles.mesh != null:
		materials.append(particles.material_override)
		materials.append(particles.mesh.surface_get_material(0))
	for material: Material in materials:
		if material != null:
			found.append([material, false])
			if instanced:
				found.append([material, true])
	var scatter := node as FoliageScatter
	if scatter != null and scatter.source_scene != null:
		var source: Node = scatter.source_scene.instantiate()
		for entry: Array in _materials_in(source, true):
			found.append(entry)
		source.free()
	for child: Node in node.get_children():
		found.append_array(_materials_in(child, instanced))
	return found


func _draw(entries: Array) -> void:
	var added: int = 0
	for entry: Array in entries:
		var material := entry[0] as Material
		var instanced: bool = entry[1]
		var key: String = "%d:%s" % [material.get_instance_id(), instanced]
		if _drawn.has(key):
			continue
		_drawn[key] = true
		_retain(material)
		_add_sample(material, instanced)
		added += 1
		if added % BATCH == 0:
			await get_tree().process_frame
	await _settle()


func _retain(material: Material) -> void:
	if material != null and not _retained.has(material):
		_retained.append(material)


func _add_sample(material: Material, instanced: bool) -> void:
	var sample: GeometryInstance3D = null
	if instanced:
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = _quad
		multimesh.instance_count = 1
		multimesh.set_instance_transform(0, Transform3D.IDENTITY)
		var many := MultiMeshInstance3D.new()
		many.multimesh = multimesh
		sample = many
	else:
		var single := MeshInstance3D.new()
		single.mesh = _quad
		sample = single
	sample.material_override = material
	_viewport.add_child(sample)


## The browser copies a sound into WebAudio on its first play; do that now.
func _register_sounds() -> void:
	var streams: Array[AudioStream] = []
	for path: String in MusicDirector.ARENA_STREAM_PATHS:
		streams.append(load(path) as AudioStream)
	for path: String in SFX.BANK.values():
		streams.append(load(path) as AudioStream)
	if not OS.has_feature("web"):
		return
	for stream: AudioStream in streams:
		if stream != null and not AudioServer.is_stream_registered_as_sample(stream):
			AudioServer.register_stream_as_sample(stream)
