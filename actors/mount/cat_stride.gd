class_name CatStride
extends RefCounted
## Correct the imported quadruped cycle after AnimationTree blending and before the rider
## reads the saddle. Never modify the shared GLB, its animations, or gameplay velocity.
## Skeleton space is metres, +Y up, with the model origin on the support plane.

# The authored gallop stacks pitch on four successive vertebrae. The shoulder skin also
# carries part of the head, and the forearms carry the heavy chest fringe. Limit those
# arcs in rest space, retaining the original joint axes, stride phases and tail motion.
const MOTION: Dictionary = {
	"pelvis": 0.35,
	"spine_01": 0.28,
	"spine_02": 0.28,
	"spine_03": 0.28,
	"front_shoulder": 0.3,
	"front_upper": 0.63,
	"front_lower": 0.46,
	"front_paw": 0.6,
	"rear_shin": 0.82,
	"rear_foot": 0.63,
	"rear_paw": 0.76,
}
const SOLE_DEPTH: float = 0.045
const PAD_MARGIN: float = 0.004

var _skeleton: Skeleton3D
var _root: int
var _joints: Dictionary[int, float] = {}
var _pads := PackedVector3Array()
var _bones := PackedInt32Array()
var _weights := PackedFloat32Array()
var _bind_bones := PackedInt32Array()
var _binds: Array[Transform3D] = []
var _poses: Array[Transform3D] = []


func setup(model: Node) -> void:
	_skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	if _skeleton == null:
		return
	_root = _skeleton.find_bone("root")
	var body := _skeleton.get_node_or_null("Cat") as MeshInstance3D
	if _root < 0 or body == null or body.skin == null:
		return
	for i: int in _skeleton.get_bone_count():
		var name := String(_skeleton.get_bone_name(i)).trim_suffix("_l").trim_suffix("_r")
		if MOTION.has(name):
			_joints[i] = MOTION[name]
	_bind_pads(body)


func apply(locomotion: bool) -> void:
	if _pads.is_empty():
		return
	if locomotion:
		for bone: int in _joints:
			var rest := _skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
			var animated := _skeleton.get_bone_pose_rotation(bone)
			_skeleton.set_bone_pose_rotation(bone, rest.slerp(animated, _joints[bone]))
	# Correct the root only when a pad would penetrate. Preserve airborne frames, including
	# the pounce, and never pull a planted foot down by the amount a different leg lifts.
	var lowest := _lowest_pad()
	if lowest < PAD_MARGIN:
		var root := _skeleton.get_bone_pose_position(_root)
		root.y += PAD_MARGIN - lowest
		_skeleton.set_bone_pose_position(_root, root)


# Cache a small support polygon per paw once, not the whole mesh. The pads are split
# across multiple bones: sampling a paw joint alone misses toes and heel by centimetres.
func _bind_pads(body: MeshInstance3D) -> void:
	var mesh := body.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = mesh[Mesh.ARRAY_WEIGHTS]
	var samples: Dictionary[Vector2i, int] = {}
	for i: int in points.size():
		var point := points[i]
		if point.y > SOLE_DEPTH or point.z < -0.55:
			continue
		var cell := Vector2i(floori(point.x / 0.045), floori(point.z / 0.045))
		if not samples.has(cell) or point.y < points[samples[cell]].y:
			samples[cell] = i
	var slots: Dictionary[int, int] = {}
	for i: int in samples.values():
		_pads.append(points[i])
		for influence: int in 4:
			var index := i * 4 + influence
			var bind := indices[index]
			if not slots.has(bind):
				var bone := _skeleton.find_bone(body.skin.get_bind_name(bind))
				slots[bind] = _binds.size()
				_bind_bones.append(bone)
				_binds.append(body.skin.get_bind_pose(bind))
			_bones.append(slots[bind])
			_weights.append(weights[index])
	_poses.resize(_binds.size())


func _lowest_pad() -> float:
	for i: int in _binds.size():
		_poses[i] = _skeleton.get_bone_global_pose(_bind_bones[i]) * _binds[i]
	var low: float = INF
	for i: int in _pads.size():
		var height: float = 0.0
		for influence: int in 4:
			var index := i * 4 + influence
			height += _weights[index] * (_poses[_bones[index]] * _pads[i]).y
		low = minf(low, height)
	return low
