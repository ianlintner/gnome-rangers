class_name SeatedPose
extends RefCounted
## Builds the one-key "seated" clip for the rider: hips lowered, thighs forward and
## splayed over the cat's back, shins hanging. It keys only the hips and the four leg
## bones (see [constant BONES]), so the animation tree can blend it over the legs while
## the upper body keeps its own clip and stays free for the bow.
##
## Bone names are the SkeletonProfileHumanoid names the glTF import retargets to. Poses are
## computed from the skeleton's rest pose, so no rig-specific rotations are hard-coded.

const CLIP: StringName = &"seated"
const HIPS: StringName = &"Hips"
const BONES: Array[StringName] = [
	&"Hips", &"LeftUpperLeg", &"LeftLowerLeg", &"RightUpperLeg", &"RightLowerLeg"
]
## How far the hips sink onto the saddle (metres).
const HIPS_DROP: float = 0.08
## Thigh raise from hanging straight down (radians): just under horizontal.
const THIGH_FLEX: float = deg_to_rad(80.0)
## Outward splay of each thigh around the vertical axis (radians).
const THIGH_SPLAY: float = deg_to_rad(20.0)


## Returns the clip for `skeleton`, with track paths relative to `root` (the node the
## AnimationPlayer's root_node points at). Null when the skeleton lacks the leg bones.
static func build(skeleton: Skeleton3D, root: Node) -> Animation:
	for bone: StringName in BONES:
		if skeleton.find_bone(bone) < 0:
			return null
	var prefix: String = str(root.get_path_to(skeleton)) + ":"
	var clip := Animation.new()
	clip.resource_name = CLIP
	clip.length = 1.0
	clip.loop_mode = Animation.LOOP_LINEAR
	var hips: int = skeleton.find_bone(HIPS)
	var hips_position: Vector3 = skeleton.get_bone_rest(hips).origin + Vector3.DOWN * HIPS_DROP
	var track: int = clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(track, NodePath(prefix + HIPS))
	clip.track_insert_key(track, 0.0, hips_position)
	_key_rotation(clip, prefix + HIPS, skeleton.get_bone_rest(hips).basis.get_rotation_quaternion())
	var hips_basis: Basis = skeleton.get_bone_global_rest(hips).basis
	for side: String in ["Left", "Right"]:
		var splay: float = THIGH_SPLAY if side == "Left" else -THIGH_SPLAY
		var upper: int = skeleton.find_bone(StringName(side + "UpperLeg"))
		var lower: int = skeleton.find_bone(StringName(side + "LowerLeg"))
		var flex := Basis(Vector3.UP, splay) * Basis(Vector3.RIGHT, -THIGH_FLEX)
		var upper_global: Basis = flex * skeleton.get_bone_global_rest(upper).basis
		var upper_local: Basis = hips_basis.inverse() * upper_global
		_key_rotation(clip, prefix + side + "UpperLeg", upper_local.get_rotation_quaternion())
		# The shin keeps its rest orientation in the world, so it hangs straight down.
		var lower_local: Basis = upper_global.inverse() * skeleton.get_bone_global_rest(lower).basis
		_key_rotation(clip, prefix + side + "LowerLeg", lower_local.get_rotation_quaternion())
	return clip


static func _key_rotation(clip: Animation, path: String, rotation: Quaternion) -> void:
	var track: int = clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(track, NodePath(path))
	clip.track_insert_key(track, 0.0, rotation)


## Reuse the seated rotations while stepping down, but start from the standing
## hips track. The departing mesh owns the missing translation, not the rig
## or the newly grounded collision body. Return that offset in skeleton space.
static func add_step_down(library: AnimationLibrary, player: AnimationPlayer) -> Vector3:
	var step := library.get_animation(CLIP).duplicate() as Animation
	library.add_animation(&"step_down", step)
	if not player.has_animation(&"idle"):
		return Vector3.ZERO
	var idle := player.get_animation(&"idle")
	for track: int in step.get_track_count():
		if step.track_get_type(track) != Animation.TYPE_POSITION_3D:
			continue
		var idx := idle.find_track(step.track_get_path(track), Animation.TYPE_POSITION_3D)
		if idx < 0 or idle.track_get_key_count(idx) == 0:
			continue
		var start := step.position_track_interpolate(track, 0.0)
		var rest := idle.position_track_interpolate(idx, 0.0)
		step.track_set_key_value(track, 0, rest)
		return start - rest
	return Vector3.ZERO
