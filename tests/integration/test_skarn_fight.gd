extends GutTest
## Act II gate: headless [BriarBot] fights through the real game, Briar Hollow and Skarn.
## Deterministic and fast-forwarded like `test_bot_fight.gd`. `BOT_SEED=<n>` runs another
## seed; the duration gates apply to every seed, and a non-integer value fails.

const MAIN: PackedScene = preload("res://main.tscn")
const SEED: int = 101
const GAME_FRAMES: int = 600 * 60
const WALL_BUDGET_MS: int = 180000
const JOLT_JOB_POOL_TEXT: String = "Jolt Physics job system exceeded the maximum number of jobs"

var _main: GameFlow = null
var _level: BriarHollow = null
var _bot: BriarBot = null
var _seed: int = SEED


func before_each() -> void:
	GameState.clear()
	var override: String = OS.get_environment("BOT_SEED")
	if not override.is_empty() and not override.is_valid_int():
		fail_test("BOT_SEED must be an integer, got '%s'" % override)
	_seed = override.to_int() if override.is_valid_int() else SEED
	BotClock.fast_forward()
	_main = MAIN.instantiate() as GameFlow
	add_child(_main)
	_main.start_act_two()
	_level = _main.level() as BriarHollow
	await _wait_for_navigation()


func after_each() -> void:
	BotInput.release_all()
	BotClock.restore()
	if is_instance_valid(_main):
		_main.free()
	_main = null
	_level = null
	_bot = null
	get_tree().paused = false
	GameState.clear()


func _wait_for_navigation() -> void:
	var map: RID = _level.get_world_3d().navigation_map
	get_tree().paused = true
	NavigationServer3D.map_set_use_async_iterations(map, false)
	var goal: Vector3 = BriarLayout.ARENA_CENTER
	for _frame: int in range(240):
		await get_tree().physics_frame
		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			map, _level.player.global_position, goal, true
		)
		if not path.is_empty() and Vector2(path[-1].x - goal.x, path[-1].z - goal.z).length() < 2.0:
			get_tree().paused = false
			return
	get_tree().paused = false
	fail_test("the Briar Hollow navmesh never reached the map")


func _start_bot(plan: BriarBot.Plan) -> void:
	BriarBot.seed_fight(_level, _seed)
	_bot = BriarBot.new(_level, plan)
	_level.add_child(_bot)


func _run_until(done: Callable) -> bool:
	var started: int = Time.get_ticks_msec()
	for _frame: int in range(GAME_FRAMES):
		await get_tree().physics_frame
		if done.call():
			return true
		if Time.get_ticks_msec() - started > WALL_BUDGET_MS:
			fail_test("wall-clock budget exceeded%s" % _story())
			return false
	return false


func _story() -> String:
	return (
		"\n%s\nstage %s, boss hp %.0f, player hp %.0f at %s, %s"
		% [
			"\n".join(_bot.journal),
			BriarBot.Stage.keys()[_bot.stage],
			_level.boss.health.current,
			_level.player.health.current,
			_level.player.global_position,
			_bot.summary_line()
		]
	)


func _acknowledge_expected_engine_warnings() -> void:
	for err: GutTrackedError in get_errors():
		if err.contains_text(JOLT_JOB_POOL_TEXT):
			err.handled = true


func _fight(plan: BriarBot.Plan, low: float, high: float) -> void:
	_start_bot(plan)
	var finished: bool = await _run_until(func() -> bool: return _bot.stage == BriarBot.Stage.DONE)
	print("seed=%d %s" % [_seed, _bot.summary_line()])
	assert_true(finished, "the fight ended within budget" + _story())
	assert_true(_level.boss.health.is_dead(), "Skarn is defeated" + _story())
	assert_eq(_bot.max_phase, 2, "the fight reached phase 2")
	assert_eq(_bot.deaths, 0, "the bot never died")
	assert_eq(_main.state_name(), &"victory")
	assert_false(_level.fog_gate.is_sealed(), "the arena reopens")
	assert_between(_bot.fight_time(), low, high, _bot.summary_line())
	_acknowledge_expected_engine_warnings()


func test_on_foot_approach_and_skarn_victory() -> void:
	await _fight(BriarBot.Plan.ON_FOOT, 90.0, 240.0)
	assert_true(_bot.vanguard_cleared, "the vanguard was cleared on the way")
	var player: Player = _level.player
	assert_true(
		_bot.flask_uses > 0 or player.health.current > player.health.max_health * 0.45,
		"sipped when low, or finished cleanly: " + _bot.summary_line()
	)


## The clean fights above never drop low, so the sip branch gets its own proof.
func test_bot_sips_the_flask_below_45_percent() -> void:
	_start_bot(BriarBot.Plan.ON_FOOT)
	var fighting := func() -> bool: return _bot.stage == BriarBot.Stage.FIGHT
	assert_true(await _run_until(fighting), "reached the arena" + _story())
	var player: Player = _level.player
	player.health.take_damage(player.health.current - 30.0)
	var healed := func() -> bool: return player.health.current > 30.0
	assert_true(await _run_until(healed), "a sip landed" + _story())
	assert_gt(_bot.flask_uses, 0)
	_acknowledge_expected_engine_warnings()


func test_mounted_skarn_victory() -> void:
	await _fight(BriarBot.Plan.MOUNTED, 60.0, 200.0)
	assert_gt(_bot.hits[&"mounted_arrow"], 0, "arrows from the saddle landed")
	assert_gt(_bot.hits[&"volley_pounce"], 0, "a pounce punished a volley: " + _story())


func test_an_arrow_counts_by_the_saddle_at_launch_not_at_impact() -> void:
	_start_bot(BriarBot.Plan.ON_FOOT)
	await get_tree().physics_frame
	var player: Player = _level.player
	assert_true(player.bow.begin_draw())
	var arrow: Arrow = player.bow.fire(player, player.global_position + Vector3.UP, Vector3.FORWARD)
	var info := DamageInfo.from_attack(arrow.hitbox.attack, player, &"player")
	info.damage_type = &"arrow"
	player.mount = _level.mount
	_bot.call(&"_on_boss_hit", info)
	player.mount = null
	assert_eq(_bot.hits[&"arrow"], 1, "loosed on foot")
	assert_eq(_bot.hits[&"mounted_arrow"], 0)


func test_idle_death_respawns_in_briar_hollow_and_resets_skarn() -> void:
	_start_bot(BriarBot.Plan.IDLE)
	var standing := func() -> bool: return _bot.stage == BriarBot.Stage.STAND
	assert_true(await _run_until(standing), "stood idle in the arena" + _story())
	assert_true(_level.boss.engaged, "Skarn engaged the idle player")
	assert_gte(_bot.engaged_at, 0.0, "the fight clock started")
	var died: bool = await _run_until(func() -> bool: return _main.state_name() == &"dead")
	print("seed=%d %s" % [_seed, _bot.summary_line()])
	assert_true(died, "Skarn killed the idle player" + _story())
	assert_lt(_bot.fight_time(), 40.0, "death comes quickly" + _story())
	assert_eq(_bot.deaths, 1)
	var player: Player = _level.player
	var boss: BossBase = _level.boss
	var ring := _level.get_node("ForwardCheckpoint") as Checkpoint
	assert_eq(GameState.checkpoint, ring)

	(_main.current_menu() as MenuScreen).first_button().pressed.emit()
	await get_tree().physics_frame
	assert_eq(_main.state_name(), &"playing")
	assert_eq(_main.level(), _level, "still in Briar Hollow")
	assert_eq(player.health.current, player.health.max_health)
	var offset: Vector3 = player.global_position - ring.global_position
	assert_lt(Vector2(offset.x, offset.z).length(), 0.5, "back at the forward ring")
	assert_eq(boss.health.current, boss.health.max_health)
	assert_eq(boss.phase_controller.phase, 1)
	assert_false(boss.engaged)
	assert_false(_level.fog_gate.is_engaged())
	assert_false(_level.fog_gate.is_sealed())
	var spawn: Node3D = _level.fog_gate.get_node("BossSpawn") as Node3D
	assert_lt(boss.global_position.distance_to(spawn.global_position), 0.5)
	_acknowledge_expected_engine_warnings()
