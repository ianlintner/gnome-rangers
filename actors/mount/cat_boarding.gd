class_name CatBoarding
extends RefCounted
## Reserve a climb around a free flank, then check each live step too. The
## cat can move and the saddle follows an animated bone. Only the player
## state controls timing; collision stays disabled until a safe release.

const FLANK_WIDTH: float = 0.62
const VAULT_HEIGHT: float = 0.25
const ARC_SAMPLES: int = 16

var _skeleton: Skeleton3D
var _saddle_bone := -1
var _seat: Vector3
var _path: Array[Vector3] = []
var _visited: Array[Vector3] = []
var _aborting := false


func setup(model: Node3D) -> void:
	_skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	if _skeleton != null:
		_saddle_bone = _skeleton.find_bone(CatMount.SADDLE_BONE)
	if _saddle_bone == -1:
		push_warning("CatMount: no saddle bone; seating the rider at the fallback height")


func seat_transform(cat: CatMount) -> Transform3D:
	var facing := Basis(Vector3.UP, cat.rotation.y)
	var anchor := cat.global_position + Vector3.UP * cat.stats.fallback_seat_height
	if _saddle_bone != -1:
		# Read this tick's bone pose directly, not a deferred attachment update.
		anchor = _skeleton.global_transform * _skeleton.get_bone_global_pose(_saddle_bone).origin
	return Transform3D(facing, anchor + facing * cat.stats.rider_offset)


func begin(cat: CatMount, actor: Player) -> bool:
	var seat := cat.seat_transform().origin
	var start := actor.global_position
	var local := cat.to_local(start)
	var preferred := -1.0 if local.x < 0.0 else 1.0
	var width := maxf(FLANK_WIDTH - absf(local.x) * 0.5, 0.0)
	for flank: float in [preferred, -preferred]:
		var offset := Vector3.UP * VAULT_HEIGHT + cat.global_basis.x * width * flank
		var arc: Array[Vector3] = []
		for index: int in ARC_SAMPLES + 1:
			var t := float(index) / ARC_SAMPLES
			arc.append(start.lerp(seat, smoothstep(0.0, 1.0, t)) + sin(PI * t) * offset)
		if clear_path(cat, actor, arc):
			_seat = seat
			_path = arc
			_visited.assign([start])
			_aborting = false
			return true
	return false


func climb(seat: Transform3D, progress: float) -> Transform3D:
	if progress >= 1.0 or _path.is_empty():
		return seat
	var t := clampf(progress, 0.0, 1.0)
	var scaled := t * ARC_SAMPLES
	var index := mini(int(scaled), ARC_SAMPLES - 1)
	var pose := _path[index].lerp(_path[index + 1], scaled - index)
	pose += (seat.origin - _seat) * smoothstep(0.0, 1.0, t)
	return Transform3D(seat.basis, pose)


## Keep the verified, actually travelled part of the arc. Never use a
## future sample as an escape point if dynamic scenery closes in.
func advance(cat: CatMount, actor: Player, next: Vector3) -> bool:
	if _aborting or not clear_path(cat, actor, [actor.global_position, next]):
		_aborting = true
		return false
	_visited.append(next)
	return true


## A moving obstacle may now cover the rider, not just the next step. Unwind
## to the most recent clear pose on the approach side, or wait, non-solid.
func can_release(cat: CatMount, actor: Player) -> bool:
	var here := actor.global_position
	if clear_path(cat, actor, [here]):
		return true
	if cat.rider_seated:
		return false  # Never recall a travelling mount to the old climb site.
	for i: int in range(_visited.size() - 1, -1, -1):
		if _sweep(cat, actor, [here, _visited[i]], true):
			actor.global_position = _visited[i]
			return true
	return false


## A normal dismount descends from the rider's actual seat. Fail closed if
## blocked on all four sides; a forced knock-off is a separate physics move.
static func landing(cat: CatMount, actor: Player) -> Variant:
	var offset := cat.stats.dismount_offset
	var opposite := Vector3(-offset.x, offset.y, offset.z)
	var back := Vector3.BACK * offset.length()
	for step: Vector3 in [offset, opposite, back, -back]:
		var candidate := cat.to_global(step)
		if clear_path(cat, actor, [actor.global_position, candidate]):
			return candidate
	return null


## Check endpoints as well as continuous segments. cast_motion ignores shapes
## that already overlap the start. The ranger capsule stays upright under yaw.
static func clear_path(cat: CatMount, actor: Player, points: Array[Vector3]) -> bool:
	return _sweep(cat, actor, points, false)


static func _sweep(cat: CatMount, actor: Player, points: Array[Vector3], escaping: bool) -> bool:
	var body := actor.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if body == null or not body.shape is CapsuleShape3D or points.is_empty():
		return false
	var probe := body.shape.duplicate() as CapsuleShape3D
	# Allow floor contact without losing lateral clearance or stepping over lips.
	probe.height = maxf(probe.height - 0.002, probe.radius * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.collision_mask = actor.on_foot_mask()
	query.exclude = [actor.get_rid()]
	var space := cat.get_world_3d().direct_space_state
	var basis := Basis(Vector3.UP, cat.rotation.y)
	for index: int in points.size():
		query.transform = Transform3D(basis, points[index]) * body.transform
		query.motion = Vector3.ZERO
		# Only a rollback may start inside a body. cast_motion still checks
		# other obstacles en route; the destination must always be vacant.
		if (not escaping or index > 0) and not space.intersect_shape(query, 1).is_empty():
			return false
		if index + 1 < points.size():
			query.motion = points[index + 1] - points[index]
			var fractions := space.cast_motion(query)
			if fractions.is_empty() or fractions[0] < 1.0:
				return false
	return true
