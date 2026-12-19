extends GutTest
## RootfallCanopy crowns: seeded, bounded, visual-only caps for the giant trunk tops.

const SHIPPED: PackedScene = preload("res://levels/rootfall_hollow/rootfall_hollow.tscn")


func _tops(count: int) -> Array[Vector4]:
	var tops: Array[Vector4] = []
	for i: int in range(count):
		tops.append(
			Vector4(-60.0 + float(i) * 3.0, 34.0 + float(i % 5), -20.0 - float(i) * 4.0, 4.5)
		)
	return tops


func _kind_count(plan: Array[Dictionary], kind: int) -> int:
	var total: int = 0
	for entry: Dictionary in plan:
		if int(entry["kind"]) == kind:
			total += 1
	return total


func test_plan_is_stable_for_the_same_tops() -> void:
	var first: Array[Dictionary] = RootfallCanopy.plan_crowns(_tops(30))
	var second: Array[Dictionary] = RootfallCanopy.plan_crowns(_tops(30))
	assert_eq(first.size(), 30)
	assert_eq(first.size(), second.size())
	for i: int in range(first.size()):
		assert_eq(first[i]["kind"], second[i]["kind"])
		assert_eq(first[i]["transform"], second[i]["transform"])


func test_plan_mixes_kinds_and_varies_scale() -> void:
	var plan: Array[Dictionary] = RootfallCanopy.plan_crowns(_tops(60))
	# Snags are the rare dead-limb accent far from the route, so only require the two main kinds.
	for kind: int in [RootfallCanopy.Kind.LIMBED, RootfallCanopy.Kind.CROWN]:
		assert_gt(_kind_count(plan, kind), 0, "kind %d is used" % kind)
	var scales: Dictionary = {}
	for entry: Dictionary in plan:
		scales[snappedf((entry["transform"] as Transform3D).basis.get_scale().x, 0.05)] = true
	assert_gt(scales.size(), 8, "scale is varied")


func test_plan_is_bounded() -> void:
	assert_lte(RootfallCanopy.plan_crowns(_tops(500)).size(), RootfallCanopy.MAX_CROWNS)
	assert_eq(RootfallCanopy.plan_crowns([] as Array[Vector4]).size(), 0)


func test_each_crown_sits_on_its_trunk_top() -> void:
	var tops: Array[Vector4] = _tops(20)
	var plan: Array[Dictionary] = RootfallCanopy.plan_crowns(tops)
	for i: int in range(plan.size()):
		var origin: Vector3 = (plan[i]["transform"] as Transform3D).origin
		assert_eq(origin, Vector3(tops[i].x, tops[i].y, tops[i].z), "crown %d is anchored" % i)


func test_kinds_cost_at_most_four_batches_and_cast_no_shadow() -> void:
	var batches: int = 0
	for kind: int in [
		RootfallCanopy.Kind.SNAG, RootfallCanopy.Kind.LIMBED, RootfallCanopy.Kind.CROWN
	]:
		var mesh: ArrayMesh = RootfallCanopy.build_mesh(kind)
		assert_gt(mesh.get_surface_count(), 0)
		batches += mesh.get_surface_count()
		assert_lt(mesh.get_aabb().size.x, 30.0, "crown stays a local silhouette")
		assert_gt(mesh.get_aabb().position.y, -2.0, "nothing hangs below the trunk top")
	assert_lte(batches, 4)


func test_meshes_are_deterministic() -> void:
	var a: ArrayMesh = RootfallCanopy.build_mesh(RootfallCanopy.Kind.LIMBED)
	var b: ArrayMesh = RootfallCanopy.build_mesh(RootfallCanopy.Kind.LIMBED)
	assert_eq(
		a.surface_get_arrays(0)[Mesh.ARRAY_VERTEX], b.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	)


func test_shipped_level_has_visual_only_crowns() -> void:
	var level: Node3D = SHIPPED.instantiate()
	add_child_autofree(level)
	var crowns := level.get_node("CanopyCrowns") as RootfallCrowns
	assert_not_null(crowns, "level carries the crown node")
	assert_gt(crowns.crown_kinds.size(), 8)
	assert_lte(crowns.crown_kinds.size(), RootfallCanopy.MAX_CROWNS)
	assert_eq(crowns.crown_kinds.size(), crowns.crown_transforms.size())
	assert_eq(
		crowns.instance_count(), crowns.crown_kinds.size(), "every planned crown is instanced"
	)
	assert_lte(crowns.get_child_count(), 3)
	assert_eq(crowns.find_children("*", "CollisionObject3D", true, false).size(), 0)
	assert_eq(crowns.find_children("*", "NavigationRegion3D", true, false).size(), 0)
	for child: Node in crowns.get_children():
		assert_eq(
			(child as GeometryInstance3D).cast_shadow,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"%s casts no shadow" % child.name
		)


func test_shipped_level_keeps_the_hidden_shadow_canopy() -> void:
	var level: Node3D = SHIPPED.instantiate()
	add_child_autofree(level)
	var occluders := level.get_node("CanopyOccluders") as MultiMeshInstance3D
	assert_eq(occluders.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
