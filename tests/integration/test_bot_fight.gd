extends GutTest
## MVP gate: headless bot fights through the real game. `main.tscn` starts a new game, which
## loads Rootfall Hollow with the real player, camera, cat and Grukk; a [FightBot] plays it
## through the named InputMap actions only.
##
## Determinism and speed: every RNG the fight uses (the global one and Grukk's brain) is
## seeded with [constant SEED], every gameplay timer runs in the physics tick, and the bot loop
## steps a fixed number of physics frames, so a run is a pure function of the seed. [BotClock]
## fast-forwards the engine 16x (time scale plus a 16x physics tick rate, so every step is still
## 1/60 s of game time). [constant GAME_FRAMES] is the normal terminator; the wall-clock budget
## is only a safety net and fails the test loudly when hit. The clock is restored in
## `after_each`.

const MAIN: PackedScene = preload("res://main.tscn")
const SEED: int = 20261126
## Physics frames (1/60 s of game time each) a whole run (rest, approach, fight) may take.
const GAME_FRAMES: int = 900 * 60
## Wall-clock milliseconds a single run may take before it is failed as too slow.
const WALL_BUDGET_MS: int = 120000
## Jolt's fixed job pool can saturate on a loaded host.  Godot logs a warning
## that GUT records as an engine error, though the deterministic fight below is
## unaffected.  Only this exact message is acknowledged; every other unexpected
## error still fails the test.
const JOLT_JOB_POOL_TEXT: String = "Jolt Physics job system exceeded the maximum number of jobs"

var _main: GameFlow = null
var _level: RootfallHollow = null
var _bot: FightBot = null
var _seed: int = SEED


func before_each() -> void:
	GameState.clear()
	var override: String = OS.get_environment("BOT_SEED")
	_seed = override.to_int() if override.is_valid_int() else SEED
	BotClock.fast_forward()
	_main = MAIN.instantiate() as GameFlow
	add_child(_main)
	_main.start_new_game()
	_level = _main.level() as RootfallHollow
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


## Waits until the baked navmesh is really in the map: a path from the player reaches Grukk.
## Map syncs are made synchronous first, so the bot's first path query never races a worker
## thread, and the game is paused meanwhile, so however many frames the sync takes, the fight
## starts from the same state (the cat's idle cycle, for one). Fails if the navmesh never
## arrives.
func _wait_for_navigation() -> void:
	var map: RID = _level.get_world_3d().navigation_map
	get_tree().paused = true
	NavigationServer3D.map_set_use_async_iterations(map, false)
	var goal: Vector3 = _level.boss.global_position
	for _frame: int in range(240):
		await get_tree().physics_frame
		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			map, _level.player.global_position, goal, true
		)
		if not path.is_empty() and Vector2(path[-1].x - goal.x, path[-1].z - goal.z).length() < 2.0:
			get_tree().paused = false
			return
	get_tree().paused = false
	fail_test("the Rootfall Hollow navmesh never reached the map")


## Seeds every RNG the fight uses, then hands the controls to a [FightBot].
func _start_bot(plan: FightBot.Plan) -> void:
	seed(_seed)
	_level.boss.brain.set_seed(_seed)
	# Every mob has its own RNG, randomly seeded at spawn: seed each one too, or their move
	# picks and strafe direction differ from run to run.
	var mob_seed: int = _seed
	for spot: EncounterSpot in _spots():
		for mob: MobBase in spot.mobs:
			mob_seed += 1
			mob.brain.set_seed(mob_seed)
	_bot = FightBot.new(_level, plan)
	_bot.metrics.run_seed = _seed
	_level.add_child(_bot)


## Steps physics until `done` returns true or [constant GAME_FRAMES] run out. Returns whether
## it finished. Exceeding the wall-clock budget is a test failure, never a silent stop.
func _run_until(done: Callable) -> bool:
	var started: int = Time.get_ticks_msec()
	for _frame: int in range(GAME_FRAMES):
		await get_tree().physics_frame
		if done.call():
			return true
		if Time.get_ticks_msec() - started > WALL_BUDGET_MS:
			fail_test("wall-clock safety budget of %d ms exceeded%s" % [WALL_BUDGET_MS, _story()])
			return false
	return false


func _story() -> String:
	var boss: BossBase = _level.boss
	return (
		(
			"\n%s\n%.0f game s: boss hp %.0f/%.0f phase %d, player hp %.0f, hits %s, dodges %d,"
			+ " arrows %d, pounces %d"
		)
		% [
			"\n".join(_bot.journal),
			_bot.game_time,
			boss.health.current,
			boss.health.max_health,
			boss.phase_controller.phase,
			_level.player.health.current,
			_bot.hits,
			_bot.dodges,
			_bot.arrows_fired,
			_bot.pounces,
		]
	)


## Prints exactly one metrics line per run, for `docs/balance.md` and CI logs.
func _report_metrics() -> void:
	print(_bot.metrics.summary_line())


## GUT inspects tracked errors after the test body returns, so acknowledge the
## known Jolt warning at the very end of each fight.  Errors are matched by
## text only: an unrelated engine error is left unhandled and still fails.
func _acknowledge_expected_engine_warnings() -> void:
	for err: GutTrackedError in get_errors():
		if err.contains_text(JOLT_JOB_POOL_TEXT):
			err.handled = true


## Balance ranges are asserted on the committed default seed. An explicit `BOT_SEED`
## run is a measurement pass over another seed, so it skips these default-seed gates.
func _assert_duration(low: float, high: float, label: String) -> void:
	if OS.get_environment("BOT_SEED") != "":
		return
	var m: FightMetrics = _bot.metrics
	assert_between(m.duration(), low, high, "%s: %s" % [label, m.summary_line()])


func _assert_victory() -> void:
	var boss: BossBase = _level.boss
	assert_true(boss.health.is_dead(), "Grukk is defeated" + _story())
	assert_true(boss.defeated, "the real death path latched the defeat")
	assert_eq(boss.phase_controller.phase, 2, "the fight went through phase 2")
	assert_eq(_main.state_name(), &"victory", "the flow reached the victory screen")
	assert_true(GameState.is_won())
	assert_false(_level.player.health.is_dead(), "the bot survived")
	assert_false(_level.fog_gate.is_sealed(), "the arena reopens after the defeat")


func test_on_foot_bot_defeats_grukk() -> void:
	_start_bot(FightBot.Plan.ON_FOOT)
	watch_signals(EventBus)
	var finished: bool = await _run_until(func() -> bool: return _bot.stage == FightBot.Stage.DONE)
	_report_metrics()
	assert_true(finished, "the fight ended within budget" + _story())
	_assert_duration(60.0, 300.0, "on-foot duration")
	_assert_victory()
	assert_signal_emitted(EventBus, "boss_engaged")
	assert_signal_emitted(EventBus, "boss_defeated")
	assert_gt(_bot.hits[&"melee"], 0, "melee landed")
	assert_gt(_bot.hits[&"arrow"], 0, "arrows landed")
	assert_gt(_bot.dodges, 0, "telegraphed moves were dodged")
	_acknowledge_expected_engine_warnings()


func test_mounted_bot_defeats_grukk() -> void:
	_start_bot(FightBot.Plan.MOUNTED)
	var finished: bool = await _run_until(func() -> bool: return _bot.stage == FightBot.Stage.DONE)
	_report_metrics()
	assert_true(finished, "the fight ended within budget" + _story())
	_assert_duration(60.0, 240.0, "mounted duration")
	_assert_victory()
	assert_gt(_bot.mounts, 0, "the bot called and mounted the cat")
	assert_gt(_bot.hits[&"pounce"], 0, "pounces landed")
	assert_gt(_bot.hits[&"mounted_arrow"], 0, "arrows from the saddle landed")
	_acknowledge_expected_engine_warnings()


func test_idle_bot_dies_and_respawns_at_the_checkpoint_with_grukk_reset() -> void:
	_start_bot(FightBot.Plan.IDLE)
	var player: Player = _level.player
	var boss: BossBase = _level.boss
	var died: bool = await _run_until(func() -> bool: return _main.state_name() == &"dead")
	_report_metrics()
	assert_true(died, "Grukk killed the idle player" + _story())
	_assert_duration(15.0, 60.0, "idle death duration")
	assert_true(player.health.is_dead())
	assert_eq(_main.current_menu().title_text(), "YOU WERE SQUASHED")
	var checkpoint: Checkpoint = _level.get_node("Checkpoint") as Checkpoint
	assert_eq(GameState.checkpoint, checkpoint, "the bot rested at the Mushroom Ring")

	# Respawn through the death screen's real button.
	(_main.current_menu() as MenuScreen).first_button().pressed.emit()
	await get_tree().physics_frame
	assert_eq(_main.state_name(), &"playing")
	assert_eq(player.health.current, player.health.max_health, "full HP")
	assert_eq(player.state_machine.current_state_name, &"Idle", "alive again")
	var offset: Vector3 = player.global_position - checkpoint.global_position
	assert_lt(Vector2(offset.x, offset.z).length(), 0.5, "back at the checkpoint")
	assert_eq(boss.health.current, boss.health.max_health, "Grukk at full health")
	assert_eq(boss.phase_controller.phase, 1, "Grukk back in phase 1")
	assert_false(boss.engaged, "Grukk no longer engaged")
	assert_false(boss.defeated)
	assert_false(_level.fog_gate.is_engaged(), "the gate can be engaged again")
	assert_false(_level.fog_gate.is_sealed(), "the arena is open")
	var spawn: Node3D = _level.fog_gate.get_node("BossSpawn") as Node3D
	assert_lt(boss.global_position.distance_to(spawn.global_position), 0.5, "Grukk at his spawn")
	_acknowledge_expected_engine_warnings()


func _spots() -> Array[EncounterSpot]:
	var encounters: Node = _level.find_child("Encounters", true, false)
	var result: Array[EncounterSpot] = []
	if encounters == null:
		return result
	for child: Node in encounters.get_children():
		var spot := child as EncounterSpot
		if spot != null:
			result.append(spot)
	return result


func test_on_foot_bot_clears_approach_encounters() -> void:
	_start_bot(FightBot.Plan.ON_FOOT)
	var finished: bool = await _run_until(func() -> bool: return _bot.stage == FightBot.Stage.DONE)
	_report_metrics()
	assert_true(finished, "the on-foot run ended within budget" + _story())
	var spots: Array[EncounterSpot] = _spots()
	assert_eq(spots.size(), 2)
	for spot: EncounterSpot in spots:
		assert_true(spot.is_cleared(), "%s was cleared" % spot.name)
	_assert_victory()
	# One run teaches all three verbs before the gate: melee and arrow on mobs, plus a mount
	# action on the mounted plan (reported in its own test).
	assert_gt(_bot.mob_hits.get(&"melee", 0), 0, "a melee hit landed on a mob" + _story())
	assert_gt(_bot.mob_hits.get(&"mob_arrow", 0), 0, "an arrow landed on a mob" + _story())
	# The pair fight must respect telegraphs, not trade blows: the fight journal records a
	# dodge tap between engaging Spot 5 and clearing it.
	var pair_dodges: bool = false
	var pair_kited: bool = false
	var in_pair: bool = false
	for line: String in _bot.journal:
		if line.contains("encounter EncounterSpot5 engaged"):
			in_pair = true
		elif in_pair and line.contains("encounter bow phase"):
			pair_kited = true
		elif in_pair and line.contains("dodged"):
			pair_dodges = true
		elif in_pair and line.contains("encounter done"):
			break
	assert_true(pair_dodges, "pair mob telegraphs were dodged before the boss" + _story())
	assert_false(
		pair_kited, "pair fight never enters the bow/kite phase, even after one mob dies" + _story()
	)
	assert_gt(_bot.approach_combat_time, 0.0, "approach included combat")
	print(
		(
			"APPROACH on_foot: %.1fs, combat %.1fs (%.1f%%), mode %s"
			% [
				_bot.approach_time,
				_bot.approach_combat_time,
				100.0 * _bot.approach_combat_time / maxf(_bot.approach_time, 0.001),
				_bot.encounter_mode
			]
		)
	)
	_acknowledge_expected_engine_warnings()


func test_idle_bot_does_not_clear_encounters_and_respawns() -> void:
	_start_bot(FightBot.Plan.IDLE)
	var died: bool = await _run_until(func() -> bool: return _main.state_name() == &"dead")
	_report_metrics()
	assert_true(died, "the idle bot died" + _story())
	var spots: Array[EncounterSpot] = _spots()
	assert_eq(spots.size(), 2)
	for spot: EncounterSpot in spots:
		assert_false(spot.is_cleared(), "%s was never cleared by the idle bot" % spot.name)

	(_main.current_menu() as MenuScreen).first_button().pressed.emit()
	await get_tree().physics_frame
	for spot: EncounterSpot in spots:
		assert_false(spot.is_cleared(), "%s stays uncleared after respawn" % spot.name)
		assert_gte(spot.mobs.size(), 1, "%s still has its mobs" % spot.name)
		for mob: MobBase in spot.mobs:
			assert_false(mob.health.is_dead(), "the uncleared mob is alive again")
			assert_eq(mob.health.current, mob.health.max_health, "the mob is back at full HP")
			assert_lt(mob.global_position.distance_to(mob.home_position), 0.5, "the mob is home")
	_acknowledge_expected_engine_warnings()


## Unit-level guard for the Jolt de-flake: the acknowledgement helper must
## consume ONLY the known job-pool saturation warning.  An unrelated engine
## error is deliberately left unhandled so GUT still fails a test on a real
## fault.  Synthetic errors are injected through GUT's own tracker, so this
## exercises the exact objects `_is_error_failable` inspects after a test.
func test_engine_warning_acknowledgement_only_consumes_jolt_job_pool() -> void:
	var jolt: GutTrackedError = gut.error_tracker.add_error(
		"jolt_job_system",
		"modules/jolt_physics/spaces/jolt_job_system.cpp",
		123,
		(
			"Jolt Physics job system exceeded the maximum number of jobs."
			+ " Waiting for jobs to become available..."
		),
		"",
		false,
		1,
		[]
	)
	var unrelated: GutTrackedError = gut.error_tracker.add_error(
		"real_fault",
		"res://some/gameplay.gd",
		42,
		"An unrelated engine error that must still fail the test",
		"",
		false,
		1,
		[]
	)
	_acknowledge_expected_engine_warnings()
	assert_true(jolt.handled, "the known Jolt job-pool warning is acknowledged")
	assert_false(unrelated.handled, "an unrelated engine error must still fail the test")
	# This unit test injected the unrelated fault itself; consume it so the
	# synthetic error does not fail this test.
	unrelated.handled = true


func test_bot_stops_turning_when_it_resumes_travel() -> void:
	var pad := BotInput.new()
	var view := _level.player_camera
	pad.begin_tick()
	pad.hold(&"sprint")
	pad.look_towards(Vector3.FORWARD, Vector3(1.0, 0.8, -1.0))
	assert_true(Input.is_action_pressed(&"look_right"))
	assert_true(Input.is_action_pressed(&"look_up"))
	await wait_physics_frames(2)
	pad.begin_tick()
	pad.steer(Vector3.FORWARD, view.get_flat_basis())
	var heading := Vector2(view.yaw, view.pitch)
	await wait_physics_frames(5)
	assert_true(heading.is_equal_approx(Vector2(view.yaw, view.pitch)), "no stale look stick")
	assert_true(Input.is_action_pressed(&"sprint"), "held buttons stay held")
	var move := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	assert_gt(move.length(), 0.9)
