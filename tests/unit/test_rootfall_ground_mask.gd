extends GutTest
## The forest-floor blend mask must put bare earth on the path (including its bends), feather out
## without a hard edge, stay quiet in the arena and be byte-for-byte reproducible. The shipped
## level must use that continuous floor, not rotated litter decals.

const SHIPPED: PackedScene = preload("res://levels/rootfall_hollow/rootfall_hollow.tscn")
const MASK_PATH: String = "res://levels/rootfall_hollow/ground_mask.res"
## Largest allowed change of any mask channel between neighbouring 1 m pixels. A square decal
## edge would jump by ~1 in one step; the feather spreads the change over several metres.
const MAX_STEP: float = 0.5


func test_trail_is_full_on_centreline_and_every_waypoint() -> void:
	for i: int in range(RootfallLayout.PATH_XZ.size()):
		var mask: Color = RootfallGroundMask.sample(RootfallLayout.PATH_XZ[i])
		if i == RootfallLayout.PATH_XZ.size() - 1:
			# The last waypoint sits at the arena threshold, where the arena calm begins.
			continue
		assert_gt(mask.r, 0.9, "trail at waypoint %d" % i)
		assert_lt(mask.g, 0.05, "no litter on the trail at waypoint %d" % i)


func test_trail_follows_bends_not_the_chord() -> void:
	# Sample the outside of the sharpest bend: waypoint 3 (28, -92). A point 9 m off the
	# centreline must be off the trail, and the centreline itself on it.
	var bend: Vector2 = RootfallLayout.PATH_XZ[3]
	assert_gt(RootfallGroundMask.sample(bend).r, 0.9, "centreline at the bend")
	assert_lt(RootfallGroundMask.sample(bend + Vector2(9.0, 0.0)).r, 0.05, "outside the bend")
	assert_lt(RootfallGroundMask.sample(bend - Vector2(9.0, 0.0)).r, 0.05, "inside the bend")


func test_trail_feathers_out_across_the_edge() -> void:
	var start: Vector2 = RootfallLayout.PATH_XZ[1]
	var heading: Vector2 = (RootfallLayout.PATH_XZ[2] - start).normalized()
	var side := Vector2(-heading.y, heading.x)
	var previous: float = 2.0
	var steps_between: int = 0
	for step: int in range(0, 14):
		var value: float = RootfallGroundMask.sample(start + side * float(step)).r
		assert_lte(
			value, previous + 0.25, "trail fades monotonically (within noise) at %d m" % step
		)
		if value > 0.05 and value < 0.95:
			steps_between += 1
		previous = value
	assert_gte(steps_between, 2, "the edge is a feather over several metres, not a step")


func test_litter_sits_beside_the_trail_not_on_it() -> void:
	var start: Vector2 = RootfallLayout.PATH_XZ[1]
	var heading: Vector2 = (RootfallLayout.PATH_XZ[2] - start).normalized()
	var side := Vector2(-heading.y, heading.x)
	assert_lt(RootfallGroundMask.sample(start).g, 0.05, "no litter on the centreline")
	var shoulder: float = 0.0
	for metres: int in range(4, 12):
		shoulder = maxf(shoulder, RootfallGroundMask.sample(start + side * float(metres)).g)
	assert_gt(shoulder, 0.3, "litter shoulders exist beside the trail")
	assert_lt(RootfallGroundMask.sample(start + side * 40.0).g, 0.05, "open forest is quiet")


## The ring stands off the painted trail, with the trail's feather reaching its inner rim.
func test_forward_camp_sits_on_the_trail_edge() -> void:
	var camp := Vector2(
		RootfallLayout.FORWARD_CHECKPOINT_POS.x, RootfallLayout.FORWARD_CHECKPOINT_POS.z
	)
	var glade: Vector2 = RootfallLayout.PATH_XZ[RootfallLayout.GLADE_INDICES[2]]
	assert_lt(RootfallGroundMask.sample(camp).r, 0.05, "centre of the ring is off the trail")
	var rim: Vector2 = camp.move_toward(glade, 2.5)
	assert_gt(RootfallGroundMask.sample(rim).r, 0.1, "inner rim meets the trail")


## The trail must be dark enough to tell from the leaf-litter shoulders beside it.
func test_shipped_trail_is_darker_than_the_litter_beside_it() -> void:
	var level: Node = SHIPPED.instantiate()
	add_child_autofree(level)
	var mesh := level.get_node("Ground/Mesh") as MeshInstance3D
	var material := (mesh.mesh as PlaneMesh).material as ShaderMaterial
	var tint: Variant = material.get_shader_parameter(&"trail_tint")
	assert_not_null(tint, "the level sets its own trail tint")
	if tint != null:
		assert_lt((tint as Color).get_luminance(), 0.25)


func test_arena_is_calm_and_clear_of_trail_and_litter() -> void:
	var centre := Vector2(RootfallLayout.ARENA_CENTER.x, RootfallLayout.ARENA_CENTER.z)
	for offset: Vector2 in [
		Vector2.ZERO, Vector2(8.0, 0.0), Vector2(-8.0, 6.0), Vector2(0.0, -12.0)
	]:
		var mask: Color = RootfallGroundMask.sample(centre + offset)
		assert_almost_eq(mask.b, 1.0, 0.01, "calm inside the arena at %s" % offset)
		assert_almost_eq(mask.r, 0.0, 0.01, "no trail inside the arena at %s" % offset)
		assert_almost_eq(mask.g, 0.0, 0.01, "no litter inside the arena at %s" % offset)
	assert_lt(
		RootfallGroundMask.sample(RootfallLayout.PATH_XZ[3]).b, 0.01, "no calm out on the path"
	)


func test_mask_has_no_hard_steps() -> void:
	var image: Image = RootfallGroundMask.build_image()
	var size: Vector2i = image.get_size()
	var worst: float = 0.0
	for y: int in range(size.y - 1):
		for x: int in range(size.x - 1):
			var here: Color = image.get_pixel(x, y)
			for other: Color in [image.get_pixel(x + 1, y), image.get_pixel(x, y + 1)]:
				worst = maxf(
					worst,
					maxf(
						absf(here.r - other.r), maxf(absf(here.g - other.g), absf(here.b - other.b))
					)
				)
	assert_lt(worst, MAX_STEP, "largest 1 m step of any channel")


func test_mask_is_reproducible_and_matches_shipped_resource() -> void:
	var first: Image = RootfallGroundMask.build_image()
	var second: Image = RootfallGroundMask.build_image()
	assert_eq(first.get_size(), RootfallGroundMask.image_size())
	assert_eq(first.get_data(), second.get_data(), "two builds are byte identical")
	var shipped := load(MASK_PATH) as Texture2D
	assert_not_null(shipped, "ground_mask.res ships with the level")
	if shipped != null:
		assert_eq(
			shipped.get_image().get_data(),
			first.get_data(),
			"shipped mask matches the generator (re-run build_rootfall after changing it)"
		)


func test_shipped_level_uses_a_continuous_floor_without_decals() -> void:
	var level: Node = SHIPPED.instantiate()
	add_child_autofree(level)
	assert_null(level.get_node_or_null("LeafLitterDecals"), "rotated litter decals are gone")
	var mesh := level.get_node("Ground/Mesh") as MeshInstance3D
	var material := (mesh.mesh as PlaneMesh).material as ShaderMaterial
	assert_not_null(material, "ground uses the forest floor shader")
	if material != null:
		assert_eq(material.shader.resource_path, "res://fx/shaders/forest_floor.gdshader")
		assert_not_null(material.get_shader_parameter("blend_mask"))
