class_name RangerGear
extends Node3D
## Visual only. Follow the final skinned palms (the GLB's hand pivots are wrists).
## Sword orientation is keyed alongside the swing, independently of the hitbox.

var sword := Node3D.new()
var bow := Node3D.new()
var _strings: Array[MeshInstance3D] = []
var _tips: Array[Vector3] = []
var _rig: Skeleton3D
var _drawing: bool = false


func setup(rig: Skeleton3D) -> void:
	_rig = rig
	name = &"RangerGear"
	sword.name = &"Sword"
	bow.name = &"Bow"
	add_child(sword)
	add_child(bow)
	show_for(&"")
	# The local +Z axis runs down a faceted, tapered blade.
	_rod(sword, Vector3(0, 0, -0.11), Vector3(0, 0, 0.09), 0.024, Palette.LEATHER)
	_rod(sword, Vector3(-0.12, 0, 0.09), Vector3(0.12, 0, 0.09), 0.023, Palette.BLANKET_OCHRE)
	_rod(sword, Vector3(0, 0, 0.09), Vector3(0, 0, 0.64), 0.045, Palette.RIM_LIGHT, 0.032)
	_rod(sword, Vector3(0, 0, 0.64), Vector3(0, 0, 0.77), 0.032, Palette.RIM_LIGHT, 0.0)
	for sign_y: float in [-1.0, 1.0]:
		var bend := Vector3(0, sign_y * 0.23, -0.03)
		var tip := Vector3(0, sign_y * 0.40, -0.16)
		_rod(bow, Vector3.ZERO, bend, 0.021, Palette.LEATHER)
		_rod(bow, bend, tip, 0.019, Palette.BLANKET_OCHRE, 0.009)
		_tips.append(tip)
		_strings.append(_rod(bow, Vector3.ZERO, Vector3.UP, 0.004, Palette.RIM_LIGHT))


func show_for(state: StringName, mounted: bool = false) -> void:
	if state == &"HeavyCharge" and not sword.visible:
		sword.quaternion = RangerMotion.blade_rotation(RangerMotion.GUARD)
	sword.visible = state == &"HeavyCharge" or state in RangerMotion.CUTS
	_drawing = state == &"BowDraw"
	bow.visible = _drawing or state in [&"BowAim", &"BowRelease"]
	if bow.visible:
		# Cant the lower limb out past the rider's knee and the cat's ears.
		bow.rotation.z = deg_to_rad(-42) if mounted else 0.0
	follow_hands()


func _palm(side: String) -> Vector3:
	var wrist := _rig.get_bone_global_pose(_rig.find_bone(side + "Hand"))
	var fingers := _rig.get_bone_global_pose(_rig.find_bone("mixamorig_" + side + "HandMiddle4"))
	return wrist.origin.lerp(fingers.origin, 0.48)


func follow_hands() -> void:
	if sword.visible:
		sword.position = _palm("Right")
	if bow.visible:
		bow.position = _palm("Left")
		var nock := Vector3(0, 0, -0.16)
		if _drawing:
			var pull := bow.basis.inverse() * (_palm("Right") - bow.position)
			if pull.z < nock.z:
				nock = pull
		for i: int in _strings.size():
			_place(_strings[i], _tips[i], nock)


func _rod(
	parent: Node3D, a: Vector3, b: Vector3, radius: float, tint: Color, end_radius: float = -1
) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.radial_segments = 6
	shape.rings = 0
	shape.height = 1.0
	shape.bottom_radius = radius
	shape.top_radius = radius if end_radius < 0 else end_radius
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 0.42
	var part := MeshInstance3D.new()
	part.mesh = shape
	# Per-instance, not an imported surface shared by the figure-ground pass.
	part.material_override = material
	parent.add_child(part)
	_place(part, a, b)
	return part


func _place(part: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	part.position = (a + b) * 0.5
	part.basis = Basis(Quaternion(Vector3.UP, a.direction_to(b)))
	part.scale = Vector3(1, a.distance_to(b), 1)
