class_name RootfallCanopy
extends RefCounted
## Upper forest layer of Rootfall Hollow: hidden shadow slabs plus visible crown silhouettes.
##
## `add_to` builds the `CanopyOccluders` MultiMesh, which only casts shadows (it is never seen)
## and leaves holes where the sun beams land. `add_crowns` caps the flat tops of the giant
## trunks with a small seeded vocabulary of original low-poly shapes so the skyline reads as
## broken limbs and leaf masses instead of rows of sawn-off pillars. The crowns are instanced in
## three bounded MultiMeshes (four draw batches in total), cast no shadow, and have no collision
## or navigation footprint, so the sun beams and the ground are unchanged.

## What a trunk top is capped with.
enum Kind { SNAG, LIMBED, CROWN }

## Direction the sun's light travels (shared with the builder's DirectionalLight3D).
const SUN_DIRECTION := Vector3(-0.12, -0.95, 0.25)

const CROWN_SEED: int = 4417
## Hard cap on crown instances across all kinds (the level places ~45 giant trunks).
const MAX_CROWNS: int = 64
## Shape seeds, one mesh per kind (the mesh is shared by every instance of that kind).
const MESH_SEEDS: Dictionary = {Kind.SNAG: 201, Kind.LIMBED: 202, Kind.CROWN: 203}
## Credited materials already shipped with the level: the giant-trunk bark and the leaf litter.
const BARK_TEXTURE: String = "res://assets/props/trunk_giant_a/trunk_giant_a_0.jpg"
const LEAF_TEXTURE: String = "res://assets/textures/leaves_forest_ground/%s_Diffuse.jpg"
## Node names of the three crown MultiMeshes, indexed by [enum Kind].
const KIND_NAMES: Array[String] = ["CrownSnags", "CrownLimbed", "CrownMasses"]
## Crowns within this distance of the route, the glades or the arena favour full crowns.
const FEATURE_RANGE: float = 55.0
## Metres the hub sinks into the trunk so no seam of flat top shows through.
const HUB_SINK: float = 1.4


## Adds the `CanopyOccluders` MultiMesh under `level` (direction maths: SUN_DIRECTION).
static func add_to(level: Node3D) -> void:
	var direction: Vector3 = SUN_DIRECTION.normalized()
	var travel: float = RootfallLayout.CANOPY_HEIGHT / -direction.y
	var shift := Vector2(direction.x, direction.z) * travel
	var targets: Array[Vector2] = [
		Vector2(0.0, -2.0),
		Vector2(0.0, -305.0),
		Vector2(-9.0, -297.0),
		Vector2(9.0, -312.0),
	]
	for index: int in RootfallLayout.GLADE_INDICES:
		targets.append(RootfallLayout.PATH_XZ[index])
	targets.append(RootfallLayout.PATH_XZ[4] + Vector2(8.0, 0.0))
	targets.append(RootfallLayout.PATH_XZ[8] + Vector2(-6.0, 4.0))
	var holes: Array[Vector2] = []
	for target: Vector2 in targets:
		holes.append(target - shift)
	var cell: float = RootfallLayout.CANOPY_CELL
	var rect: Rect2 = RootfallLayout.GROUND_RECT.grow(60.0)
	var transforms: Array[Transform3D] = []
	var x: float = rect.position.x
	while x < rect.end.x:
		var z: float = rect.position.y
		while z < rect.end.y:
			var centre := Vector2(x + cell * 0.5, z + cell * 0.5)
			if not _in_hole(centre, holes, cell * 0.62):
				transforms.append(
					Transform3D(
						Basis.IDENTITY, Vector3(centre.x, RootfallLayout.CANOPY_HEIGHT, centre.y)
					)
				)
			z += cell
		x += cell
	var slab := BoxMesh.new()
	slab.size = Vector3(cell, 2.5, cell)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = slab
	multimesh.instance_count = transforms.size()
	for index: int in range(transforms.size()):
		multimesh.set_instance_transform(index, transforms[index])
	var canopy := MultiMeshInstance3D.new()
	canopy.name = "CanopyOccluders"
	canopy.multimesh = multimesh
	canopy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	level.add_child(canopy)
	canopy.owner = level


static func _in_hole(centre: Vector2, holes: Array[Vector2], radius: float) -> bool:
	for hole: Vector2 in holes:
		if centre.distance_to(hole) < radius * 1.5:
			return true
	return false


# --- Visible crowns -----------------------------------------------------------------------


## Plans the crowns for the giant-trunk tops `tops` (x, top height, z, radius) and returns one
## entry per crown: `{"kind": Kind, "transform": Transform3D}`. Pure and seeded: the same tops
## always give the same plan, and the count never exceeds MAX_CROWNS.
static func plan_crowns(tops: Array[Vector4]) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = CROWN_SEED
	var plan: Array[Dictionary] = []
	var run_kind: int = -1
	for top: Vector4 in tops:
		if plan.size() >= MAX_CROWNS:
			break
		var featured: bool = _near_feature(Vector2(top.x, top.z))
		# Neighbouring trunks often share a kind so the skyline reads in groups, not a pattern.
		var kind: int = run_kind
		if kind < 0 or rng.randf() < 0.45:
			kind = _pick_kind(rng, featured)
		run_kind = kind
		var size: float = clampf(top.w * rng.randf_range(0.6, 0.85), 2.2, 5.0)
		if kind == Kind.CROWN:
			size *= rng.randf_range(0.85, 1.05)
		var lean: float = deg_to_rad(rng.randf_range(0.0, 11.0))
		var lean_axis := Vector3(cos(rng.randf() * TAU), 0.0, sin(rng.randf() * TAU)).normalized()
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(lean_axis, lean)
		basis = basis.scaled(Vector3(size, size * rng.randf_range(0.85, 1.2), size))
		plan.append({"kind": kind, "transform": Transform3D(basis, Vector3(top.x, top.y, top.z))})
	return plan


## Adds the `CanopyCrowns` node under `level`. It stores only the plan: the headless builder
## cannot save MultiMesh instance data, so the node instances the meshes when the level loads.
static func add_crowns(level: Node3D, tops: Array[Vector4]) -> void:
	var group := RootfallCrowns.new()
	group.name = "CanopyCrowns"
	var kinds := PackedInt32Array()
	var transforms: Array[Transform3D] = []
	for entry: Dictionary in plan_crowns(tops):
		kinds.append(int(entry["kind"]))
		transforms.append(entry["transform"] as Transform3D)
	group.crown_kinds = kinds
	group.crown_transforms = transforms
	level.add_child(group)
	group.owner = level


## Builds the shared mesh for one crown kind (design radius 1 m, hub sunk below y = 0). The bark
## surface comes first (not for CROWN) and the leaf surface last (not for SNAG), so the kinds
## cost one, two and one batches.
static func build_mesh(kind: int, bark: Material = null, leaf: Material = null) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(MESH_SEEDS[kind])
	var mesh := ArrayMesh.new()
	var wood := SurfaceTool.new()
	var leaves := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		Kind.SNAG:
			_hub(wood, 1.0)
			_limbs(wood, rng, 5, 2.4, 4.2, -0.2, 0.9, true)
		Kind.LIMBED:
			_hub(wood, 1.0)
			for tip: Vector3 in _limbs(wood, rng, 6, 2.2, 3.6, 0.0, 0.8, false):
				_blob(leaves, rng, tip + Vector3(0.0, 0.5, 0.0), rng.randf_range(1.1, 1.7))
		Kind.CROWN:
			_blob(leaves, rng, Vector3(0.0, 1.2, 0.0), 2.8)
			for i: int in range(6):
				var angle: float = float(i) / 6.0 * TAU + rng.randf_range(-0.3, 0.3)
				var reach: float = rng.randf_range(1.8, 2.8)
				_blob(
					leaves,
					rng,
					Vector3(cos(angle) * reach, rng.randf_range(0.2, 2.4), sin(angle) * reach),
					rng.randf_range(1.4, 2.0)
				)
			_blob(leaves, rng, Vector3(0.5, 2.7, -0.3), 1.8)
	if kind != Kind.CROWN:
		wood.generate_normals()
		wood.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, bark)
	if kind != Kind.SNAG:
		leaves.generate_normals()
		leaves.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, leaf)
	return mesh


## Stubby flared hub that caps the flat trunk top (sunk HUB_SINK below y = 0).
static func _hub(st: SurfaceTool, radius: float) -> void:
	var sides: int = 7
	var rings: Array[Vector2] = [
		Vector2(-HUB_SINK, radius * 0.9),
		Vector2(0.0, radius * 0.8),
		Vector2(0.9, radius * 0.4),
		Vector2(1.8, 0.0),
	]
	for r: int in range(rings.size() - 1):
		var lower: Vector2 = rings[r]
		var upper: Vector2 = rings[r + 1]
		for s: int in range(sides):
			var a0: float = float(s) / float(sides) * TAU
			var a1: float = float(s + 1) / float(sides) * TAU
			var p00 := Vector3(cos(a0) * lower.y, lower.x, sin(a0) * lower.y)
			var p01 := Vector3(cos(a1) * lower.y, lower.x, sin(a1) * lower.y)
			var p10 := Vector3(cos(a0) * upper.y, upper.x, sin(a0) * upper.y)
			var p11 := Vector3(cos(a1) * upper.y, upper.x, sin(a1) * upper.y)
			_tri(st, p00, p10, p01)
			if upper.y > 0.0:
				_tri(st, p01, p10, p11)


## Radiating, forking limbs; returns the tips (for leaf clusters).
static func _limbs(
	st: SurfaceTool,
	rng: RandomNumberGenerator,
	count: int,
	min_length: float,
	max_length: float,
	min_elevation: float,
	max_elevation: float,
	broken: bool,
) -> Array[Vector3]:
	var tips: Array[Vector3] = []
	for i: int in range(count):
		var yaw: float = float(i) / float(count) * TAU + rng.randf_range(-0.35, 0.35)
		var elevation: float = rng.randf_range(min_elevation, max_elevation)
		var dir := Vector3(cos(yaw) * cos(elevation), sin(elevation), sin(yaw) * cos(elevation))
		var length: float = rng.randf_range(min_length, max_length)
		var start := Vector3(cos(yaw), 0.5, sin(yaw)) * 0.4
		var tip: Vector3 = _limb(st, start, dir, length, 0.5, 0.2)
		var fork_at: Vector3 = start + dir * length * rng.randf_range(0.5, 0.7)
		for side: float in [-1.0, 1.0]:
			if broken and rng.randf() < 0.4:
				continue
			var turned: Vector3 = dir.rotated(Vector3.UP, side * rng.randf_range(0.5, 0.9))
			turned = (turned + Vector3.UP * rng.randf_range(0.1, 0.5)).normalized()
			tips.append(_limb(st, fork_at, turned, length * rng.randf_range(0.4, 0.6), 0.25, 0.09))
		if not broken:
			tips.append(tip)
	return tips


## One tapered five-sided limb; returns its tip.
static func _limb(
	st: SurfaceTool,
	from: Vector3,
	dir: Vector3,
	length: float,
	radius_start: float,
	radius_end: float,
) -> Vector3:
	var side_axis: Vector3 = dir.cross(Vector3.UP)
	if side_axis.length() < 0.01:
		side_axis = Vector3.RIGHT
	side_axis = side_axis.normalized()
	var up_axis: Vector3 = side_axis.cross(dir).normalized()
	var tip: Vector3 = from + dir * length
	var sides: int = 5
	for s: int in range(sides):
		var a0: float = float(s) / float(sides) * TAU
		var a1: float = float(s + 1) / float(sides) * TAU
		var o0: Vector3 = side_axis * cos(a0) + up_axis * sin(a0)
		var o1: Vector3 = side_axis * cos(a1) + up_axis * sin(a1)
		var b0: Vector3 = from + o0 * radius_start
		var b1: Vector3 = from + o1 * radius_start
		var t0: Vector3 = tip + o0 * radius_end
		var t1: Vector3 = tip + o1 * radius_end
		_tri(st, b0, t0, b1)
		_tri(st, b1, t0, t1)
		_tri(st, tip, t1, t0)
	return tip


## Lumpy low-poly leaf mass (a jittered once-subdivided icosahedron, flattened a little).
static func _blob(
	st: SurfaceTool, rng: RandomNumberGenerator, centre: Vector3, radius: float
) -> void:
	var t: float = (1.0 + sqrt(5.0)) * 0.5
	var verts: Array[Vector3] = [
		Vector3(-1, t, 0),
		Vector3(1, t, 0),
		Vector3(-1, -t, 0),
		Vector3(1, -t, 0),
		Vector3(0, -1, t),
		Vector3(0, 1, t),
		Vector3(0, -1, -t),
		Vector3(0, 1, -t),
		Vector3(t, 0, -1),
		Vector3(t, 0, 1),
		Vector3(-t, 0, -1),
		Vector3(-t, 0, 1),
	]
	var faces: Array[Vector3i] = [
		Vector3i(0, 11, 5),
		Vector3i(0, 5, 1),
		Vector3i(0, 1, 7),
		Vector3i(0, 7, 10),
		Vector3i(0, 10, 11),
		Vector3i(1, 5, 9),
		Vector3i(5, 11, 4),
		Vector3i(11, 10, 2),
		Vector3i(10, 7, 6),
		Vector3i(7, 1, 8),
		Vector3i(3, 9, 4),
		Vector3i(3, 4, 2),
		Vector3i(3, 2, 6),
		Vector3i(3, 6, 8),
		Vector3i(3, 8, 9),
		Vector3i(4, 9, 5),
		Vector3i(2, 4, 11),
		Vector3i(6, 2, 10),
		Vector3i(8, 6, 7),
		Vector3i(9, 8, 1),
	]
	for i: int in range(verts.size()):
		verts[i] = verts[i].normalized()
	var cache: Dictionary = {}
	var split: Array[Vector3i] = []
	for face: Vector3i in faces:
		var ab: int = _midpoint(verts, cache, face.x, face.y)
		var bc: int = _midpoint(verts, cache, face.y, face.z)
		var ca: int = _midpoint(verts, cache, face.z, face.x)
		split.append(Vector3i(face.x, ab, ca))
		split.append(Vector3i(face.y, bc, ab))
		split.append(Vector3i(face.z, ca, bc))
		split.append(Vector3i(ab, bc, ca))
	var lumps: Array[float] = []
	for _i: int in range(verts.size()):
		lumps.append(rng.randf_range(0.78, 1.18))
	for face: Vector3i in split:
		var corners: Array[Vector3] = []
		for index: int in [face.x, face.y, face.z]:
			var v: Vector3 = verts[index] * lumps[index] * radius
			v.y *= 0.85
			corners.append(centre + v)
		_tri(st, corners[0], corners[1], corners[2])


static func _midpoint(verts: Array[Vector3], cache: Dictionary, a: int, b: int) -> int:
	var key: int = mini(a, b) * 1000 + maxi(a, b)
	if not cache.has(key):
		verts.append(((verts[a] + verts[b]) * 0.5).normalized())
		cache[key] = verts.size() - 1
	return int(cache[key])


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.set_smooth_group(-1)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


static func _near_feature(spot: Vector2) -> bool:
	if RootfallLayout.distance_to_path(spot) < FEATURE_RANGE * 0.5:
		return true
	for index: int in RootfallLayout.GLADE_INDICES:
		if spot.distance_to(RootfallLayout.PATH_XZ[index]) < FEATURE_RANGE:
			return true
	var arena := Vector2(RootfallLayout.ARENA_CENTER.x, RootfallLayout.ARENA_CENTER.z)
	return spot.distance_to(arena) < FEATURE_RANGE


static func _pick_kind(rng: RandomNumberGenerator, featured: bool) -> int:
	var roll: float = rng.randf()
	if featured:
		return Kind.CROWN if roll < 0.45 else Kind.LIMBED
	if roll < 0.12:
		return Kind.SNAG
	return Kind.LIMBED if roll < 0.65 else Kind.CROWN


static func bark_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(BARK_TEXTURE) as Texture2D
	material.albedo_color = Color(1.5, 1.4, 1.3)
	material.roughness = 0.95
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * 0.35
	return material


static func leaf_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(LEAF_TEXTURE % "leaves_forest_ground") as Texture2D
	material.albedo_color = Color(0.8, 0.98, 0.55)
	# A faint self-light keeps the shadowed undersides of the masses from reading as black slabs
	# without touching the level's sun, fog or ambient settings.
	material.emission_enabled = true
	material.emission = Color(0.3, 0.42, 0.18)
	material.emission_energy_multiplier = 0.35
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * 0.12
	return material
