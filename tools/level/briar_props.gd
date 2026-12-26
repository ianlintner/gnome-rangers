class_name BriarProps
extends RefCounted
## Deterministic prop placement for Briar Hollow: standing-stone ring, root walls, hollow banks.

const SEED: int = 9137
const PATH_MARGIN: float = 1.0
## Metres from the path centreline to the middle of the root banks that frame the hollow.
const BANK_OFFSET: float = 11.0
const BANK_SPACING: float = 9.0

var _factory: PropFactory
var _rng := RandomNumberGenerator.new()
var _placed: Array[Vector3] = []  # x, z, footprint radius
var _owner_root: Node = null


func _init(factory: PropFactory) -> void:
	_factory = factory
	_rng.seed = SEED


func populate(parent: Node3D, owner_root: Node) -> void:
	_owner_root = owner_root
	_place_stone_ring(_group(parent, "StoneRing"))
	_place_arena_walls(_group(parent, "ArenaFrame"))
	_place_banks(_group(parent, "HollowBanks"))
	_place_scatter(_group(parent, "PathProps"))


func _group(parent: Node3D, group_name: String) -> Node3D:
	var group := Node3D.new()
	group.name = group_name
	parent.add_child(group)
	group.owner = _owner_root
	return group


func _add(
	group: Node3D,
	prop: String,
	position: Vector3,
	yaw: float,
	collision: PropFactory.Collision,
	scale_multiplier: float = 1.0,
	sink: float = 0.0,
) -> void:
	var node_name: String = "%s_%d" % [prop, group.get_child_count()]
	var body: StaticBody3D = _factory.make_body(
		prop, node_name, position, yaw, collision, scale_multiplier, sink
	)
	group.add_child(body)
	body.owner = _owner_root
	for child: Node in body.get_children():
		child.owner = _owner_root
	_placed.append(
		Vector3(position.x, position.z, _factory.footprint_radius(prop, scale_multiplier))
	)


## Tall mossy stones circling the arena outside the clear inner disc, wide lanes between them.
func _place_stone_ring(group: Node3D) -> void:
	for i: int in range(BriarLayout.STONE_COUNT):
		var theta: float = (float(i) + 0.5) / float(BriarLayout.STONE_COUNT) * TAU
		var at: Vector3 = _on_ring(theta, BriarLayout.STONE_RING_RADIUS)
		_add(group, "rock_mossy", at, theta, PropFactory.Collision.CONVEX, 2.3, 0.3)


func _place_arena_walls(group: Node3D) -> void:
	var count: int = BriarLayout.TRUNK_RING_COUNT
	var arch_clear: float = (BriarLayout.GATE_HALF_WIDTH + 7.0) / BriarLayout.WALL_RADIUS
	var trunk_clear: float = (BriarLayout.GATE_HALF_WIDTH + 8.0) / BriarLayout.TRUNK_RING_RADIUS
	for i: int in range(count):
		var theta: float = (float(i) + 0.5) / float(count) * TAU
		if absf(wrapf(theta, -PI, PI)) > trunk_clear:
			var variant: String = "trunk_giant_a" if i % 2 == 0 else "trunk_giant_b"
			var at: Vector3 = _on_ring(theta, BriarLayout.TRUNK_RING_RADIUS)
			_add(group, variant, at, theta + PI, PropFactory.Collision.CYLINDER, 0.9, 0.4)
		var mid: float = theta + PI / float(count)
		if absf(wrapf(mid, -PI, PI)) > arch_clear:
			var wall: Vector3 = _on_ring(mid, BriarLayout.WALL_RADIUS)
			_add(group, "root_arch", wall, mid + PI / 2.0, PropFactory.Collision.TRIMESH, 1.5, 0.2)
	for side: float in [-1.0, 1.0]:
		var flank: Vector3 = BriarLayout.GATE_POS + Vector3(side * 13.0, 0.0, 1.0)
		var variant: String = "trunk_giant_a" if side < 0.0 else "trunk_giant_b"
		_add(group, variant, flank, 0.0, PropFactory.Collision.CYLINDER, 1.1, 0.4)


func _on_ring(theta: float, radius: float) -> Vector3:
	return BriarLayout.ARENA_CENTER + Vector3(sin(theta), 0.0, cos(theta)) * radius


## Dense root walls along both sides of the approach, with a trunk behind every third one.
func _place_banks(group: Node3D) -> void:
	var index: int = 0
	for i: int in range(BriarLayout.PATH_XZ.size() - 1):
		var from: Vector2 = BriarLayout.PATH_XZ[i]
		var to: Vector2 = BriarLayout.PATH_XZ[i + 1]
		var along: Vector2 = (to - from).normalized()
		var steps: int = maxi(int(from.distance_to(to) / BANK_SPACING), 1)
		for step: int in range(steps):
			var centre: Vector2 = from.lerp(to, (float(step) + 0.5) / float(steps))
			for side: float in [-1.0, 1.0]:
				index += 1
				var normal: Vector2 = along.orthogonal() * side
				var spot: Vector2 = centre + normal * (BANK_OFFSET + _rng.randf_range(-1.0, 1.5))
				var factor: float = snappedf(_rng.randf_range(0.8, 1.1), 0.1)
				var yaw: float = atan2(-along.y, along.x)
				if not _blocked(spot, _factory.footprint_radius("root_arch", factor) * 0.7):
					var at := Vector3(spot.x, 0.0, spot.y)
					_add(group, "root_arch", at, yaw, PropFactory.Collision.TRIMESH, factor, 0.3)
				if index % 3 != 0:
					continue
				var back: Vector2 = centre + normal * (BANK_OFFSET + 9.0)
				var variant: String = "trunk_giant_a" if _rng.randf() < 0.5 else "trunk_giant_b"
				if not _blocked(back, _factory.footprint_radius(variant, 0.9) * 0.7):
					var trunk_at := Vector3(back.x, 0.0, back.y)
					_add(group, variant, trunk_at, yaw, PropFactory.Collision.CYLINDER, 0.9, 0.4)


func _place_scatter(group: Node3D) -> void:
	var plans: Array = [
		["fallen_log", 10, 0.7, 1.2, PropFactory.Collision.CONVEX],
		["rock_mossy", 30, 0.6, 1.8, PropFactory.Collision.CONVEX],
	]
	var box: Rect2 = BriarLayout.GROUND_RECT.grow(-4.0)
	for plan: Array in plans:
		var placed: int = 0
		var attempts: int = 0
		while placed < int(plan[1]) and attempts < 3000:
			attempts += 1
			var spot := Vector2(
				_rng.randf_range(box.position.x, box.end.x),
				_rng.randf_range(BriarLayout.GATE_POS.z + 8.0, box.end.y)
			)
			var factor: float = snappedf(_rng.randf_range(float(plan[2]), float(plan[3])), 0.1)
			if _blocked(spot, _factory.footprint_radius(plan[0], factor)):
				continue
			var at := Vector3(spot.x, 0.0, spot.y)
			var collision: PropFactory.Collision = plan[4]
			_add(group, plan[0], at, _rng.randf_range(0.0, TAU), collision, factor, 0.1)
			placed += 1


## True when a footprint would block the corridor, glade, arena, a camp or another prop.
func _blocked(spot: Vector2, radius: float) -> bool:
	if BriarLayout.distance_to_path(spot) < BriarLayout.PATH_HALF_WIDTH + radius + PATH_MARGIN:
		return true
	if BriarLayout.in_glade(spot) or BriarLayout.in_arena(spot, 14.0 + radius):
		return true
	for camp: Vector3 in [BriarLayout.CHECKPOINT_POS, BriarLayout.FORWARD_CHECKPOINT_POS]:
		if spot.distance_to(Vector2(camp.x, camp.z)) < 6.0 + radius:
			return true
	for other: Vector3 in _placed:
		if spot.distance_to(Vector2(other.x, other.y)) < (radius + other.z) * 0.6:
			return true
	return false
