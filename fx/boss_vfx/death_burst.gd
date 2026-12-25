class_name DeathBurst
extends Node3D
## One-shot boss death: amber and moss embers thrown up from the body, then settling dust.
## Lives beside the boss rather than on it, so it finishes whatever happens to the corpse.

const LIFETIME: float = 1.8

var _age: float = 0.0


func _ready() -> void:
	_add_embers(Palette.BLANKET_OCHRE, 48)
	_add_embers(Palette.MOSS_BRIGHT, 32)
	var dust: CPUParticles3D = RoarWave.make_puffs(
		Palette.LEAF_LITTER.lerp(Palette.CANOPY_HAZE, 0.35), 36
	)
	dust.lifetime = 1.6
	dust.explosiveness = 0.75
	dust.position.y = 0.4
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = 1.8
	dust.direction = Vector3.UP
	dust.spread = 85.0
	dust.initial_velocity_min = 0.5
	dust.initial_velocity_max = 1.8
	dust.gravity = Vector3(0.0, -1.2, 0.0)
	dust.scale_amount_max = 2.6
	add_child(dust)


func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME:
		queue_free()


func _add_embers(color: Color, count: int) -> void:
	var embers: CPUParticles3D = RoarWave.make_puffs(color, count)
	embers.lifetime = 1.3
	embers.position.y = 2.0
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	embers.emission_sphere_radius = 1.0
	embers.direction = Vector3.UP
	embers.spread = 70.0
	embers.initial_velocity_min = 3.0
	embers.initial_velocity_max = 7.0
	embers.gravity = Vector3(0.0, -7.0, 0.0)
	embers.scale_amount_min = 0.6
	embers.scale_amount_max = 1.3
	add_child(embers)
