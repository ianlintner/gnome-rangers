class_name SpearPropTint
extends MeshInstance3D
## Palette-token tint for the goblin spear's shaft and blade. Keeps scene files free
## of inline hex (see docs/art-direction.md) while making the variant readable at
## fight distance: ochre shaft, iron-edge blade.

@export_enum("shaft", "blade") var part: String = "shaft"


func _ready() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Palette.BLANKET_OCHRE if part == "shaft" else Palette.IRON_EDGE
	material.metallic = 0.35 if part == "blade" else 0.0
	material.roughness = 0.55
	# A thin mesh is almost all edge: the spear edge light keeps it off the path in grayscale.
	material.next_pass = ActorFigureGround.make_rim(ActorFigureGround.Role.SPEAR)
	material_override = material
