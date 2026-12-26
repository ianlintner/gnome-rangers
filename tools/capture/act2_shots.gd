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
	if bot == null:
		return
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


## The Phase 2 three-lane fan at release: lanes flashing, javelins just out of his hand.
func skarn_javelin_volley() -> void:
	var level: BriarHollow = await _start_act_two()
	var boss: Skarn = level.boss as Skarn
	var player: Player = level.player
	var centre: Vector3 = BriarLayout.ARENA_CENTER
	_stand(player, centre + Vector3(0.0, 0.0, 9.0), centre)
	# The teleport skips the gate's trigger, so cross it by hand: seals shut, Skarn engages.
	level.fog_gate.call(&"_on_body_entered", player)
	if not await _enter_phase_two(boss):
		return
	boss.global_position = centre + Vector3(0.0, 0.0, -5.0)
	boss.look_at(Vector3(player.global_position.x, 0.0, player.global_position.z))
	level.player_camera.lock_target = boss.lock_target
	await _frames(60)
	_force(boss, &"javelin_volley")
	_hold_lanes_on_release(boss)
	var released := func() -> bool: return boss.javelins.active_javelins().size() == 3
	if not await _until(released, "the volley"):
		return
	await _frames(14)  # clear of his body; the held lanes stay
	_report(boss)
	_freeze()


## Phase 2: a lunge broken mid-dash past a mounted ranger, golden stagger ring around Skarn.
func skarn_phase2_lunge() -> void:
	var bot: BriarBot = await _mounted_fight()
	if bot == null:
		return
	var boss: Skarn = bot.boss
	if not await _enter_phase_two(boss):
		return
	var centre: Vector3 = BriarLayout.ARENA_CENTER
	var cat: CatMount = bot.player.mount
	if cat == null:
		_fail("the ranger left the saddle before the lunge")
		return
	cat.global_position = centre + Vector3(3.5, 0.1, 4.0)
	cat.rotation.y = PI * 0.5
	boss.global_position = centre + Vector3(-1.0, 0.0, -3.0)
	boss.look_at(Vector3(centre.x + 1.0, 0.0, centre.z + 4.0))
	bot.level.player_camera.lock_target = boss.lock_target
	await _frames(45)
	_force(boss, &"spear_lunge")
	# The break below cancels the lunge and its lane: keep the lane, to show what was broken.
	_hold_lanes_on_release(boss)
	var dashing := func() -> bool: return boss.runner.phase == AttackRunner.Phase.ACTIVE
	if not await _until(dashing, "the lunge"):
		return
	await _frames(6)
	boss.poise.take_poise_damage(boss.poise.max_poise)
	await _frames(8)
	if bot.player.mount == null or not boss.poise.staggered:
		_fail("the lunge shot needs a mounted ranger and a staggered Skarn")
		return
	_report(boss)
	_freeze()


# --- Shared ----------------------------------------------------------------------------------


func _flow() -> GameFlow:
	return game.get(&"_game") as GameFlow


func _start_act_two() -> BriarHollow:
	var flow: GameFlow = _flow()
	flow.start_act_two()
	var level := flow.level() as BriarHollow
	BriarBot.seed_fight(level, SEED)
	var map: RID = level.get_world_3d().navigation_map
	NavigationServer3D.map_set_use_async_iterations(map, false)
	await _frames(30)
	return level


## Lets a mounted [BriarBot] ride in, then takes its hands off with the ranger in the saddle.
## Null, with the capture marked failed, when it never gets there.
func _mounted_fight() -> BriarBot:
	var level: BriarHollow = await _start_act_two()
	var bot := BriarBot.new(level, BriarBot.Plan.MOUNTED)
	level.add_child(bot)
	# Nothing is captured on the way in, and software frames would eat the wait budget.
	var viewport := _flow().get_viewport() as SubViewport
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	BotClock.fast_forward()
	var arrived: bool = await _until(
		func() -> bool: return bot.stage == BriarBot.Stage.FIGHT and bot.player.mount != null,
		"the mounted bot to reach Skarn"
	)
	bot.stage = BriarBot.Stage.DONE
	bot.release()
	BotClock.restore()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if not arrived:
		return null
	await _frames(20)
	if bot.player.mount == null:
		_fail("the ranger left the saddle")
		return null
	return bot


## Halves Skarn's health and waits out the roar, then stops the brain choosing moves (the phase
## change restores its move list, so this order matters).
func _enter_phase_two(boss: Skarn) -> bool:
	boss.health.take_damage(boss.health.max_health * 0.5)
	var roared := func() -> bool:
		return (
			boss.phase_controller.phase == 2
			and boss.state_machine.current_state_name == &"Approach"
		)
	var done: bool = await _until(roared, "the roar")
	_silence(boss)
	return done


## Copies each lane telegraph, without its script, the moment the hit window opens: the real
## one frees itself on a real-time timer, sooner than a software-rendered frame, even paused.
## Connect after the move starts, so the telegraph's own handler has already lit the lanes.
func _hold_lanes_on_release(boss: Skarn) -> void:
	boss.runner.phase_changed.connect(
		func(_phase: AttackRunner.Phase) -> void:
			var lanes: Array[Node] = game.get_tree().get_nodes_in_group(LaneTelegraph.GROUP)
			for lane: Node in lanes:
				lane.get_parent().add_child(lane.duplicate(0))
			print("Act2Shots: held %d lane telegraph(s)" % lanes.size())
			if lanes.is_empty():
				_fail("no lane telegraph at release"),
		CONNECT_ONE_SHOT
	)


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


## False, with the capture marked failed, when the wait times out.
func _until(done: Callable, what: String) -> bool:
	return await game.call(&"_until", done, what)


func _fail(message: String) -> void:
	push_error("Act2Shots: %s" % message)
	game.set(&"_failed", true)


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
