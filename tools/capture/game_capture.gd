extends Node
## Real-game capture driver: boots `res://main.tscn` in a fixed 1280x720 SubViewport (so output
## is independent of the window manager) and saves one PNG per requested shot.
## Run as a scene (not `-s`) so autoloads exist; needs a real display, never `--headless`.
## Use `tools/capture/game.sh [--shots a,b,...] [--out DIR] [--tier high|dev]`; the tier is
## pinned explicitly (HIGH by default) so a capture never depends on the developer's settings.
##
## Shot registry contract (stable; later tickets only change what is on screen):
##  - [constant SHOTS] maps a shot name to the name of a method on this class. Polish shots
##    delegate the framing to the sibling [PolishShots] helper; the registry stays single.
##  - Every shot method is a coroutine `func _shot_x() -> void` that starts from a freshly booted
##    game (title screen up), drives it until the state it names is on screen, and returns. The
##    driver then waits for the frame to draw and writes `<out>/<shot name>.png`.
##  - To add a shot: add a SHOTS entry and its method. Names are the PNG file names.
## Reaching states uses the headless bot-fight helpers ([FightBot], [BotInput], [BotClock]).

const SIZE: Vector2i = Vector2i(1280, 720)
const MAIN: PackedScene = preload("res://main.tscn")
const DEFAULT_OUT: String = "~/lab/artifacts/playable-sweep/gnome-rangers/next/"
## Wall-clock safety net (ms) for any one "drive until" loop.
const WALL_BUDGET_MS: int = 120000
## Shared scratch config for all shots; removed before each boot and on exit.
const SETTINGS_PATH: String = "user://capture_settings.cfg"
const SHOTS: Dictionary = {
	&"title_backdrop": &"_shot_title_backdrop",
	&"first_run_controls": &"_shot_first_run_controls",
	# GR-READ HUD readability shots.
	&"pause_controls": &"_shot_pause_controls",
	&"rest_prompt": &"_shot_rest_prompt",
	&"whistle_prompt": &"_shot_whistle_prompt",
	&"on_foot_explore": &"_shot_on_foot_explore",
	&"mounted_gallop_gnome": &"_shot_mounted_gallop_gnome",
	&"fog_gate_prompt": &"_shot_fog_gate_prompt",
	&"boss_phase2_hit_sparks": &"_shot_boss_phase2_hit_sparks",
	&"death_world_behind": &"_shot_death_world_behind",
	&"victory": &"_shot_victory",
	# GR-POLISH baseline shots; the framing lives in PolishShots, the registry stays here.
	&"approach_wide": &"_shot_approach_wide",
	&"arena_wide": &"_shot_arena_wide",
	&"cat_mounted_20m": &"_shot_cat_mounted_20m",
	&"floor_bend_0": &"_shot_floor_bend",
	&"floor_bend_1": &"_shot_floor_bend",
	&"floor_bend_2": &"_shot_floor_bend",
	&"slam_telegraph": &"_shot_slam_telegraph",
	&"mounted_rear_idle": &"_shot_mounted_runtime",
	&"mounted_rear_turn": &"_shot_mounted_runtime",
	&"mounted_rear_gallop": &"_shot_mounted_runtime",
	&"mounted_aim": &"_shot_mounted_runtime",
	# GR-ENCOUNTERS visual evidence; framing lives in EncounterShots.
	&"approach_encounter_1": &"_shot_approach_encounter_1",
	&"approach_encounter_2": &"_shot_approach_encounter_2",
}

var _out_dir: String = DEFAULT_OUT
var _tier: int = Settings.TIER_HIGH
## Viewport size in pixels; `--size WxH` overrides the 1280x720 default.
var _size: Vector2i = SIZE
var _requested: Array[StringName] = []
var _polish: PolishShots = null
var _encounters: EncounterShots = null
var _mount_shots: MountShots = null
var _shot_name: StringName = &""
var _viewport: SubViewport = null
var _game: GameFlow = null
var _failed: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		if args[i] == "--out" and i + 1 < args.size():
			i += 1
			_out_dir = args[i]
		elif args[i] == "--shots" and i + 1 < args.size():
			i += 1
			for shot_name: String in args[i].split(",", false):
				_requested.append(StringName(shot_name))
		elif args[i] == "--size" and i + 1 < args.size():
			i += 1
			var parts: PackedStringArray = args[i].split("x")
			if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
				_size = Vector2i(int(parts[0]), int(parts[1]))
		elif args[i] == "--tier" and i + 1 < args.size():
			i += 1
			_tier = Settings.TIER_DEV if args[i] == "dev" else Settings.TIER_HIGH
		i += 1
	if _requested.is_empty():
		for key: StringName in SHOTS.keys():
			_requested.append(key)
	# Expand only a leading '~': literal tildes elsewhere in a path are meaningful.
	if _out_dir.begins_with("~"):
		_out_dir = OS.get_environment("HOME") + _out_dir.substr(1)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_polish = PolishShots.new(self)
	_encounters = EncounterShots.new(self)
	_mount_shots = MountShots.new(self)
	_run()


## Returns the names of requested shots that are not in [constant SHOTS].
static func unknown_shots(names: Array[StringName]) -> Array[StringName]:
	var unknown: Array[StringName] = []
	for shot_name: StringName in names:
		if not SHOTS.has(shot_name):
			unknown.append(shot_name)
	return unknown


func _run() -> void:
	var unknown: Array[StringName] = unknown_shots(_requested)
	if not unknown.is_empty():
		push_error("game_capture.gd: unknown shots %s (known: %s)" % [unknown, SHOTS.keys()])
		get_tree().quit(2)
		return
	for shot_name: StringName in _requested:
		_shot_name = shot_name
		await _boot()
		await call(SHOTS[shot_name] as StringName)
		BotClock.restore()
		await _write(shot_name)
		get_tree().paused = false
		_game.free()
		_game = null
		_viewport.free()
		_viewport = null
		BotInput.release_all()
		if _failed:
			break
	Settings.discard_test_config(SETTINGS_PATH)
	get_tree().quit(1 if _failed else 0)


func _boot() -> void:
	GameState.clear()
	# Isolate capture runs from the developer's real settings file. A clean scratch
	# config means the first-run card shows only when the shot asks for it.
	Settings.discard_test_config(SETTINGS_PATH)
	Settings.configure_for_tests(SETTINGS_PATH)
	var settings := Settings.new()
	settings.quality_tier = _tier
	settings.save()
	_viewport = SubViewport.new()
	_viewport.size = _size
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_game = MAIN.instantiate() as GameFlow
	_game.show_first_run_tutorial = _shot_name == &"first_run_controls"
	_viewport.add_child(_game)
	await _frames(5)


func _frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().physics_frame


func _write(shot_name: StringName) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = _viewport.get_texture().get_image()
	if image == null or image.is_empty():
		push_error("game_capture.gd: no image for %s" % shot_name)
		_failed = true
		return
	var path: String = "%s/%s.png" % [_out_dir, shot_name]
	var err: Error = image.save_png(path)
	if err != OK:
		push_error("game_capture.gd: failed to save %s (error %d)" % [path, err])
		_failed = true
		return
	print("game_capture.gd: wrote %s (%dx%d)" % [path, image.get_width(), image.get_height()])


## Starts a new game and lets the level settle (navmesh ready) so a bot can plan paths.
func _start_game() -> RootfallHollow:
	_game.start_new_game()
	var level := _game.level() as RootfallHollow
	var goal: Vector3 = level.boss.global_position
	var map: RID = level.get_world_3d().navigation_map
	NavigationServer3D.map_set_use_async_iterations(map, false)
	for _i: int in range(240):
		await get_tree().physics_frame
		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			map, level.player.global_position, goal, true
		)
		if not path.is_empty():
			break
	return level


func _start_bot(plan: FightBot.Plan) -> FightBot:
	var level: RootfallHollow = await _start_game()
	seed(20261126)
	level.boss.brain.set_seed(20261126)
	var bot := FightBot.new(level, plan)
	level.add_child(bot)
	BotClock.fast_forward()
	return bot


## Steps physics until `done` returns true; flags a failure when the safety budget is hit.
func _until(done: Callable, what: String) -> bool:
	var started: int = Time.get_ticks_msec()
	while not done.call():
		await get_tree().physics_frame
		if Time.get_ticks_msec() - started > WALL_BUDGET_MS:
			push_error("game_capture.gd: gave up waiting for %s" % what)
			_failed = true
			return false
	return true


## Releases the bot's controls and parks it, so it no longer steers, dismounts or fights.
func _hold_bot(bot: FightBot) -> void:
	bot.stage = FightBot.Stage.DONE
	BotInput.release_all()


# --- Shots ------------------------------------------------------------------------------------


func _shot_title_backdrop() -> void:
	await _frames(30)


func _shot_first_run_controls() -> void:
	# Until the controls card exists this is the first frame after New Game.
	await _start_game()


func _shot_pause_controls() -> void:
	await _start_game()
	await _frames(30)
	_game.pause()
	await _frames(2)
	_game._controls.open_controls(_game, &"paused")
	await _frames(6)


## The player spawns beside the Mushroom Ring checkpoint, so the Rest prompt is live.
func _shot_rest_prompt() -> void:
	var level: RootfallHollow = await _start_game()
	await _frames(60)
	print("game_capture.gd: prompt=%s" % _prompt_text(level))


## Walks the player a short way from camp so Rest drops away and the cat can be whistled.
func _shot_whistle_prompt() -> void:
	var level: RootfallHollow = await _start_game()
	await _frames(30)
	level.player.global_position += Vector3(0.0, 0.0, -14.0)
	await _frames(60)
	print("game_capture.gd: prompt=%s" % _prompt_text(level))


func _prompt_text(_level: Node) -> String:
	var panel: PromptPanel = _game.find_child("PromptPanel", true, false) as PromptPanel
	return "<none>" if panel == null else "%s visible=%s" % [panel.displayed_text(), panel.visible]


func _shot_on_foot_explore() -> void:
	var bot: FightBot = await _start_bot(FightBot.Plan.ON_FOOT)
	await _until(func() -> bool: return bot.stage == FightBot.Stage.TRAVEL, "bot to leave camp")
	await _frames(240)
	BotClock.restore()
	await _frames(2)


func _shot_mounted_gallop_gnome() -> void:
	var bot: FightBot = await _start_bot(FightBot.Plan.MOUNTED)
	await _until(
		func() -> bool:
			return (
				bot.stage == FightBot.Stage.TRAVEL
				and bot.cat.rider == bot.player
				and bot.cat.rider_seated
			),
		"rider to be seated"
	)
	await _frames(180)
	# Freeze the bot (hands off, still in the saddle) so nothing dismounts it before the frame.
	_hold_bot(bot)
	BotClock.restore()
	var player: Player = bot.player
	# Narrow the framing so the seated rider reads as a character, not a speck.
	player.camera.lock_target = null
	player.camera.yaw = bot.cat.rotation.y
	player.camera.pitch = deg_to_rad(-12.0)
	player.camera._base_fov = 45.0
	await _frames(90)
	print(
		(
			(
				"game_capture.gd: mounted: player.mount=%s cat.rider_is_player=%s seated=%s "
				+ "cam_yaw=%.2f cat_yaw=%.2f"
			)
			% [
				player.mount,
				bot.cat.rider == player,
				bot.cat.rider_seated,
				player.camera.yaw,
				bot.cat.rotation.y
			]
		)
	)


func _shot_fog_gate_prompt() -> void:
	var bot: FightBot = await _start_bot(FightBot.Plan.MOUNTED)
	await _until(func() -> bool: return bot.level.fog_gate.is_sealed(), "the fog gate to seal")
	_hold_bot(bot)
	BotClock.restore()
	var gate: Node3D = bot.level.fog_gate
	var player: Player = bot.player
	player.lock_selector.release()
	player.camera.lock_target = null
	await _frames(2)
	var to_gate: Vector3 = gate.global_position - player.global_position
	player.camera.yaw = atan2(-to_gate.x, -to_gate.z)
	player.camera.pitch = deg_to_rad(-6.0)
	await _frames(30)
	print(
		(
			(
				"game_capture.gd: gate: sealed=%s gate_dist=%.1f cam_yaw=%.2f want_yaw=%.2f "
				+ "lock=%s player_dead=%s"
			)
			% [
				gate.is_sealed(),
				to_gate.length(),
				player.camera.yaw,
				atan2(-to_gate.x, -to_gate.z),
				player.lock_selector.current_target,
				player.health.is_dead()
			]
		)
	)


func _shot_boss_phase2_hit_sparks() -> void:
	var bot: FightBot = await _start_bot(FightBot.Plan.ON_FOOT)
	var landed: Array[bool] = [false]
	var on_hit := func(info: DamageInfo) -> void:
		if landed[0] or info.source != bot.player or bot.boss.health.is_dead():
			return
		if bot.boss.phase_controller.phase < 2 or bot.player.health.is_dead():
			return
		# Do not pause here: spark particles need a few ticks to spread, and the
		# 0.09s unshaded hit-flash must expire before the frame is drawn.
		landed[0] = true
		BotClock.restore()
		print(
			(
				"game_capture.gd: hit: phase=%d boss_hp=%.2f hit_pos=%s bot_stage=%s type=%s"
				% [
					bot.boss.phase_controller.phase,
					bot.boss.health.current / bot.boss.health.max_health,
					info.hit_position,
					FightBot.Stage.keys()[bot.stage],
					info.damage_type
				]
			)
		)
	var feedback: HitFeedback = null
	for child: Node in bot.level.get_children():
		if child is HitFeedback:
			feedback = child as HitFeedback
			break
	EventBus.hit_feedback.connect(on_hit)
	await _until(func() -> bool: return landed[0], "a landed hit in phase 2")
	EventBus.hit_feedback.disconnect(on_hit)
	# Park the bot so no further tick can kill the boss or player, then let the
	# burst bloom and the flash restore before freezing the frame.
	_hold_bot(bot)
	BotClock.restore()
	await _frames(10)
	# A late hit can refresh the flash after the first one; wait it out so the
	# boss's real material is on screen, not the unshaded flash override.
	var guard: int = 0
	while feedback != null and not feedback._flashing_meshes.is_empty() and guard < 60:
		await get_tree().physics_frame
		guard += 1
	get_tree().paused = true
	await get_tree().process_frame
	await get_tree().process_frame


func _shot_death_world_behind() -> void:
	var level: RootfallHollow = await _start_game()
	await _frames(60)
	level.player.health.take_damage(level.player.health.max_health * 10.0)
	await _until(func() -> bool: return _game.state_name() == &"dead", "the death screen")
	await _frames(30)


func _shot_victory() -> void:
	var level: RootfallHollow = await _start_game()
	await _frames(30)
	level.boss.engage(level.player)
	level.boss.health.take_damage(level.boss.health.max_health * 10.0)
	await _until(func() -> bool: return _game.state_name() == &"victory", "the victory screen")
	await _frames(30)


# --- Polish shots (framing lives in PolishShots; SHOTS above is the one registry) -------------


func _shot_approach_wide() -> void:
	await _polish.approach_wide()


func _shot_arena_wide() -> void:
	await _polish.arena_wide()


func _shot_floor_bend() -> void:
	await _polish.floor_bend(int(String(_shot_name).get_slice("_", 2)))


func _shot_mounted_runtime() -> void:
	await _mount_shots.run(_shot_name)


func _shot_cat_mounted_20m() -> void:
	await _polish.cat_mounted_20m()


func _shot_slam_telegraph() -> void:
	await _polish.slam_telegraph()


# --- Encounter shots (framing lives in EncounterShots) ---------------------------------------


func _shot_approach_encounter_1() -> void:
	await _encounters.approach_encounter_1()


func _shot_approach_encounter_2() -> void:
	await _encounters.approach_encounter_2()
