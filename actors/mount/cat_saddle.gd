class_name CatSaddle
extends RefCounted
## Fit the cat's non-deforming rider socket to the back, behind the shoulder blades.
## In the GLB the socket is at (0, 0.798, 0.02), inside the 0.91 m high withers.
## All dimensions here use model axes (+Z toward the nose). No changes to the rider rig.

const SOCKET_SHIFT := Vector3(0.0, 0.105, -0.155)
# Cross section from the centre to the hem: half-width, height above the socket.
const PROFILE: Array[Vector2] = [
	Vector2(0.0, 0.104),
	Vector2(0.082, 0.096),
	Vector2(0.134, 0.056),
	Vector2(0.151, 0.018),
	Vector2(0.184, -0.014),
	Vector2(0.229, -0.119),
	Vector2(0.235, -0.137),
	Vector2(0.234, -0.155),
	Vector2(0.0, -0.19),
]
const FABRIC: Array[Color] = [
	Palette.LEATHER,
	Palette.LEATHER,
	Palette.LEATHER_DARK,
	Palette.BLANKET_OCHRE,
	Palette.BLANKET_RED,
	Palette.BLANKET_OCHRE,
	Palette.BLANKET_RED,
	Palette.LEATHER_DARK,
]
const SECTIONS: int = 12


static func attach(skeleton: Skeleton3D) -> void:
	var saddle := skeleton.find_bone(CatMount.SADDLE_BONE)
	if saddle < 0 or skeleton.has_node("SaddlePad"):
		return
	var spine := skeleton.get_bone_parent(saddle)
	var shift := skeleton.get_bone_global_rest(spine).basis.inverse() * SOCKET_SHIFT
	skeleton.set_bone_pose_position(saddle, skeleton.get_bone_rest(saddle).origin + shift)
	var anchor := BoneAttachment3D.new()
	anchor.name = "SaddlePad"
	anchor.bone_name = CatMount.SADDLE_BONE
	skeleton.add_child(anchor)
	var pad := MeshInstance3D.new()
	pad.name = "Blanket"
	pad.mesh = _blanket()
	pad.basis = skeleton.get_bone_global_rest(saddle).basis.inverse()
	anchor.add_child(pad)


static func _blanket() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fabric := StandardMaterial3D.new()
	fabric.vertex_color_use_as_albedo = true
	fabric.vertex_color_is_srgb = true
	fabric.roughness = 0.92
	surface.set_material(fabric)
	for side: float in [-1.0, 1.0]:
		for section: int in SECTIONS:
			var start := float(section) / SECTIONS
			var end := float(section + 1) / SECTIONS
			for row: int in FABRIC.size():
				var a := _point(side, start, row)
				var b := _point(side, end, row)
				var c := _point(side, end, row + 1)
				var d := _point(side, start, row + 1)
				surface.set_color(FABRIC[row])
				for vertex: Vector3 in [a, d, c, a, c, b] if side > 0.0 else [a, b, c, a, c, d]:
					surface.add_vertex(vertex)
	surface.generate_normals()
	surface.index()
	return surface.commit()


static func _point(side: float, t: float, row: int) -> Vector3:
	# Taper below the boots in front; raise the cantle slightly at the back. Both ends
	# roll down into the existing barding rather than leaving an open edge above the fur.
	var section := PROFILE[row]
	var width := 1.0 - 0.41 * smoothstep(0.35, 0.88, t)
	var roll := lerpf(0.27, 0.14, t) * pow(absf(2.0 * t - 1.0), 8.0)
	var rise := 0.042 * (1.0 - smoothstep(0.1, 0.4, t))
	return Vector3(side * section.x * width, section.y + rise - roll, lerpf(-0.195, 0.18, t))
