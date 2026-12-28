extends Node
## A real on-foot fight in the browser (`?fight=1&act=1` Grukk, `act=2` Skarn), timed by the
## wall clock. Every rendered frame after the boot warmup and [constant WARMUP_SECONDS] of
## fighting is kept; `window.__grBench` carries `status`, the latest `row` and the `report`.

const SEED: int = 20261126
const BRIAR_SEED: int = 101
## The browser bot needs about 260 s on Act I and is not frame-rate deterministic.
const MAX_SECONDS: float = 480.0
const WARMUP_SECONDS: float = 3.0
const SETTINGS_PATH: String = "user://web_bench_settings.cfg"
const GAME_SCENE: PackedScene = preload("res://main.tscn")
const PerfSummary: Script = preload("res://tools/capture/perf_summary.gd")
const WebBoot := preload("res://tools/web_bench/web_boot.gd")
const FrameStats := preload("res://tools/web_bench/frame_stats.gd")
const BuildStamp := preload("res://tools/web_bench/build_stamp.gd")

var _level: RootfallHollow = null
var _bot: FightBot = null
## Act II only; exactly one of the two bots drives a run.
var _briar_bot: BriarBot = null
var _act: int = 1
var _bench: JavaScriptObject = null
var _lines: PackedStringArray = PackedStringArray()
var _frame_ms: Array[float] = []
var _window_ms: float = 0.0
var _window_frames: int = 0
## The boss loop heard during the fight and how many sounds were in WebAudio before it.
var _boss_loop: String = "none"
var _sounds_registered: int = 0
## Each one-shot heard during the fight, with its stream length in seconds.
var _sfx_played: Dictionary[String, float] = {}
var _started_usec: int = 0
var _last_usec: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_act = 2 if WebBoot.query("act") == "2" else 1
	if OS.has_feature("web"):
		_bench = JavaScriptBridge.create_object("Object")
		var window: JavaScriptObject = JavaScriptBridge.get_interface("window")
		window.__grBench = _bench
	_publish("status", "booting")
	Settings.discard_test_config(SETTINGS_PATH)
	Settings.configure_for_tests(SETTINGS_PATH)
	var settings: Settings = Settings.new()
	settings.quality_tier = Settings.TIER_DEV
	settings.save()
	GameState.clear()
	var game: GameFlow = GAME_SCENE.instantiate() as GameFlow
	game.show_first_run_tutorial = false
	add_child(game)
	await _wait_for_warmup(game)
	_count_registered_sounds()
	_publish("status", "fighting")
	if _act == 2:
		game.start_act_two()
	else:
		game.start_new_game()
	_uncap_render_rate()
	_level = game.level() as RootfallHollow
	await _wait_for_navigation()
	_start_bot()
	_started_usec = Time.get_ticks_usec()
	_last_usec = _started_usec
	_lines.append(
		(
			"run act=%d seed=%d adapter=%s viewport=%s"
			% [
				_act,
				_run_seed(),
				RenderingServer.get_video_adapter_name(),
				get_viewport().get_visible_rect().size
			]
		)
	)
	_lines.append("row,t_s,fps,worst_ms,draw_calls,process_ms,physics_ms,boss_hp,boss_phase,stage")


func _process(_delta: float) -> void:
	if _started_usec == 0:
		return
	var now: int = Time.get_ticks_usec()
	var elapsed: float = float(now - _started_usec) / 1000000.0
	var delta_ms: float = float(now - _last_usec) / 1000.0
	_last_usec = now
	_note_boss_loop()
	_note_sfx()
	if elapsed >= WARMUP_SECONDS:
		_record(elapsed, delta_ms)
	var boss_dead: bool = _level.boss.health.is_dead()
	var timed_out: bool = elapsed > MAX_SECONDS
	if boss_dead or timed_out or _bot_done() or _bot_deaths() > 0:
		_started_usec = 0
		_finish(PerfSummary.outcome(boss_dead, _bot_deaths(), timed_out))


func _publish(key: String, value: String) -> void:
	if _bench != null:
		_bench.set(key, value)


## The game warms its shaders once at boot; the fight starts after that, like a player's.
func _wait_for_warmup(game: GameFlow) -> void:
	var warmup: Object = game.get(&"web_warmup")
	if warmup != null and not warmup.get(&"is_done"):
		await Signal(warmup, &"finished")


## Taken before the fight starts, so a first play cannot have registered anything.
func _count_registered_sounds() -> void:
	for path: String in WebWarmup.sound_paths():
		if AudioServer.is_stream_registered_as_sample(load(path) as AudioStream):
			_sounds_registered += 1


func _note_boss_loop() -> void:
	var player: AudioStreamPlayer = MusicDirector.boss_player()
	if player.playing:
		_boss_loop = player.stream.resource_path.get_file()


func _note_sfx() -> void:
	for node: Node in SFX.get_children():
		var player := node as AudioStreamPlayer
		if player != null and player.playing:
			_sfx_played[String(player.name)] = player.stream.get_length()


func _sfx_summary() -> String:
	var cues: Array = _sfx_played.keys()
	cues.sort()
	var parts: PackedStringArray = PackedStringArray()
	for cue: String in cues:
		parts.append("%s:%.4f" % [cue, _sfx_played[cue]])
	return " ".join(parts)


func _uncap_render_rate() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0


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


func _start_bot() -> void:
	if _act == 2:
		BriarBot.seed_fight(_level as BriarHollow, BRIAR_SEED)
		_briar_bot = BriarBot.new(_level as BriarHollow, BriarBot.Plan.ON_FOOT)
		_level.add_child(_briar_bot)
	else:
		seed(SEED)
		_level.boss.brain.set_seed(SEED)
		_bot = FightBot.new(_level, FightBot.Plan.ON_FOOT)
		_level.add_child(_bot)


func _run_seed() -> int:
	return BRIAR_SEED if _act == 2 else SEED


func _record(elapsed: float, delta_ms: float) -> void:
	_frame_ms.append(delta_ms)
	_window_ms += delta_ms
	_window_frames += 1
	if delta_ms > 50.0:
		_lines.append("slow,%.2f,%.1f,stage=%d" % [elapsed, delta_ms, _stage()])
	if _window_ms < 1000.0:
		return
	var fps: float = _window_frames * 1000.0 / _window_ms
	var worst: float = 0.0
	for index: int in range(_frame_ms.size() - _window_frames, _frame_ms.size()):
		worst = maxf(worst, _frame_ms[index])
	var row: String = (
		"row,%.1f,%.1f,%.1f,%d,%.2f,%.2f,%.0f,%d,%d"
		% [
			elapsed,
			fps,
			worst,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			_level.boss.health.current,
			_level.boss.phase_controller.phase,
			_stage()
		]
	)
	_lines.append(row)
	_publish("row", row)
	_window_ms = 0.0
	_window_frames = 0


func _finish(outcome: String) -> void:
	var min_1s: float = FrameStats.min_one_second_fps(_frame_ms)
	var sorted: Array[float] = _frame_ms.duplicate()
	sorted.sort()
	var count: int = sorted.size()
	var median: float = 0.0
	var p95: float = 0.0
	var worst: float = 0.0
	if count > 0:
		median = 1000.0 / sorted[floori(count * 0.5)]
		p95 = 1000.0 / sorted[clampi(ceili(count * 0.95) - 1, 0, count - 1)]
		worst = sorted[count - 1]
	var over_50: int = sorted.filter(func(ms: float) -> bool: return ms > 50.0).size()
	var over_100: int = sorted.filter(func(ms: float) -> bool: return ms > 100.0).size()
	_lines.append("act=%d" % _act)
	_lines.append("build_commit=%s" % BuildStamp.COMMIT)
	_lines.append("outcome=%s" % outcome)
	_lines.append("frames=%d" % count)
	_lines.append("median_fps=%s" % FrameStats.floor_2(median))
	_lines.append("p5_fps=%s" % FrameStats.floor_2(p95))
	_lines.append("min_1s_fps=%s" % FrameStats.floor_2(min_1s))
	_lines.append("sounds_registered=%d/%d" % [_sounds_registered, WebWarmup.sound_paths().size()])
	_lines.append("boss_loop_played=%s" % _boss_loop)
	_lines.append("sfx_played=%s" % _sfx_summary())
	_lines.append("max_frame_ms=%.2f" % worst)
	_lines.append("frames_gt_50ms=%d" % over_50)
	_lines.append("frames_gt_100ms=%d" % over_100)
	_publish("report", "\n".join(_lines))
	_publish("status", "done")


func _stage() -> int:
	return _briar_bot.stage if _act == 2 else _bot.stage


func _bot_done() -> bool:
	if _act == 2:
		return _briar_bot.stage == BriarBot.Stage.DONE
	return _bot.stage == FightBot.Stage.DONE


func _bot_deaths() -> int:
	return _briar_bot.deaths if _act == 2 else int(_level.player.health.is_dead())
