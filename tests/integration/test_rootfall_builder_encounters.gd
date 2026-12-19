extends GutTest
## The Rootfall generator's encounter builder must reproduce the shipped encounters: a lone
## skirmisher at waypoint 2 and a skirmisher + spear pair (with offsets) at waypoint 5. Runs the
## real `_add_encounters` from `tools/level/build_rootfall.gd`, not just the checked-in scene.

const BUILDER: GDScript = preload("res://tools/level/build_rootfall.gd")
const SHIPPED: PackedScene = preload("res://levels/rootfall_hollow/rootfall_hollow.tscn")
const SKIRMISHER: String = "res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn"
const SPEAR: String = "res://actors/enemies/goblin_spear/goblin_spear.tscn"
const PAIR_OFFSETS: Array[Vector3] = [Vector3(-1.5, 0.0, 0.0), Vector3(1.5, 0.0, -0.5)]


## Summary of every spot under `Encounters`: name, position, mob scene paths, offsets.
func _summarize(level: Node) -> Array:
	var rows: Array = []
	var encounters: Node = level.get_node("Encounters")
	for child: Node in encounters.get_children():
		var spot := child as EncounterSpot
		var paths: Array[String] = []
		for scene: PackedScene in spot.mob_scenes:
			paths.append(scene.resource_path)
		(
			rows
			. append(
				{
					"name": String(spot.name),
					"position": spot.position,
					"paths": paths,
					"offsets": spot.spawn_offsets.duplicate(),
				}
			)
		)
	return rows


func _generate() -> Array:
	var builder: Node = BUILDER.new()
	var level := Node3D.new()
	level.name = "Level"
	builder.call("_add_encounters", level)
	var rows: Array = _summarize(level)
	level.free()
	builder.free()
	return rows


func test_builder_places_single_at_two_and_pair_at_five() -> void:
	var rows: Array = _generate()
	assert_eq(rows.size(), 2, "two encounter spots")
	if rows.size() != 2:
		return
	assert_eq(rows[0]["name"], "EncounterSpot2")
	assert_eq(rows[0]["paths"], [SKIRMISHER], "waypoint 2 stays a lone skirmisher")
	assert_eq(rows[0]["offsets"].size(), 0, "waypoint 2 uses default offsets")
	assert_eq(rows[1]["name"], "EncounterSpot5")
	assert_eq(rows[1]["paths"], [SKIRMISHER, SPEAR], "waypoint 5 spawns skirmisher then spear")
	assert_eq(rows[1]["offsets"], PAIR_OFFSETS, "waypoint 5 pair offsets")


func test_two_clean_passes_match_each_other_and_the_shipped_scene() -> void:
	var first: Array = _generate()
	var second: Array = _generate()
	assert_eq(first, second, "regeneration is repeatable")
	var shipped: Node = SHIPPED.instantiate()
	var expected: Array = _summarize(shipped)
	shipped.free()
	assert_eq(first, expected, "builder output equals the shipped scene's encounters")


func test_generated_pair_is_wired_for_two_mobs() -> void:
	var builder: Node = BUILDER.new()
	var level := Node3D.new()
	add_child_autofree(level)
	builder.call("_add_encounters", level)
	builder.free()
	var spot := level.get_node("Encounters/EncounterSpot5") as EncounterSpot
	assert_not_null(spot)
	if spot == null:
		return
	assert_eq(spot.mob_scenes.size(), 2)
	assert_eq(spot.spawn_offsets.size(), 2)
