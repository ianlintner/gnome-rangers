class_name CatEarAccents
extends Node3D
## Short tufts continuing the two existing ears. The cat looks slightly to
## one side even at rest, and both ears are skinned to the neck and shoulders
## as well as the head. Mirroring two cones on the head alone drew four ears.

const HEAD_BONE: StringName = &"head"
const ACCENTS_NAME: StringName = &"EarAccents"
const HALF_SPAN := 0.14
const HEIGHT := 0.138
const EXTENSION := 0.019
const SPLAY_DEGREES := 9.0

# Fur-tip landmarks (metres and normalised bind weights from cat_mount.glb).
# No vertex indices or readback of the 47k-vertex mesh during play.
const RIGHT_TIP := Vector3(-0.024885, 1.142256, 0.659128)
const LEFT_TIP := Vector3(0.22472, 1.14144, 0.530664)
const RIGHT_WEIGHTS := {
	&"front_shoulder_r": 0.41, &"neck_01": 0.227, &"head": 0.226, &"neck_02": 0.137
}
const LEFT_WEIGHTS := {&"spine_03": 0.391, &"neck_01": 0.378, &"neck_02": 0.155, &"head": 0.076}

var _rig: Skeleton3D
var _head: int
var _up: Vector3
var _right: Tip
var _left: Tip


class Tip:
	var joints := PackedInt32Array()
	var offsets := PackedVector3Array()
	var weights := PackedFloat32Array()

	func _init(sk: Skeleton3D, landmark: Vector3, influences: Dictionary) -> void:
		for bone: StringName in influences:
			var index := sk.find_bone(bone)
			if index < 0:
				index = sk.find_bone(HEAD_BONE)
			joints.append(index)
			offsets.append(sk.get_bone_global_rest(index).affine_inverse() * landmark)
			weights.append(influences[bone])

	func posed(sk: Skeleton3D) -> Vector3:
		var point := Vector3.ZERO
		for i: int in joints.size():
			point += (sk.get_bone_global_pose(joints[i]) * offsets[i]) * weights[i]
		return point


static func attach(model: Node) -> Array[MeshInstance3D]:
	var ears: Array[MeshInstance3D] = []
	var sk := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null or sk.find_bone(HEAD_BONE) == -1:
		return ears
	var existing := sk.get_node_or_null(^"EarAccents/Frame")
	if existing != null:
		for child: Node in existing.get_children():
			ears.append(child as MeshInstance3D)
		return ears
	var attachment := BoneAttachment3D.new()
	attachment.name = ACCENTS_NAME
	attachment.bone_name = HEAD_BONE
	sk.add_child(attachment)
	var frame := CatEarAccents.new()
	frame.name = "Frame"
	attachment.add_child(frame)
	frame._bind(sk)
	var fur := _fur_material(model)
	var tuft := _tuft_mesh()
	for side: float in [-1.0, 1.0]:
		var ear := MeshInstance3D.new()
		ear.name = "EarL" if side > 0.0 else "EarR"
		ear.mesh = tuft
		ear.material_override = fur
		ear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ear.rotation.z = -side * deg_to_rad(SPLAY_DEGREES)
		ear.position = Vector3.RIGHT * side * HALF_SPAN - ear.basis.y * (HEIGHT * 0.5 - EXTENSION)
		frame.add_child(ear)
		ears.append(ear)
	return ears


func _bind(sk: Skeleton3D) -> void:
	_rig = sk
	_head = sk.find_bone(HEAD_BONE)
	_up = sk.get_bone_global_rest(_head).basis.inverse() * Vector3.UP
	_right = Tip.new(sk, RIGHT_TIP, RIGHT_WEIGHTS)
	_left = Tip.new(sk, LEFT_TIP, LEFT_WEIGHTS)
	sk.skeleton_updated.connect(_fit)
	_fit()


func _fit() -> void:
	var a := _right.posed(_rig)
	var b := _left.posed(_rig)
	var head := _rig.get_bone_global_pose(_head)
	var across := (b - a) / (2.0 * HALF_SPAN)
	var front := across.cross(head.basis * _up).normalized()
	var top := front.cross(across).normalized()
	var pair := Transform3D(Basis(across, top, front), a.lerp(b, 0.5))
	transform = head.affine_inverse() * pair


## A tapered oval with both ends tucked to a point, not a flat cap across
## the fur. The broad part is below the original tip; only a tuft extends it.
static func _tuft_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var radii := [0.0, 0.023, 0.029, 0.023, 0.016, 0.009, 0.0]
	const SIDES := 12
	for row: int in radii.size():
		var t := float(row) / (radii.size() - 1)
		var radius: float = radii[row]
		for j: int in SIDES:
			var angle := TAU * j / SIDES
			var point := Vector3(
				cos(angle) * radius, HEIGHT * (t - 0.5), sin(angle) * radius * 0.59
			)
			tool.add_vertex(point)
			if row == 0:
				continue
			var a := row * SIDES + j
			var b := row * SIDES + (j + 1) % SIDES
			if row > 1:
				for index: int in [a - SIDES, b - SIDES, a]:
					tool.add_index(index)
			if row < radii.size() - 1:
				for index: int in [b - SIDES, b, a]:
					tool.add_index(index)
	tool.generate_normals()
	return tool.commit()


## A private copy of the body's fur material, or null when the model has none.
static func _fur_material(model: Node) -> Material:
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var body := node as MeshInstance3D
		if body.mesh != null and body.mesh.get_surface_count() > 0:
			var source: Material = body.get_active_material(0)
			if source is ShaderMaterial:
				var fur := source.duplicate() as ShaderMaterial
				fur.set_shader_parameter(&"plain_fur", true)
				# Match the charcoal tips in the atlas, without sampling the face or buckles.
				fur.set_shader_parameter(&"tint", Color(0.151, 0.157, 0.17))
				fur.set_shader_parameter(&"rim_strength", 0.31)
				return fur
	return null
