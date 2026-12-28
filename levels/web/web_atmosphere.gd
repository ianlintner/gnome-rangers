class_name WebAtmosphere
extends Node3D
## The painted storybook look of the browser build (`QualityTier.WEB`).
##
## WebGL2 has no volumetric fog, bounced light or contact shade, so this node stands in for them
## at runtime: a gradient sky and distance fog, a tinted ambient with an optional cool fill,
## rings of painted tree silhouettes beyond the real trunks, soft sun shafts and a crown shade
## on the ground built from the trunks and crowns in the scene. It only ever touches the private
## environment copy it is given and a duplicate of the ground material; [method restore] undoes
## the latter.

const TREE_SHADER: Shader = preload("res://fx/shaders/web_tree_ring.gdshader")
const SHAFT_SHADER: Shader = preload("res://fx/shaders/web_sun_shaft.gdshader")
## Ring perimeters as offsets (metres) from the ground rectangle, near to far.
const RING_OFFSETS: Array[float] = [-12.0, 4.0, 22.0]
## How far each ring's colour is pulled toward the fog colour, on top of the distance fog.
const RING_HAZE: Array[float] = [0.0, 0.3, 0.55]
const RING_SPACING: float = 9.0
const TREE_SIZE := Vector2(17.0, 34.0)
const SHAFT_SIZE := Vector2(4.5, 34.0)
const SHADE_PIXELS_PER_METRE: float = 1.0
const TRUNK_SHADE_RADIUS: float = 9.0
const CROWN_SHADE_RADIUS: float = 7.0
const TRUNK_CONTAINERS: Array[String] = [
	"Props/ArenaFrame", "Props/PathTrunks", "Props/HollowBanks"
]

## White is open ground, dark is under a crown; covers the config's `ground_rect`.
var crown_shade_image: Image = null

var _ground: MeshInstance3D = null
var _previous_override: Material = null


## Dresses `level` according to `config`. `environment` must be the level's private copy.
func build(
	level: Node3D, environment: Environment, sun: DirectionalLight3D, config: Dictionary
) -> void:
	_grade_environment(environment, config)
	sun.shadow_opacity = config["shadow_opacity"]
	if not config.get("skip_sky_fill", false):
		_add_sky_fill(config)
	_add_tree_rings(config)
	_add_sun_shafts(sun, config)
	_add_crown_shade(level, config)


## Puts the ground material back; call before freeing the node while the level lives on.
func restore() -> void:
	if _ground != null:
		_ground.material_override = _previous_override
		_ground = null


func _grade_environment(environment: Environment, config: Dictionary) -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = config["sky_top"]
	sky_material.sky_horizon_color = config["sky_horizon"]
	sky_material.sky_curve = 0.12
	sky_material.ground_horizon_color = config["fog_color"]
	sky_material.ground_bottom_color = config["ground_bottom"]
	sky_material.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment.sky = sky
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = config["ambient_color"]
	environment.ambient_light_energy = config["ambient_energy"]
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = config["fog_color"]
	environment.fog_light_energy = 1.0
	environment.fog_depth_begin = config["fog_begin"]
	environment.fog_depth_end = config["fog_end"]
	environment.fog_density = config["fog_density"]
	environment.fog_sky_affect = 0.15
	environment.volumetric_fog_enabled = false
	environment.sdfgi_enabled = false
	environment.ssil_enabled = false
	environment.ssao_enabled = false


func _add_sky_fill(config: Dictionary) -> void:
	var fill := DirectionalLight3D.new()
	fill.name = "WebSkyFill"
	fill.light_color = config["sky_fill_color"]
	fill.light_energy = config["sky_fill_energy"]
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	fill.rotation_degrees = Vector3(-55.0, 35.0, 0.0)
	add_child(fill)


func _add_tree_rings(config: Dictionary) -> void:
	var rect: Rect2 = config["ground_rect"]
	var color: Color = config["tree_ring_color"]
	var haze: Color = config["fog_color"]
	var quad := QuadMesh.new()
	quad.size = TREE_SIZE
	quad.center_offset = Vector3(0.0, TREE_SIZE.y * 0.5, 0.0)
	var random := RandomNumberGenerator.new()
	random.seed = 20261228
	for ring: int in RING_OFFSETS.size():
		var material := ShaderMaterial.new()
		material.shader = TREE_SHADER
		material.set_shader_parameter(&"tree_color", color.lerp(haze, RING_HAZE[ring]))
		var transforms: Array[Transform3D] = _ring_transforms(rect.grow(RING_OFFSETS[ring]), random)
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = quad
		multimesh.instance_count = transforms.size()
		for index: int in transforms.size():
			multimesh.set_instance_transform(index, transforms[index])
		var instance := MultiMeshInstance3D.new()
		instance.name = "TreeRing%d" % ring
		instance.multimesh = multimesh
		instance.material_override = material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(instance)


## Cards along the rectangle's edges, each facing into the level, with jittered size.
func _ring_transforms(rect: Rect2, random: RandomNumberGenerator) -> Array[Transform3D]:
	var corners: Array[Vector2] = [
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	]
	var transforms: Array[Transform3D] = []
	for side: int in 4:
		var from: Vector2 = corners[side]
		var to: Vector2 = corners[(side + 1) % 4]
		var count: int = ceili(from.distance_to(to) / RING_SPACING)
		var along: Vector2 = from.direction_to(to)
		var yaw: float = -along.angle()
		for step: int in count:
			var point: Vector2 = from.lerp(to, (step + random.randf_range(0.2, 0.8)) / count)
			var size: float = random.randf_range(0.7, 1.25)
			var basis := Basis(Vector3.UP, yaw).scaled_local(Vector3(size, size, size))
			transforms.append(Transform3D(basis, Vector3(point.x, -1.0, point.y)))
	return transforms


func _add_sun_shafts(sun: DirectionalLight3D, config: Dictionary) -> void:
	var material := ShaderMaterial.new()
	material.shader = SHAFT_SHADER
	material.set_shader_parameter(&"shaft_color", config["sun_shaft_color"])
	var quad := QuadMesh.new()
	quad.size = SHAFT_SIZE
	# The card's long axis follows the sunlight; it is turned about that axis to face down-level.
	var up: Vector3 = sun.global_transform.basis.z.normalized()
	var side: Vector3 = up.cross(Vector3.BACK).normalized()
	var basis := Basis(side, up, side.cross(up))
	var anchors: Array = config.get("shaft_anchors", [])
	for index: int in anchors.size():
		var shaft := MeshInstance3D.new()
		shaft.name = "SunShaft%d" % index
		shaft.mesh = quad
		shaft.material_override = material
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shaft.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		var anchor: Vector3 = anchors[index]
		shaft.transform = Transform3D(basis, anchor + up * SHAFT_SIZE.y * 0.45)
		add_child(shaft)


func _add_crown_shade(level: Node3D, config: Dictionary) -> void:
	var ground := level.get_node_or_null(^"Ground/Mesh") as MeshInstance3D
	if ground == null:
		return
	var material := ground.get_active_material(0) as ShaderMaterial
	if material == null:
		return
	var rect: Rect2 = config["ground_rect"]
	crown_shade_image = _bake_crown_shade(level, rect)
	var copy := material.duplicate() as ShaderMaterial
	copy.set_shader_parameter(
		&"crown_shade_mask", ImageTexture.create_from_image(crown_shade_image)
	)
	copy.set_shader_parameter(&"crown_shade_strength", config["crown_shade_strength"])
	_ground = ground
	_previous_override = ground.material_override
	ground.material_override = copy


func _bake_crown_shade(level: Node3D, rect: Rect2) -> Image:
	var size := Vector2i((rect.size * SHADE_PIXELS_PER_METRE).ceil())
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_L8)
	image.fill(Color.WHITE)
	for path: String in TRUNK_CONTAINERS:
		var container: Node = level.get_node_or_null(path)
		if container == null:
			continue
		for child: Node in container.get_children():
			var trunk := child as Node3D
			if trunk != null and String(trunk.name).begins_with("trunk_giant_"):
				_stamp(image, rect, trunk.global_position, TRUNK_SHADE_RADIUS)
	for child: Node in level.get_children():
		var crowns := child as RootfallCrowns
		if crowns == null:
			continue
		for crown: Transform3D in crowns.crown_transforms:
			var at: Vector3 = crowns.global_transform * crown.origin
			_stamp(image, rect, at, CROWN_SHADE_RADIUS * crown.basis.get_scale().x)
	return image


## Darkens a soft disc around `at`; overlapping discs keep the darker value.
func _stamp(image: Image, rect: Rect2, at: Vector3, radius: float) -> void:
	var centre: Vector2 = (Vector2(at.x, at.z) - rect.position) * SHADE_PIXELS_PER_METRE
	var reach: float = radius * SHADE_PIXELS_PER_METRE
	var bounds := Rect2i(
		Vector2i(centre - Vector2(reach, reach)), Vector2i.ONE * ceili(reach * 2.0)
	)
	bounds = bounds.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	for y: int in range(bounds.position.y, bounds.end.y):
		for x: int in range(bounds.position.x, bounds.end.x):
			var falloff: float = smoothstep(reach * 0.25, reach, centre.distance_to(Vector2(x, y)))
			if falloff < image.get_pixel(x, y).r:
				image.set_pixel(x, y, Color(falloff, falloff, falloff))
