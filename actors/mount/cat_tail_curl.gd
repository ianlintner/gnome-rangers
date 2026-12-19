class_name CatTailCurl
extends SkeletonModifier3D
## Curls the cat's tail up and back on top of whatever clip is playing, so the tail reads as a
## curved feline tail in side and chase views instead of a rope hanging behind the hind legs.
##
## It adds a fixed bend about each tail bone's own sideways axis (the rig's tail bones all share
## the cat's X axis at rest), so every clip's sway and gallop whip is kept. The bend is
## idempotent: when the animation has not refreshed the bone since the last write, the modifier
## starts from the pose it saved instead of bending the bent pose again.

## First tail bone that bends; tail_01 stays on the rump so the root does not detach.
const FIRST_BENT: int = 2
const LAST_BENT: int = 6
## Bend per bone in degrees; the sum is the total curl from hanging down to curling up.
const BEND_DEGREES: float = 34.0

var _bones: Array[int] = []
var _written: Dictionary = {}
var _base: Dictionary = {}


## Adds the modifier under `skeleton` and returns it, or null when the rig has no tail.
static func attach(skeleton: Skeleton3D) -> CatTailCurl:
	if skeleton.find_bone("tail_%02d" % FIRST_BENT) == -1:
		return null
	var curl := CatTailCurl.new()
	curl.name = "TailCurl"
	skeleton.add_child(curl)
	return curl


func _ready() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null:
		return
	for index: int in range(FIRST_BENT, LAST_BENT + 1):
		var bone: int = skeleton.find_bone("tail_%02d" % index)
		if bone != -1:
			_bones.append(bone)


func _process_modification() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null:
		return
	var bend := Quaternion(Vector3.RIGHT, deg_to_rad(BEND_DEGREES) * influence)
	for bone: int in _bones:
		var current: Quaternion = skeleton.get_bone_pose_rotation(bone)
		var base: Quaternion = current
		if _written.has(bone) and current.is_equal_approx(_written[bone] as Quaternion):
			base = _base[bone] as Quaternion
		var curled: Quaternion = base * bend
		_base[bone] = base
		_written[bone] = curled
		skeleton.set_bone_pose_rotation(bone, curled)
