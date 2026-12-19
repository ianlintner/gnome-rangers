class_name PolishShots
extends RefCounted
## GR-POLISH 1/6 capture shots. Delegates from the single GameCapture shot registry
## so game_capture.gd stays below its 400 LOC cap. Every shot renders the real
## level, a real actor and the real renderer; no output is faked or composited.

## Minimum cosine between Grukk's forward and the direction to the player for a usable
## windup frame.
const FACING_MIN: float = 0.8

var game: Node = null
var _camera: Camera3D = null


func _init(game_capture: Node) -> void:
	game = game_capture


func approach_wide() -> void:
	var level: RootfallHollow = await game.call(&"_start_game")
	await game.call(&"_frames", 30)
	var eye: Vector3 = RootfallLayout.path_point(2)
	eye.y = 2.6
	var focus: Vector3 = RootfallLayout.path_point(4)
	focus.y = 0.4
	_place_camera(level, eye, focus, 58.0)
	await game.call(&"_frames", 30)


func arena_wide() -> void:
	var level: RootfallHollow = await game.call(&"_start_game")
	await game.call(&"_frames", 30)
	var eye: Vector3 = RootfallLayout.GATE_POS + Vector3(0.0, 4.2, 6.0)
	var focus: Vector3 = RootfallLayout.ARENA_CENTER + Vector3(0.0, 2.0, 0.0)
	_place_camera(level, eye, focus, 62.0)
	await game.call(&"_frames", 30)


## Walks the camera along the sharpest path bend (waypoint 3), `step` x 0.7 m per frame, at
## player eye height, so adjacent frames can be compared for swimming, pop or hard borders.
func floor_bend(step: int) -> void:
	var level: RootfallHollow = await game.call(&"_start_game")
	await game.call(&"_frames", 30)
	var bend: Vector3 = RootfallLayout.path_point(3)
	var heading_in: Vector3 = (bend - RootfallLayout.path_point(2)).normalized()
	var heading_out: Vector3 = (RootfallLayout.path_point(4) - bend).normalized()
	var eye: Vector3 = bend - heading_in * (5.0 - 0.7 * float(step))
	eye.y = 1.7
	var focus: Vector3 = bend + heading_out * 14.0
	focus.y = 0.2
	_place_camera(level, eye, focus, 70.0)
	await game.call(&"_frames", 30)
	# Draw-call evidence for the floor change: decals add passes, the shader floor should not.
	print(
		(
			"floor_bend_%d draw_calls=%d objects=%d"
			% [
				step,
				RenderingServer.get_rendering_info(
					RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
				),
				RenderingServer.get_rendering_info(
					RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME
				),
			]
		)
	)


func cat_mounted_20m() -> void:
	var bot: FightBot = await game.call(&"_start_bot", FightBot.Plan.MOUNTED)
	await game.call(
		&"_until",
		func() -> bool:
			return (
				bot.stage == FightBot.Stage.TRAVEL
				and bot.cat.rider == bot.player
				and bot.cat.rider_seated
				and bot.cat.global_position.z < -20.0
			),
		"mounted cat away from camp"
	)
	game.call(&"_hold_bot", bot)
	BotClock.restore()
	await game.call(&"_frames", 20)
	var cat: CatMount = bot.cat
	var forward: Vector3 = -cat.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 0.0001 else Vector3.FORWARD
	var side: Vector3 = Vector3(-forward.z, 0.0, forward.x)
	var focus: Vector3 = cat.global_position + Vector3(0.0, 0.9, 0.0)
	_place_clear_camera(bot.level, focus, [side, -side, forward, -forward], 20.0, [cat, bot.player])
	await game.call(&"_frames", 20)
	_freeze_capture()


func slam_telegraph() -> void:
	var bot: FightBot = await game.call(&"_start_bot", FightBot.Plan.ON_FOOT)
	var slam: BossMoveData = load("res://actors/bosses/orc_brute/moves/slam.tres") as BossMoveData
	var slams: Array[BossMoveData] = [slam]
	bot.boss.brain.active_moves = slams
	bot.boss.health.invulnerable = true
	await game.call(&"_until", func() -> bool: return bot.boss.engaged, "boss engaged")
	game.call(&"_hold_bot", bot)
	BotClock.restore()
	var heard: Array[bool] = [false]
	var on_windup := func(move: BossMoveData) -> void:
		if move.id == &"slam" and bot.boss.runner.phase == AttackRunner.Phase.WINDUP:
			heard[0] = true
	bot.boss.windup_started.connect(on_windup)
	await game.call(&"_until", func() -> bool: return heard[0], "slam windup")
	bot.boss.windup_started.disconnect(on_windup)
	# Windup is 0.8 s; a few frames later it is still raising the arms, before impact.
	await game.call(&"_frames", 3)
	var boss: BossBase = bot.boss
	var toward: Vector3 = bot.player.global_position - boss.global_position
	toward.y = 0.0
	toward = toward.normalized() if toward.length_squared() > 0.0001 else Vector3.FORWARD
	# Evidence needs Grukk facing the player (a back view proves nothing about his weapon edge
	# or the ring), so refuse the frame instead of capturing him turned away.
	var facing: float = (-boss.global_basis.z).dot(toward)
	if facing < FACING_MIN:
		push_error("PolishShots: slam_telegraph boss not facing the player (dot %.2f)" % facing)
		game.set(&"_failed", true)
	# Frame it through the game's own collision-aware third-person camera, locked on to Grukk
	# exactly as a player would (a free-flying capture camera clips into trunks and rocks).
	var camera: ThirdPersonCamera = bot.level.player_camera
	EventBus.lock_on_changed.emit(boss)
	var to_boss: Vector3 = boss.global_position - bot.player.global_position
	camera.yaw = atan2(-to_boss.x, -to_boss.z)
	await game.call(&"_frames", 3)
	print(
		(
			"PolishShots: slam_telegraph facing=%.2f cam=%s boss=%s player=%s"
			% [
				facing,
				camera.get_viewport().get_camera_3d().global_position,
				boss.global_position,
				bot.player.global_position
			]
		)
	)
	_freeze_capture()


func _place_clear_camera(
	level: Node3D,
	focus: Vector3,
	directions: Array[Vector3],
	distance: float,
	actors: Array[CollisionObject3D]
) -> void:
	# Props around the camp can hide a side-on cat at 20 m; probe the rays and
	# use the first unobstructed angle so the mount actually reads in the frame.
	var exclude: Array[RID] = []
	for actor: CollisionObject3D in actors:
		exclude.append(actor.get_rid())
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	for direction: Vector3 in directions:
		for height: float in [1.6, 3.2]:
			var eye: Vector3 = focus + direction * distance + Vector3.UP * height
			var blocked := false
			var query := PhysicsRayQueryParameters3D.create(focus, eye)
			query.exclude = exclude
			blocked = not space.intersect_ray(query).is_empty()
			if not blocked:
				_place_camera(level, eye, focus, 20.0)
				return
	var fallback: Vector3 = focus + directions[0] * distance + Vector3.UP * 3.2
	_place_camera(level, fallback, focus, 20.0)


func _place_camera(level: Node3D, eye: Vector3, focus: Vector3, fov: float) -> void:
	if is_instance_valid(_camera):
		_camera.free()
	var camera := Camera3D.new()
	camera.name = "PolishCaptureCamera"
	camera.fov = fov
	camera.near = 0.05
	level.add_child(camera)
	camera.global_position = eye
	camera.look_at(focus)
	camera.make_current()
	_camera = camera


func _freeze_capture() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.paused = true
		await tree.process_frame
