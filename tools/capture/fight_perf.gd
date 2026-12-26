extends Node
## Logs a full real on-foot fight on a LIVE Vulkan display: Grukk (`--act 1`, FightBot) or
## Skarn (`--act 2`, BriarBot).
## Exits non-zero, so a run cannot pass by accident, when the adapter is a software renderer
## (EXIT_SOFTWARE), the fight is not won (EXIT_INCOMPLETE) or the log cannot be written.
## Vsync is disabled and Engine.max_fps cleared, so per-frame samples measure raw throughput.
## factor 1 is real time; a >1 factor only shortens the wall-clock run (game time is sped up),
## every sample is still one real rendered frame, but the extra physics work makes those
## numbers smoke-only: acceptance measurements always use factor 1.

const SEED: int = 20261126
const BRIAR_SEED: int = 101
const DEFAULT_FACTOR: float = 1.0
const MAX_SECONDS: float = 300.0
const WARMUP_SECONDS: float = 3.0
const EXIT_SOFTWARE: int = 4
const EXIT_INCOMPLETE: int = 5
const EXIT_WRITE_FAILED: int = 6
const SETTINGS_PATH: String = "user://fight_perf_settings.cfg"

const PerfSummary: Script = preload("res://tools/capture/perf_summary.gd")

var _level: RootfallHollow = null
var _bot: FightBot = null
## Act II only; exactly one of the two bots drives a run.
var _briar_bot: BriarBot = null
var _act: int = 1
var _out: String = ""
var _tier: String = "dev"
var _factor: float = DEFAULT_FACTOR
var _lines: PackedStringArray = PackedStringArray()
var _frame_times: Array[float] = []
var _sample_start_usec: int = 0
var _started_usec: int = 0
var _last_frame_usec: int = 0
var _frames: int = 0


func _ready() -> void:
	_parse_args()
	var adapter: String = RenderingServer.get_video_adapter_name()
	if PerfSummary.is_software_adapter(adapter, RenderingServer.get_video_adapter_type()):
		push_error("fight_perf.gd: '%s' is a software renderer, not perf evidence" % adapter)
		get_tree().quit(EXIT_SOFTWARE)
		return
	var tier_value: int = Settings.TIER_DEV if _tier == "dev" else Settings.TIER_HIGH
	_uncap_render_rate()
	# Pin the tier through the same Settings path the real game uses (no parallel plumbing).
	Settings.discard_test_config(SETTINGS_PATH)
	Settings.configure_for_tests(SETTINGS_PATH)
	var settings: Settings = Settings.new()
	settings.quality_tier = tier_value
	settings.save()
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	GameState.clear()
	BotClock.fast_forward(_factor)
	var packed: PackedScene = load("res://main.tscn") as PackedScene
	var game: GameFlow = packed.instantiate() as GameFlow
	viewport.add_child(game)
	if _act == 2:
		game.start_act_two()
	else:
		game.start_new_game()
	_uncap_render_rate()
	_level = game.level() as RootfallHollow
	await _wait_for_navigation()
	var run_seed: int = BRIAR_SEED if _act == 2 else SEED
	seed(run_seed)
	_level.boss.brain.set_seed(run_seed)
	if _act == 2:
		_briar_bot = BriarBot.new(_level as BriarHollow, BriarBot.Plan.ON_FOOT)
		_level.add_child(_briar_bot)
	else:
		_bot = FightBot.new(_level, FightBot.Plan.ON_FOOT)
		_level.add_child(_bot)
	var now: int = Time.get_ticks_usec()
	_started_usec = now
	_sample_start_usec = now
	_last_frame_usec = now
	_lines.append(
		(
			"seed=%d tier=%s factor=%.1f vsync=off adapter=%s physics_tps=%d viewport=1280x720"
			% [run_seed, _tier, _factor, adapter, Engine.physics_ticks_per_second]
		)
	)
	_lines.append(
		(
			"t_real_s,fps,draw_calls,primitives,process_ms,physics_ms,"
			+ "boss_hp,boss_phase,bot_stage,hits_melee,hits_arrow"
		)
	)


func _parse_args() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		var arg: String = args[i]
		if arg == "--out" and i + 1 < args.size():
			i += 1
			_out = args[i]
		elif arg == "--act" and i + 1 < args.size():
			i += 1
			_act = 2 if args[i] == "2" else 1
		elif arg == "--tier" and i + 1 < args.size():
			i += 1
			if args[i] == "dev" or args[i] == "high":
				_tier = args[i]
		elif arg == "--factor" and i + 1 < args.size():
			i += 1
			_factor = maxf(float(args[i]), 0.01)
		i += 1
	_out = PerfSummary.log_path(_act, _tier, _out)


func _uncap_render_rate() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0.0


func _wait_for_navigation() -> void:
	var map: RID = _level.get_world_3d().navigation_map
	get_tree().paused = true
	NavigationServer3D.map_set_use_async_iterations(map, false)
	for _frame: int in range(240):
		await get_tree().physics_frame
		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			map, _level.player.global_position, _level.boss.global_position, true
		)
		if not path.is_empty():
			break
	get_tree().paused = false


func _process(_delta: float) -> void:
	if _started_usec == 0:
		return
	var now: int = Time.get_ticks_usec()
	var elapsed: float = float(now - _started_usec) / 1000000.0
	var sample: float = float(now - _sample_start_usec) / 1000000.0
	var frame_time: float = float(now - _last_frame_usec) / 1000000.0
	_last_frame_usec = now
	# Shader compilation at first sight of the arena is not a steady-state perf dip.
	if elapsed >= WARMUP_SECONDS and frame_time > 0.0:
		_frame_times.append(frame_time)
	_frames += 1
	if sample >= 1.0:
		_lines.append(_row(elapsed, _frames / sample))
		_sample_start_usec = now
		_frames = 0
	var boss_dead: bool = _level.boss.health.is_dead()
	var timed_out: bool = elapsed > MAX_SECONDS
	if boss_dead or timed_out or _bot_done() or _bot_deaths() > 0:
		_started_usec = 0
		var outcome: String = PerfSummary.outcome(boss_dead, _bot_deaths(), timed_out)
		_lines.append(_row(elapsed, _frames / maxf(sample, 0.001)))
		_lines.append("outcome=%s" % outcome)
		_lines.append(PerfSummary.summary_line(_tier, PerfSummary.summarize(_frame_times)))
		if not _write():
			get_tree().quit(EXIT_WRITE_FAILED)
			return
		if outcome != "victory":
			push_error("fight_perf.gd: %s after %.1f s; not a full fight" % [outcome, elapsed])
		get_tree().quit(0 if outcome == "victory" else EXIT_INCOMPLETE)


func _bot_done() -> bool:
	if _act == 2:
		return _briar_bot.stage == BriarBot.Stage.DONE
	return _bot.stage == FightBot.Stage.DONE


func _bot_deaths() -> int:
	return _briar_bot.deaths if _act == 2 else int(_level.player.health.is_dead())


func _hits() -> Dictionary:
	return _briar_bot.hits if _act == 2 else _bot.hits


func _row(elapsed: float, fps: float) -> String:
	return (
		"%.1f,%.1f,%d,%d,%.2f,%.2f,%.0f,%d,%d,%d,%d"
		% [
			elapsed,
			fps,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			_level.boss.health.current,
			_level.boss.phase_controller.phase,
			_briar_bot.stage if _act == 2 else _bot.stage,
			_hits()[&"melee"],
			_hits()[&"arrow"]
		]
	)


func _write() -> bool:
	BotClock.restore()
	Settings.configure_for_tests(Settings.DEFAULT_PATH)
	Settings.discard_test_config(SETTINGS_PATH)
	var dir: String = _out.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var file: FileAccess = FileAccess.open(_out, FileAccess.WRITE)
	if file == null:
		push_error("fight_perf.gd: cannot write %s" % _out)
		return false
	for line: String in _lines:
		file.store_line(line)
	file.close()
	print("fight_perf.gd: wrote %s (%d frames)" % [_out, _frame_times.size()])
	return true
