class_name CatBoarding
extends RefCounted
## The player's states own timing and the seated animation. Move the rider through the
## open flank instead of interpolating through the cat's head, or landing through a wall.

const WORLD_MASK: int = 1 << 0
const FLOOR_CLEARANCE: float = 0.035
const FLANK_WIDTH: float = 0.62
const VAULT_HEIGHT: float = 0.25

var _start: Transform3D
var _flank: float


func begin(cat: CatMount, actor: Player) -> void:
	_start = actor.global_transform
	var local := cat.to_local(_start.origin)
	_flank = -1.0 if local.x < 0.0 else 1.0
	if not _clear(cat, actor, Vector3.RIGHT * _flank * FLANK_WIDTH):
		_flank = -_flank


func climb(cat: CatMount, seat: Transform3D, progress: float) -> Transform3D:
	if progress >= 1.0:
		return seat
	var weight := smoothstep(0.0, 1.0, progress)
	var pose := _start.interpolate_with(seat, weight)
	var arc := sin(PI * weight)
	# Coming from the front or rear needs a wider arc than starting beside the saddle.
	var width := maxf(FLANK_WIDTH - absf(cat.to_local(_start.origin).x) * 0.5, 0.0)
	pose.origin += arc * (Vector3.UP * VAULT_HEIGHT + cat.global_basis.x * width * _flank)
	return pose


static func landing(cat: CatMount, actor: Player) -> Vector3:
	var offset := cat.stats.dismount_offset
	var opposite := Vector3(-offset.x, offset.y, offset.z)
	var back := Vector3.BACK * offset.length()
	for step: Vector3 in [offset, opposite, back, -back]:
		if _clear(cat, actor, step):
			return cat.to_global(step)
	# No clear exit. Return control over the cat's own footprint rather than through scenery.
	return cat.global_position


static func _clear(cat: CatMount, actor: Player, step: Vector3) -> bool:
	var capsule := actor.get_node("CollisionShape3D") as CollisionShape3D
	var cast := PhysicsShapeQueryParameters3D.new()
	cast.shape = capsule.shape
	cast.collision_mask = WORLD_MASK
	cast.transform = cat.global_transform * capsule.transform
	cast.transform.origin.y += FLOOR_CLEARANCE
	cast.motion = cat.global_basis * step
	var space := cat.get_world_3d().direct_space_state
	return space.cast_motion(cast)[0] >= 1.0
