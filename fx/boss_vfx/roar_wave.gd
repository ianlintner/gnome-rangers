class_name RoarWave
extends Node3D
## One-shot phase-2 roar: a shockwave torus racing out along the ground plus rising dust.

const LIFETIME: float = 1.1
## Final ring radius in metres, matching Grukk's `roar_radius`.
const RADIUS: float = 7.0

var _age: float = 0.0
var _ring_material := StandardMaterial3D.new()
var _ring := MeshInstance3D.new()


func _ready() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.86
	torus.outer_radius = 1.0
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material.albedo_color = Palette.CANOPY_HAZE
	torus.material = _ring_material
	_ring.mesh = torus
	_ring.position.y = 0.35
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	var dust: CPUParticles3D = make_puffs(Palette.LEAF_LITTER.lerp(Palette.CANOPY_HAZE, 0.4), 40)
	dust.lifetime = 0.9
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	dust.emission_ring_axis = Vector3.UP
	dust.emission_ring_radius = 3.0
	dust.emission_ring_inner_radius = 1.6
	dust.emission_ring_height = 0.2
	dust.direction = Vector3.UP
	dust.spread = 35.0
	dust.initial_velocity_min = 1.0
	dust.initial_velocity_max = 2.6
	dust.gravity = Vector3(0.0, -0.8, 0.0)
	add_child(dust)
	_grow(0.0)


func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME:
		queue_free()
		return
	_grow(_age / LIFETIME)


func _grow(progress: float) -> void:
	var radius: float = lerpf(1.0, RADIUS, ease(progress, 0.4))
	_ring.scale = Vector3(radius, 1.0 + radius * 0.25, radius)
	_ring_material.albedo_color.a = 0.85 * (1.0 - progress)


## A one-shot burst of soft unshaded blobs. CPU particles, so software renderers draw it too.
static func make_puffs(color: Color, count: int) -> CPUParticles3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	var blob := SphereMesh.new()
	blob.radius = 0.16
	blob.height = 0.32
	blob.radial_segments = 8
	blob.rings = 4
	blob.material = material
	var fade := Gradient.new()
	fade.set_color(0, Color(color, 0.9))
	fade.set_color(1, Color(color, 0.0))
	var puffs := CPUParticles3D.new()
	puffs.mesh = blob
	puffs.color_ramp = fade
	puffs.amount = count
	puffs.one_shot = true
	puffs.explosiveness = 0.95
	puffs.scale_amount_min = 0.6
	puffs.scale_amount_max = 1.8
	puffs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return puffs
