class_name CatEarAccents
extends RefCounted
## Two procedural, outward-splayed ear blades riding the cat's `head` bone, so the black mount
## reads as a cat from behind (where the rider's body hides the head) and at distance (where
## the model's own small ears merge into the skull).
##
## No imported art: each blade is a tapered, inset cone. It reuses a duplicate of the cat's own fur
## material (the matte-black shader and its grazing rim from the import step), so the colour and
## edge light match the body exactly and the shared GLB resources are never edited.

const HEAD_BONE: StringName = &"head"
const ACCENTS_NAME: StringName = &"EarAccents"
## Offset of an ear's base from the head bone (m), in the cat's rest axes: sideways, up, forward.
const BASE_OFFSET: Vector3 = Vector3(0.115, 0.19, -0.015)
const HEIGHT: float = 0.255
const RADIUS: float = 0.116
## The blade is a cone squashed front to back so it reads as a flat triangular ear.
const THICKNESS: float = 0.68
const SPLAY_DEGREES: float = 21.0
const RADIAL_SEGMENTS: int = 8


## Adds the ears under `model`'s skeleton and returns them (empty without a skeleton or head
## bone). Safe to call once per model; a second call returns the existing ears.
static func attach(model: Node) -> Array[MeshInstance3D]:
	var ears: Array[MeshInstance3D] = []
	var skeleton := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton == null or skeleton.find_bone(HEAD_BONE) == -1:
		return ears
	var existing: Node = skeleton.get_node_or_null(NodePath(ACCENTS_NAME))
	if existing != null:
		for child: Node in existing.get_child(0).get_children():
			ears.append(child as MeshInstance3D)
		return ears
	var head: int = skeleton.find_bone(HEAD_BONE)
	var attachment := BoneAttachment3D.new()
	attachment.name = ACCENTS_NAME
	attachment.bone_name = HEAD_BONE
	skeleton.add_child(attachment)
	# Undo the head bone's rest rotation so the frame follows the head but is axis-aligned
	# with the cat at rest; the offsets above are then plain model-space metres.
	var frame := Node3D.new()
	frame.name = "Frame"
	frame.transform = Transform3D(skeleton.get_bone_global_rest(head).basis.inverse(), Vector3.ZERO)
	attachment.add_child(frame)
	var fur: Material = _fur_material(model)
	for side: float in [-1.0, 1.0]:
		var ear := MeshInstance3D.new()
		ear.name = "Ear%s" % ("L" if side > 0.0 else "R")
		ear.mesh = _blade_mesh()
		ear.material_override = fur
		ear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ear.scale = Vector3(1.0, 1.0, THICKNESS)
		ear.rotation.z = -side * deg_to_rad(SPLAY_DEGREES)
		var base: Vector3 = Vector3(BASE_OFFSET.x * side, BASE_OFFSET.y, BASE_OFFSET.z)
		ear.position = base + ear.basis * Vector3(0.0, HEIGHT * 0.5, 0.0)
		frame.add_child(ear)
		ears.append(ear)
	return ears


static func _blade_mesh() -> CylinderMesh:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = RADIUS
	cone.height = HEIGHT
	cone.radial_segments = RADIAL_SEGMENTS
	cone.rings = 1
	return cone


## A private copy of the body's fur material, or null when the model has none.
static func _fur_material(model: Node) -> Material:
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var body := node as MeshInstance3D
		if body.mesh != null and body.mesh.get_surface_count() > 0:
			var source: Material = body.get_active_material(0)
			if source is ShaderMaterial:
				var fur := source.duplicate() as ShaderMaterial
				fur.set_shader_parameter(&"plain_fur", true)
				return fur
	return null
