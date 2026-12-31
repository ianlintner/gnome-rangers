extends GutTest
## Check the actual skinned vertices in a natural attack. Toe and wrist pivots
## alone can stay clear of the ground while a boot or fist disappears into it.

const SKIRMISHER := preload("res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn")
const SPEAR := preload("res://actors/enemies/goblin_spear/goblin_spear.tscn")

const PARTS := ["LeftHand", "RightHand", "LeftFoot", "RightFoot"]

var _arena: Node3D
var _skeleton: Skeleton3D
var _skin: Skin
var _bones: Array[int] = []
var _vertices: PackedVector3Array
var _joints: PackedInt32Array
var _weights: PackedFloat32Array
var _samples := PackedInt32Array()
var _parts := PackedInt32Array()


func before_each() -> void:
	GameState.clear()
	_arena = Node3D.new()
	add_child_autofree(_arena)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	_arena.add_child(floor_body)


func after_each() -> void:
	GameState.clear()


func test_skirmisher_grounds_the_slam_without_burying_his_hands() -> void:
	for length: float in [7.0, 7.17, 7.33]:
		await _chase(SKIRMISHER, &"goblin_heavy", length)


func test_spearman_lands_the_lunge_on_the_ground() -> void:
	for length: float in [7.0, 7.17, 7.33]:
		await _chase(SPEAR, &"goblin_spear_lunge", length)


func _chase(scene: PackedScene, expected: StringName, length: float) -> void:
	var mob := scene.instantiate() as MobBase
	_arena.add_child(mob)
	_skeleton = mob.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var prey := Node3D.new()
	_arena.add_child(prey)
	prey.position = Vector3(0, 0, -length)
	await wait_physics_frames(3)
	mob.brain.rng.seed = 130
	_select_vertices()
	mob.engage(prey)
	var lowest := Vector4.ONE * INF
	var started := false
	var after := 0
	var active := 0
	var hover := -INF
	var impact := INF
	var last_sole := INF
	var launch_lift := 0.0
	var windup := 0
	for tick in 370:
		await get_tree().physics_frame
		if not started and mob.runner.is_busy():
			started = true
			assert_eq(mob.current_move.id, expected)
		if started and (after > 0 or not mob.runner.is_busy()):
			after += 1
			if after > 24:
				break
		var hitting := mob.runner.phase == AttackRunner.Phase.ACTIVE and after == 0
		if started:
			windup += 1
		if windup > 5 and not hitting and tick % 2 != 0:
			continue
		var bottom := _bottom()
		lowest = lowest.min(bottom)
		var sole := minf(bottom.z, bottom.w)
		if windup > 0 and windup <= 4:
			launch_lift = maxf(launch_lift, sole - last_sole)
		last_sole = sole
		if hitting:
			active += 1
			hover = maxf(hover, minf(bottom.z, bottom.w))
			impact = minf(impact, maxf(bottom.x, bottom.y))
	print("V ", expected, " ", length, " low ", lowest, " hover ", hover, " impact ", impact)
	assert_lt(launch_lift, 0.05, "do not pop both boots up when braking for the swing")
	assert_gt(active, 0, "AI reached an active hit")
	assert_gt(after, 24, "observed release")
	for part in PARTS.size():
		assert_gt(lowest[part], -0.025, "%s must not cut through the ground" % PARTS[part])
	assert_lt(hover, 0.06, "at least one visible sole is on the ground through impact")
	if scene == SKIRMISHER:
		assert_lt(impact, 0.075, "both fists come down during the slam, not after it")
	_arena.remove_child(mob)
	mob.free()
	prey.free()


func _select_vertices() -> void:
	var model := _skeleton.find_child("Mesh_0", true, false) as MeshInstance3D
	_skin = model.skin
	_bones.clear()
	_samples.clear()
	_parts.clear()
	var groups: Array[int] = []
	for bind in _skin.get_bind_count():
		var index := _skeleton.find_bone(_skin.get_bind_name(bind))
		if index < 0:
			index = _skin.get_bind_bone(bind)
		_bones.append(index)
		var group := -1
		while index >= 0 and group < 0:
			group = PARTS.find(String(_skeleton.get_bone_name(index)))
			index = _skeleton.get_bone_parent(index)
		groups.append(group)
	var surface := model.mesh.surface_get_arrays(0)
	_vertices = surface[Mesh.ARRAY_VERTEX]
	_joints = surface[Mesh.ARRAY_BONES]
	_weights = surface[Mesh.ARRAY_WEIGHTS]
	assert_eq(_joints.size(), _vertices.size() * 4)
	# Classify by the strongest influence but apply *all* skin weights below.
	for vertex in _vertices.size():
		var best := vertex * 4
		for j in range(best + 1, best + 4):
			if _weights[j] > _weights[best]:
				best = j
		var part := groups[_joints[best]]
		if part >= 0:
			_samples.append(vertex)
			_parts.append(part)
	for part in PARTS.size():
		assert_true(_parts.has(part), "sampling %s" % PARTS[part])


func _bottom() -> Vector4:
	var bottom := Vector4.ONE * INF
	var transforms: Array[Transform3D] = []
	for b in _bones.size():
		var pose := _skeleton.get_bone_global_pose(_bones[b])
		transforms.append(_skeleton.global_transform * pose * _skin.get_bind_pose(b))
	for i in _samples.size():
		var vertex := _samples[i]
		var point := _vertices[vertex]
		var y := 0.0
		for k in 4:
			var j := vertex * 4 + k
			if _weights[j] > 0.0:
				y += (transforms[_joints[j]] * point).y * _weights[j]
		var part := _parts[i]
		bottom[part] = minf(bottom[part], y)
	return bottom
