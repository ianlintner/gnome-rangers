class_name RootfallCrowns
extends Node3D
## Visible crown silhouettes capping the giant trunks of Rootfall Hollow.
##
## The level builder runs on a headless (dummy) renderer, which cannot store MultiMesh instance
## data, so the saved scene keeps only the plan (one transform and kind per crown) and this node
## instances the shared meshes when it enters the tree, like [FoliageScatter]. Shapes and the
## plan come from [RootfallCanopy]. Crowns cast no shadow and have no collision or navigation.

## [enum RootfallCanopy.Kind] of each crown, parallel to `crown_transforms`.
@export var crown_kinds: PackedInt32Array = PackedInt32Array()
@export var crown_transforms: Array[Transform3D] = []


func _ready() -> void:
	var bark: Material = RootfallCanopy.bark_material()
	var leaf: Material = RootfallCanopy.leaf_material()
	for kind: int in RootfallCanopy.KIND_NAMES.size():
		var transforms: Array[Transform3D] = []
		for index: int in crown_kinds.size():
			if crown_kinds[index] == kind and index < crown_transforms.size():
				transforms.append(crown_transforms[index])
		if transforms.is_empty():
			continue
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = RootfallCanopy.build_mesh(kind, bark, leaf)
		multimesh.instance_count = transforms.size()
		for index: int in transforms.size():
			multimesh.set_instance_transform(index, transforms[index])
		var instance := MultiMeshInstance3D.new()
		instance.name = RootfallCanopy.KIND_NAMES[kind]
		instance.multimesh = multimesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(instance)


## Number of crown instances actually created (for tests and the perf log).
func instance_count() -> int:
	var total: int = 0
	for child: Node in get_children():
		var instance := child as MultiMeshInstance3D
		if instance != null:
			total += instance.multimesh.instance_count
	return total
