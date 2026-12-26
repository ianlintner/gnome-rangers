extends GutTest
## Skarn fairness and robustness: damage stays inside the painted lanes, walls and resets
## stop him, the rig is animated, and he fights on his own FSM.

const SKARN: PackedScene = preload("res://actors/bosses/briar_hunter/skarn.tscn")
const MOVES: String = "res://actors/bosses/briar_hunter/moves/%s.tres"
const STEP: float = 1.0 / 60.0

var _boss: Skarn = null
var _player: Node3D = null


func before_each() -> void:
	GameState.clear()
	_boss = SKARN.instantiate() as Skarn
	_boss.gravity = 0.0
	add_child_autofree(_boss)
	_player = Node3D.new()
	add_child_autofree(_player)
	_player.global_position = Vector3(0.0, 0.0, -14.0)
	_boss.target = _player


func after_each() -> void:
	EventBus.boss_defeated.emit(null)
	GameState.clear()
	for child: Node in get_children():
		if child is DeathBurst:
			child.free()


func _move(id: String) -> BossMoveData:
	return load(MOVES % id) as BossMoveData


func _lane() -> LaneTelegraph:
	for child: Node in _boss.get_children():
		if child is LaneTelegraph and not child.is_queued_for_deletion():
			return child as LaneTelegraph
	return null


## Starts `id` through the real Attack state.
func _attack(id: String) -> BossMoveData:
	var move: BossMoveData = _move(id)
	_boss.current_move = move
	_boss.state_machine.transition_to(&"Attack")
	return move


func _wall(position: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = position
	body.rotation.y = yaw
	add_child_autofree(body)


func _assert_javelins_stay_in_lanes(id: String, distance: float) -> void:
	_boss.state_machine.process_mode = Node.PROCESS_MODE_DISABLED
	_player.global_position = Vector3(0.0, 0.0, -distance)
	var move: BossMoveData = _move(id)
	assert_true(_boss.start_move(move))
	var lane: LaneTelegraph = _lane()
	var pivot: Vector3 = lane.global_position
	var reach: float = lane.length
	var headings: Array[Vector3] = []
	for index: int in lane.lane_count():
		headings.append(-lane.global_basis.z.rotated(Vector3.UP, lane.lane_angle(index)))
	_boss.runner.tick(move.attack.windup + 0.001)
	var thrown: Array[Javelin] = _boss.javelins.active_javelins()
	for index: int in thrown.size():
		var javelin: Javelin = thrown[index]
		var steps: int = 0
		while javelin.active and steps < 300:
			javelin._physics_process(STEP)
			steps += 1
			var offset: Vector3 = javelin.global_position - pivot
			offset.y = 0.0
			var along: float = offset.dot(headings[index])
			assert_lt(along, reach + 0.01, "%s past the end of lane %d" % [id, index])
			assert_lt((offset - headings[index] * along).length(), 0.02, "off the centre line")
			if not (along < reach + 0.01):
				break
		assert_false(javelin.active, "expired at the lane end")


func test_throw_stays_inside_its_lane() -> void:
	_assert_javelins_stay_in_lanes("javelin_throw", 40.0)


func test_volley_stays_inside_its_three_lanes() -> void:
	_assert_javelins_stay_in_lanes("javelin_volley", 29.0)


func test_lunge_stops_at_an_angled_wall_instead_of_sliding_out_of_its_lane() -> void:
	_wall(Vector3(0.0, 1.5, -4.0), Vector3(8.0, 3.0, 0.5), deg_to_rad(40.0))
	await wait_physics_frames(2)
	_attack("spear_lunge")
	await wait_physics_frames(80)
	assert_almost_eq(_boss.global_position.x, 0.0, 0.05)


func test_reset_mid_lunge_stops_him() -> void:
	var move: BossMoveData = _attack("spear_lunge")
	await wait_seconds(move.attack.windup + 0.1)
	assert_gt(_boss.velocity.length(), 1.0, "mid-lunge")
	_boss.reset_boss()
	var rest: Vector3 = _boss.global_position
	await wait_physics_frames(12)
	assert_almost_eq(_boss.global_position.distance_to(rest), 0.0, 0.01)


func test_lanes_follow_the_terrain() -> void:
	_wall(Vector3(0.0, 0.0, -8.0), Vector3(6.0, 2.0, 4.0))
	await wait_physics_frames(2)
	_boss.state_machine.process_mode = Node.PROCESS_MODE_DISABLED
	assert_true(_boss.start_move(_move("javelin_throw")))
	await wait_physics_frames(3)
	var top: float = 0.0
	for node: Node in _lane().find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		top = maxf(top, (mesh.global_transform * mesh.get_aabb()).end.y)
	assert_gt(top, 1.0, "the ribbon climbs onto the raised ground")


func test_every_clip_is_animated() -> void:
	var clips: Array[StringName] = [&"idle", &"walk", &"hit", &"roar", &"death"]
	for move: BossMoveData in _boss.base_moves:
		clips.append(move.attack.animation_name)
	for clip: StringName in clips:
		assert_true(_boss.animation_player.has_animation(clip), String(clip))
		if _boss.animation_player.has_animation(clip):
			var animation: Animation = _boss.animation_player.get_animation(clip)
			assert_gt(animation.get_track_count(), 0, "%s has tracks" % clip)


func test_sweep_windup_visibly_moves_the_rig() -> void:
	var move: BossMoveData = _attack("briar_sweep")
	await wait_seconds(move.attack.windup * 0.8)
	assert_gt((_boss.get_node("Model") as Node3D).rotation.length(), 0.3)


func test_fights_on_his_own_fsm() -> void:
	var actor := Node3D.new()
	var health := HealthComponent.new()
	health.name = "Health"
	health.max_health = 200.0
	actor.add_child(health)
	var hurtbox := HurtboxComponent.new()
	hurtbox.faction = &"player"
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	hurtbox.add_child(shape)
	actor.add_child(hurtbox)
	actor.position = Vector3(0.0, 0.0, -14.0)
	add_child_autofree(actor)
	health.reset()
	_boss.target = null
	_boss.brain.set_seed(7)
	_boss.engage(actor)
	for _frame: int in 600:
		await get_tree().physics_frame
		if health.current < 200.0:
			break
	assert_lt(health.current, 200.0, "he chose, telegraphed and landed an attack")


func test_wrong_type_overrides_fall_back() -> void:
	var director: Node = get_tree().root.get_node("MusicDirector")
	EventBus.boss_engaged.emit(null)
	var fallback: AudioStream = director.boss_player().stream
	_boss.music_stream_path = "res://actors/bosses/briar_hunter/skarn_stats.tres"
	EventBus.boss_engaged.emit(_boss)
	assert_same(director.boss_player().stream, fallback)
	_boss.death_vfx_path = "res://actors/projectiles/arrow_missing.tscn"
	_boss.health.take_damage(10000.0)
	assert_true(_boss.defeated)
