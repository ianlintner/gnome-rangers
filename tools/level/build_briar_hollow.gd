extends "res://tools/level/build_rootfall.gd"
## Generates `levels/briar_hollow/briar_hollow.tscn`, its navmesh and ground mask from
## [BriarLayout]. Node, save and stable-id helpers come from the Rootfall builder.
##
## Usage (no display required):
##   godot --headless --import --path .
##   godot --headless --path . res://tools/level/build_briar_hollow.tscn

const BRIAR_SCENE: String = "res://levels/briar_hollow/briar_hollow.tscn"
const BRIAR_NAVMESH: String = "res://levels/briar_hollow/navmesh.res"
const BRIAR_MASK: String = "res://levels/briar_hollow/ground_mask.res"
const SKARN_SCENE: String = "res://actors/bosses/briar_hunter/skarn.tscn"
## A low evening sun, raking across the hollow toward the approaching player.
const DUSK_SUN_DIRECTION := Vector3(-0.45, -0.5, 0.74)
const BOUNDARY_THICKNESS: float = 2.0

## Output paths of the two resources the scene depends on; tests point them at a bad path.
var mask_path: String = BRIAR_MASK
var navmesh_path: String = BRIAR_NAVMESH

# Set when a dependency cannot be saved, so the committed scene is left untouched.
var _save_failed: bool = false


func _ready() -> void:
	var previous: String = _read_text(BRIAR_SCENE)
	var level: Node3D = _build_briar()
	add_child(level)
	await get_tree().process_frame
	if _save_failed or not _bake_briar_navigation(level):
		get_tree().quit(1)
		return
	var packed := PackedScene.new()
	if packed.pack(level) != OK or ResourceSaver.save(packed, BRIAR_SCENE) != OK:
		push_error("build_briar_hollow: failed to save %s" % BRIAR_SCENE)
		get_tree().quit(1)
		return
	_stable_unique_ids(BRIAR_SCENE, previous)
	print("build_briar_hollow: wrote %s" % BRIAR_SCENE)
	get_tree().quit(0)


func _build_briar() -> Node3D:
	var level := Node3D.new()
	level.name = "BriarHollow"
	level.set_script(load("res://levels/briar_hollow/briar_hollow.gd"))
	_add_environment(level)
	_set_dusk_sun(level.get_node("Sun") as DirectionalLight3D)
	_add_ground(level)
	_add_boundary(level)
	var props := Node3D.new()
	props.name = "Props"
	_attach(level, props)
	BriarProps.new(_factory).populate(props, level)
	_add_arena_wall(level)
	_add_foliage(level)
	_add_markers(level)
	_add_encounters(level)
	_add_gate(level)
	var audio := AudioStreamPlayer.new()
	audio.name = "AmbientLoop"
	audio.stream = load("res://assets/audio/forest_ambient_loop.wav") as AudioStream
	audio.autoplay = true
	audio.volume_db = -14.0
	audio.bus = &"Music"
	_attach(level, audio)
	var region := NavigationRegion3D.new()
	region.name = "NavigationRegion3D"
	_attach(level, region)
	return level


func _set_dusk_sun(sun: DirectionalLight3D) -> void:
	sun.light_color = Color(1.0, 0.66, 0.38)
	sun.light_energy = 2.6
	sun.look_at_from_position(
		Vector3(0.0, 40.0, 0.0), DUSK_SUN_DIRECTION * 10.0 + Vector3(0.0, 40.0, 0.0)
	)


func _ground_material() -> ShaderMaterial:
	var mask := ImageTexture.create_from_image(BriarGroundMask.build_image())
	if ResourceSaver.save(mask, mask_path) != OK:
		push_error("build_briar_hollow: failed to save %s" % mask_path)
		_save_failed = true
		return null
	var material := ShaderMaterial.new()
	material.shader = load(FLOOR_SHADER_PATH) as Shader
	var layers: Dictionary = {"ground": "forrest_ground_01", "litter": "leaves_forest_ground"}
	for layer: String in layers:
		var set_name: String = layers[layer]
		for pair: Array in [["albedo", "Diffuse"], ["normal", "nor_gl"], ["rough", "Rough"]]:
			material.set_shader_parameter(
				"%s_%s" % [layer, pair[0]], load(TEXTURES % [set_name, set_name, pair[1]])
			)
	material.set_shader_parameter("blend_mask", load(mask_path))
	var rect: Rect2 = BriarLayout.GROUND_RECT
	material.set_shader_parameter(
		"mask_rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y)
	)
	return material


func _add_ground(level: Node3D) -> void:
	var rect: Rect2 = BriarLayout.GROUND_RECT
	var centre := Vector3(rect.get_center().x, 0.0, rect.get_center().y)
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_mask = 0
	_attach(level, ground)
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	var plane := PlaneMesh.new()
	plane.size = rect.size
	plane.material = _ground_material()
	mesh_instance.mesh = plane
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.position = centre
	_attach(ground, mesh_instance)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = Vector3(rect.size.x, 0.4, rect.size.y)
	shape.shape = box
	shape.position = centre + Vector3(0.0, -0.2, 0.0)
	_attach(ground, shape)


## The ground is a finite box, so a wall on each edge keeps actors from walking off it.
func _add_boundary(level: Node3D) -> void:
	var rect: Rect2 = BriarLayout.GROUND_RECT
	var centre: Vector2 = rect.get_center()
	var across := Vector3(rect.size.x + BOUNDARY_THICKNESS, 16.0, BOUNDARY_THICKNESS)
	var along := Vector3(BOUNDARY_THICKNESS, 16.0, rect.size.y + BOUNDARY_THICKNESS)
	var boundary := StaticBody3D.new()
	boundary.name = "Boundary"
	_attach(level, boundary)
	for edge: Array in [
		["North", Vector3(centre.x, 8.0, rect.position.y), across],
		["South", Vector3(centre.x, 8.0, rect.end.y), across],
		["West", Vector3(rect.position.x, 8.0, centre.y), along],
		["East", Vector3(rect.end.x, 8.0, centre.y), along],
	]:
		var shape := CollisionShape3D.new()
		shape.name = edge[0]
		var box := BoxShape3D.new()
		box.size = edge[2]
		shape.shape = box
		shape.position = edge[1]
		_attach(boundary, shape)


func _add_arena_wall(level: Node3D) -> void:
	var wall := StaticBody3D.new()
	wall.name = "ArenaWall"
	_attach(level, wall)
	var segments: int = 40
	var radius: float = BriarLayout.WALL_RADIUS
	var gate_angle: float = BriarLayout.GATE_HALF_WIDTH / radius
	for i: int in range(segments):
		var theta: float = float(i) / float(segments) * TAU
		if absf(wrapf(theta, -PI, PI)) < gate_angle:
			continue
		var shape := CollisionShape3D.new()
		shape.name = "Segment%d" % i
		var box := BoxShape3D.new()
		box.size = Vector3(TAU * radius / float(segments) + 0.4, 16.0, 1.0)
		shape.shape = box
		shape.transform = Transform3D(
			Basis(Vector3.UP, theta),
			BriarLayout.ARENA_CENTER + Vector3(sin(theta) * radius, 8.0, cos(theta) * radius)
		)
		_attach(wall, shape)


func _add_foliage(level: Node3D) -> void:
	var group := Node3D.new()
	group.name = "Foliage"
	_attach(level, group)
	var fern := load("res://assets/props/fern_cluster/fern_cluster.glb") as PackedScene
	var rock := load("res://assets/props/rock_mossy/rock_mossy.glb") as PackedScene
	var layers: Array[Array] = [
		["FernsNear", fern, 1600, 2.2, 55.0, 21, true],
		["FernsBig", fern, 320, 4.5, 95.0, 22, true],
		["Pebbles", rock, 900, 0.4, 38.0, 23, false],
	]
	for layer: Array in layers:
		var scatter := FoliageScatter.new()
		scatter.name = layer[0]
		scatter.layout_kind = &"briar"
		scatter.source_scene = layer[1]
		scatter.count = layer[2]
		scatter.target_size = layer[3]
		scatter.visibility_end = layer[4]
		scatter.seed_value = layer[5]
		scatter.wind = layer[6]
		scatter.area = BriarLayout.GROUND_RECT.grow(-4.0)
		_attach(group, scatter)


func _add_markers(level: Node3D) -> void:
	for camp: Array in [
		["Checkpoint", BriarLayout.CHECKPOINT_POS],
		["ForwardCheckpoint", BriarLayout.FORWARD_CHECKPOINT_POS],
	]:
		var checkpoint := (load(CHECKPOINT_SCENE) as PackedScene).instantiate() as Node3D
		checkpoint.name = camp[0]
		checkpoint.position = camp[1]
		_attach(level, checkpoint)
	for entry: Array in [
		["PlayerStart", BriarLayout.PLAYER_START_POS],
		["ArenaCenter", BriarLayout.ARENA_CENTER],
	]:
		var marker := Marker3D.new()
		marker.name = entry[0]
		marker.position = entry[1]
		_attach(level, marker)
	(level.get_node("PlayerStart") as Node3D).rotation.y = PI


func _add_encounters(level: Node3D) -> void:
	var spot := (load(ENCOUNTER_SPOT_SCENE) as PackedScene).instantiate() as EncounterSpot
	spot.name = "VanguardEncounter"
	spot.position = BriarLayout.path_point(BriarLayout.GLADE_INDICES[0])
	spot.mob_scenes = [load(GOBLIN_SCENE), load(GOBLIN_SPEAR_SCENE)]
	spot.spawn_offsets = [Vector3(-1.5, 0.0, 0.0), Vector3(1.5, 0.0, -0.5)]
	_attach(level, spot)


func _add_gate(level: Node3D) -> void:
	var gate := (load(FOG_GATE_SCENE) as PackedScene).instantiate() as FogGate
	gate.name = "FogGate"
	gate.position = BriarLayout.GATE_POS
	gate.boss_scene = load(SKARN_SCENE) as PackedScene
	_attach(level, gate)


func _bake_briar_navigation(level: Node3D) -> bool:
	var region := level.get_node("NavigationRegion3D") as NavigationRegion3D
	var navmesh := NavigationMesh.new()
	navmesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	navmesh.agent_radius = 0.5
	navmesh.agent_height = 1.0
	navmesh.agent_max_climb = 0.25
	navmesh.agent_max_slope = 40.0
	navmesh.cell_size = 0.25
	navmesh.cell_height = 0.25
	navmesh.region_min_size = 4.0
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(navmesh, source, level)
	NavigationServer3D.bake_from_source_geometry_data(navmesh, source)
	if ResourceSaver.save(navmesh, navmesh_path) != OK:
		push_error("build_briar_hollow: failed to save %s" % navmesh_path)
		return false
	region.navigation_mesh = load(navmesh_path) as NavigationMesh
	print("build_briar_hollow: navmesh %d polygons" % navmesh.get_polygon_count())
	return true
