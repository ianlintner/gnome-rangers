class_name StaggerRing
extends Node3D
## One-shot poise-break burst: an expanding golden ring and a brief warm flash. Frees itself.

const LIFETIME: float = 0.55
const START_SCALE: float = 1.0
const END_SCALE: float = 3.0
const FLASH_ENERGY: float = 3.0

## Kept for the whole run: freeing the last material of a kind also frees its shader, and
## the browser then compiles it again in the middle of a fight.
static var _template: StandardMaterial3D = null

var _material: StandardMaterial3D = null

@onready var _ring: MeshInstance3D = $Ring
@onready var _flash: OmniLight3D = $Flash


func _ready() -> void:
	_material = _material_template().duplicate() as StandardMaterial3D
	_ring.material_override = _material
	_ring.scale = Vector3.ONE * START_SCALE
	_flash.light_color = Palette.BLANKET_OCHRE
	_flash.light_energy = FLASH_ENERGY
	var tween: Tween = create_tween().set_parallel()
	tween.tween_property(_ring, "scale", Vector3.ONE * END_SCALE, LIFETIME).set_ease(Tween.EASE_OUT)
	tween.tween_property(_material, "albedo_color:a", 0.0, LIFETIME).set_ease(Tween.EASE_IN)
	tween.tween_property(_flash, "light_energy", 0.0, LIFETIME * 0.4)
	tween.chain().tween_callback(queue_free)


static func _material_template() -> StandardMaterial3D:
	if _template == null:
		_template = StandardMaterial3D.new()
		_template.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_template.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_template.no_depth_test = true  # a big torso must not hide the ring
		_template.albedo_color = Palette.BLANKET_OCHRE.lightened(0.35)
	return _template
