class_name BriarLayout
extends RefCounted
## Shared layout constants for Briar Hollow (metres, gnome scale, -Z is "forward").
##
## The level builder (`tools/level/build_briar_hollow.gd`), the level script, the foliage and the
## tests all read these numbers. Same static queries as [RootfallLayout].

const CHECKPOINT_POS := Vector3(0.0, 0.0, 0.0)
const PLAYER_START_POS := Vector3(0.0, 0.0, 3.0)
## Second ring on the path edge: a Skarn retry starts about 45 m from the gate.
const FORWARD_CHECKPOINT_POS := Vector3(-15.0, 0.0, -125.0)
const MOUNT_START_POS := Vector3(5.9, 0.0, -13.0)

## Centreline of the winding approach, camp to fog gate (x, z). About 190 m.
const PATH_XZ: Array[Vector2] = [
	Vector2(0.0, 0.0),
	Vector2(10.0, -22.0),
	Vector2(18.0, -44.0),
	Vector2(12.0, -64.0),
	Vector2(0.0, -80.0),
	Vector2(-14.0, -98.0),
	Vector2(-18.0, -114.0),
	Vector2(-10.0, -130.0),
	Vector2(0.0, -150.0),
	Vector2(0.0, -170.0),
]
const PATH_HALF_WIDTH: float = 4.5
## The one open vanguard glade.
const GLADE_INDICES: Array[int] = [4]
const GLADE_RADIUS: float = 13.0

const GATE_POS := Vector3(0.0, 0.0, -170.0)
const GATE_HALF_WIDTH: float = 6.5

## Hunting arena: a 44 m circle. No prop reaches inside ARENA_CLEAR_RADIUS.
const ARENA_CENTER := Vector3(0.0, 0.0, -196.0)
const ARENA_RADIUS: float = 22.0
const ARENA_CLEAR_RADIUS: float = 16.0
const STONE_RING_RADIUS: float = 20.5
const STONE_COUNT: int = 8
## The solid wall sits just inside the gate so nothing slips out beside the seals.
const WALL_RADIUS: float = 25.6
const TRUNK_RING_RADIUS: float = 31.0
const TRUNK_RING_COUNT: int = 16

const GROUND_RECT := Rect2(-70.0, -260.0, 140.0, 300.0)


static func path_point(index: int) -> Vector3:
	return Vector3(PATH_XZ[index].x, 0.0, PATH_XZ[index].y)


static func distance_to_path(point: Vector2) -> float:
	var best: float = INF
	for i: int in range(PATH_XZ.size() - 1):
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(
			point, PATH_XZ[i], PATH_XZ[i + 1]
		)
		best = minf(best, point.distance_to(closest))
	return best


static func in_arena(point: Vector2, margin: float = 0.0) -> bool:
	var centre := Vector2(ARENA_CENTER.x, ARENA_CENTER.z)
	return point.distance_to(centre) <= ARENA_RADIUS + margin


static func in_glade(point: Vector2) -> bool:
	for index: int in GLADE_INDICES:
		if point.distance_to(PATH_XZ[index]) <= GLADE_RADIUS:
			return true
	return false


static func path_length() -> float:
	var total: float = 0.0
	for i: int in range(PATH_XZ.size() - 1):
		total += PATH_XZ[i].distance_to(PATH_XZ[i + 1])
	return total
