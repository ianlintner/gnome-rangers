class_name HunterGear
extends Node3D
## Procedural silhouette for Skarn so he never reads as Grukk on the shared rig: a briar
## antler crest, a long hunting javelin and a mossy buckler. Parented under `Model`, in the
## rig's unscaled space (-Z forward).

## Grip point; the javelin hangs off a pivot there so attack clips can swing it.
const HAND := Vector3(1.27, 2.0, -0.3)

var _rim: ShaderMaterial = null


func _ready() -> void:
	_rim = ActorFigureGround.make_rim(ActorFigureGround.Role.HUNTER)
	_build_antlers()
	_build_javelin()
	_build_buckler()


func _build_antlers() -> void:
	var bark: StandardMaterial3D = _material(Palette.BARK)
	for side: float in [-1.0, 1.0]:
		var root := Vector3(side * 0.22, 3.95, -0.1)
		var elbow := Vector3(side * 0.75, 4.5, 0.0)
		var tip := Vector3(side * 0.95, 5.15, -0.15)
		_add_branch(root, elbow, 0.09, bark)
		_add_branch(elbow, tip, 0.06, bark)
		_add_branch(elbow, Vector3(side * 1.3, 4.7, 0.05), 0.045, bark)
		_add_branch(root.lerp(elbow, 0.55), Vector3(side * 0.3, 4.75, -0.25), 0.04, bark)


func _build_javelin() -> void:
	var arm := Node3D.new()
	arm.name = "SpearArm"
	arm.position = HAND
	add_child(arm)
	_add_branch(
		Vector3(0, -1.6, 0.2), Vector3(0, 2.2, -0.25), 0.07, _material(Palette.BARK), -1.0, arm
	)
	_add_branch(
		Vector3(0, 2.2, -0.25),
		Vector3(0, 2.75, -0.31),
		0.14,
		_material(Palette.IRON_EDGE),
		0.0,
		arm
	)


func _build_buckler() -> void:
	var centre := Vector3(-1.35, 2.2, -0.35)
	_add_branch(
		centre,
		centre + Vector3(0, 0, -0.14),
		0.65,
		_material(Palette.BARK.lerp(Palette.LEATHER, 0.5))
	)
	_add_branch(
		centre + Vector3(0, 0, -0.14),
		centre + Vector3(0, 0, -0.18),
		0.5,
		_material(Palette.MOSS_BRIGHT)
	)
	_add_branch(
		centre + Vector3(0, 0, -0.18),
		centre + Vector3(0, 0, -0.34),
		0.16,
		_material(Palette.IRON),
		0.05
	)


## A cylinder (or cone, with `tip_radius`) running from `from` to `to`.
func _add_branch(
	from: Vector3,
	to: Vector3,
	radius: float,
	material: Material,
	tip_radius: float = -1.0,
	parent: Node3D = self
) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if tip_radius < 0.0 else tip_radius
	mesh.height = from.distance_to(to)
	mesh.radial_segments = 10
	mesh.rings = 1
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = (from + to) * 0.5
	instance.quaternion = Quaternion(Vector3.UP, (to - from).normalized())
	parent.add_child(instance)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	material.next_pass = _rim
	return material
