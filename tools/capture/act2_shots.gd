class_name Act2Shots
extends RefCounted
## GR-ACT2 capture shots, delegated from the single GameCapture registry. Every frame is the
## real level, actors, HUD and third-person camera. `glade7_checkpoint` is Act I's ring in
## Rootfall Hollow; the other five boot Briar Hollow through `GameFlow.start_act_two()`.

const SEED: int = 101
const MOVE_PATH: String = "res://actors/bosses/briar_hunter/moves/%s.tres"

var game: Node = null


func _init(game_capture: Node) -> void:
	game = game_capture


func run(shot_name: StringName) -> void:
	await call(shot_name)


## The mist curtain from about 25 m down the approach.
func fog_gate_curtain() -> void:
	var level: BriarHollow = await _start_act_two()
	var eye: Vector3 = BriarLayout.GATE_POS + Vector3(0.0, 0.0, 25.0)
	_stand(level.player, eye, BriarLayout.GATE_POS)
	level.mount.global_position = eye + Vector3(2.4, 0.0, -3.0)
	await _frames(120)


## Act I's forward ring: the rest prompt up and the fog gate down the path.
func glade7_checkpoint() -> void:
	var level: RootfallHollow = await game.call(&"_start_game")
	var ring: Vector3 = RootfallLayout.FORWARD_CHECKPOINT_POS
	var back: Vector3 = (ring - RootfallLayout.GATE_POS).normalized()
	_stand(level.player, ring + back * 1.8, RootfallLayout.GATE_POS)
	level.mount.global_position = ring + back * 1.8 + Vector3(3.0, 0.0, -1.0)
	await _frames(90)


## Flask 2/3 after a sip, the controls card, mounted CAT HP and the boss poise bar.
func flask_heal_hud() -> void:
	var bot: BriarBot = await _mounted_fight()
	var player: Player = bot.player
	player.flask.charges = 2
	EventBus.player_flask_changed.emit(2, FlaskComponent.MAX_CHARGES)
	player.health.take_damage(30.0)
	player.mount.health.take_damage(20.0)
	bot.boss.health.take_damage(60.0)
	bot.boss.poise.take_poise_damage(bot.boss.poise.max_poise * 0.65)
	var flow: GameFlow = _flow()
	var hud: CanvasLayer = flow.get(&"_hud") as CanvasLayer
	(flow.get(&"_controls") as ControlsFlow).show_first_run_card(hud, true)
	await _frames(6)


func briar_approach_dusk() -> void:
	var level: BriarHollow = await _start_act_two()
	var glade: Vector3 = BriarLayout.path_point(BriarLayout.GLADE_INDICES[0])
	var eye: Vector3 = glade + (BriarLayout.path_point(3) - glade).normalized() * 13.0
	_stand(level.player, eye, glade)
	level.mount.global_position = eye + Vector3(-2.2, 0.0, -2.4)
	await _frames(45)


## The three-lane fan: lanes flashing and the javelins just released.
func skarn_javelin_volley() -> void:
	var level: BriarHollow = await _start_act_two()
	var boss: Skarn = level.boss as Skarn
	var player: Player = level.player
	var centre: Vector3 = BriarLayout.ARENA_CENTER
	_stand(player, centre + Vector3(0.0, 0.0, 9.0), centre)
	# The teleport skips the gate's trigger, so cross it by hand: seals shut, Skarn engages.
	level.fog_gate.call(&"_on_body_entered", player)
	_silence(boss)
	boss.global_position = centre + Vector3(0.0, 0.0, -5.0)
	boss.look_at(Vector3(player.global_position.x, 0.0, player.global_position.z))
	level.player_camera.lock_target = boss.lock_target
	await _frames(60)
	_force(boss, &"javelin_volley")
	await _until(func() -> bool: return boss.javelins.active_javelins().size() == 3, "the volley")
	# The release flash lasts 0.12 s, shorter than one software-rendered frame. Wind up a
	# second fan while the first is still in the air, so lanes and javelins share the frame.
	_force(boss, &"javelin_volley")
	await _frames(20)
	_report(boss)
	_freeze()


## Phase 2: the lunge lane painted past a mounted ranger, with the poise bar part full.
func skarn_phase2_lunge() -> void:
	var bot: BriarBot = await _mounted_fight()
	var boss: Skarn = bot.boss
	_silence(boss)
	boss.health.take_damage(boss.health.max_health * 0.5)
	await _until(
		func() -> bool: return boss.state_machine.current_state_name == &"Approach", "the roar"
	)
	var centre: Vector3 = BriarLayout.ARENA_CENTER
	var cat: CatMount = bot.player.mount
	cat.global_position = centre + Vector3(3.5, 0.1, 4.0)
	cat.rotation.y = PI * 0.5
	boss.global_position = centre + Vector3(-1.0, 0.0, -3.0)
	boss.look_at(Vector3(centre.x + 1.0, 0.0, centre.z + 4.0))
	var camera: ThirdPersonCamera = bot.level.player_camera
	camera.lock_target = boss.lock_target
	await _frames(45)
	boss.poise.take_poise_damage(boss.poise.max_poise * 0.65)
	_force(boss, &"spear_lunge")
	await _frames(int(boss.current_move.attack.windup * 0.75 * 60.0))
	_report(boss)
	_freeze()


# --- Shared ----------------------------------------------------------------------------------


func _flow() -> GameFlow:
	return game.get(&"_game") as GameFlow


func _start_act_two() -> BriarHollow:
	var flow: GameFlow = _flow()
	flow.start_act_two()
	var level := flow.level() as BriarHollow
	level.boss.brain.set_seed(SEED)
	seed(SEED)
	var map: RID = level.get_world_3d().navigation_map
	NavigationServer3D.map_set_use_async_iterations(map, false)
	await _frames(30)
	return level


## Lets a mounted [BriarBot] ride in, then takes its hands off with the ranger in the saddle.
func _mounted_fight() -> BriarBot:
	var level: BriarHollow = await _start_act_two()
	var bot := BriarBot.new(level, BriarBot.Plan.MOUNTED)
	level.add_child(bot)
	BotClock.fast_forward()
	await _until(
		func() -> bool: return bot.stage == BriarBot.Stage.FIGHT and bot.player.mount != null,
		"the mounted bot to reach Skarn"
	)
	bot.stage = BriarBot.Stage.DONE
	bot.release()
	BotClock.restore()
	await _frames(20)
	return bot


func _stand(player: Player, at: Vector3, facing: Vector3) -> void:
	player.global_position = at + Vector3.UP * 0.1
	var to: Vector3 = facing - at
	player.camera.yaw = atan2(-to.x, -to.z)
	player.camera.pitch = deg_to_rad(-10.0)


## Stops the brain choosing, so only the forced move plays.
func _silence(boss: Skarn) -> void:
	var none: Array[BossMoveData] = []
	boss.brain.active_moves = none


func _force(boss: Skarn, move_id: StringName) -> void:
	boss.state_machine.transition_to(&"Idle")
	boss.current_move = load(MOVE_PATH % move_id) as BossMoveData
	boss.state_machine.transition_to(&"Attack")


func _frames(count: int) -> void:
	await game.call(&"_frames", count)


func _until(done: Callable, what: String) -> void:
	await game.call(&"_until", done, what)


func _report(boss: Skarn) -> void:
	var lanes: Array[Node] = game.get_tree().get_nodes_in_group(LaneTelegraph.GROUP)
	print(
		(
			"Act2Shots: state=%s phase=%d runner=%s move=%s lanes=%s javelins=%d hp=%.0f"
			% [
				boss.state_machine.current_state_name,
				boss.phase_controller.phase,
				AttackRunner.Phase.keys()[boss.runner.phase],
				boss.current_move.id if boss.current_move != null else &"-",
				lanes.map(func(n: Node) -> int: return (n as LaneTelegraph).lane_count()),
				boss.javelins.active_javelins().size(),
				boss.health.current
			]
		)
	)


func _freeze() -> void:
	(Engine.get_main_loop() as SceneTree).paused = true
