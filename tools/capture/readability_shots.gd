class_name ReadabilityShots
extends RefCounted
## GR-READ HUD readability shots. Delegates from the single GameCapture registry so
## game_capture.gd stays below its 400 LOC cap. Every shot renders the real game.

var game: Node = null


func _init(game_capture: Node) -> void:
	game = game_capture


func run(shot_name: StringName) -> void:
	await call(shot_name)


func pause_controls() -> void:
	await game.call(&"_start_game")
	await game.call(&"_frames", 30)
	var flow: GameFlow = game.get(&"_game") as GameFlow
	flow.pause()
	await game.call(&"_frames", 2)
	flow.get(&"_controls").open_controls(flow, &"paused")
	await game.call(&"_frames", 6)


## The player spawns beside the Mushroom Ring checkpoint, so the Rest prompt is live.
func rest_prompt() -> void:
	await game.call(&"_start_game")
	await game.call(&"_frames", 60)
	_report()


## Walks the player a short way from camp so Rest drops away and the cat can be whistled.
func whistle_prompt() -> void:
	var level: RootfallHollow = await game.call(&"_start_game")
	await game.call(&"_frames", 30)
	level.player.global_position += Vector3(0.0, 0.0, -14.0)
	await game.call(&"_frames", 60)
	_report()


## The boss bar as the fight opens, before any hit has landed.
func boss_bar_full() -> void:
	await _boss_bar_at(1.0)


## The same bar after the bot's real hits have taken the boss to 60% or less.
func boss_bar_damaged() -> void:
	await _boss_bar_at(0.6)


func _boss_bar_at(share: float) -> void:
	var bot: FightBot = await game.call(&"_start_bot", FightBot.Plan.ON_FOOT)
	var health: HealthComponent = bot.boss.health
	await game.call(
		&"_until",
		func() -> bool: return bot.boss.engaged and health.current <= health.max_health * share,
		"boss health at %d%%" % roundi(share * 100.0)
	)
	game.call(&"_hold_bot", bot)
	BotClock.restore()
	await game.call(&"_frames", 2)
	game.get_tree().paused = true
	await game.get_tree().process_frame
	var bar := (game.get(&"_game") as Node).find_child("BossHealth", true, false) as ProgressBar
	print(
		(
			"game_capture.gd: boss_bar=%.1f boss_hp=%.0f/%.0f"
			% [bar.value, health.current, health.max_health]
		)
	)


func _report() -> void:
	var flow: GameFlow = game.get(&"_game") as GameFlow
	var panel: PromptPanel = flow.find_child("PromptPanel", true, false) as PromptPanel
	var text: String = "<none>"
	if panel != null:
		text = "%s visible=%s" % [panel.displayed_text(), panel.visible]
	print("game_capture.gd: prompt=%s" % text)


func fog_gate_prompt() -> void:
	var bot: FightBot = await game.call(&"_start_bot", FightBot.Plan.MOUNTED)
	await game.call(
		&"_until", func() -> bool: return bot.level.fog_gate.is_sealed(), "the fog gate to seal"
	)
	game.call(&"_hold_bot", bot)
	BotClock.restore()
	var gate: Node3D = bot.level.fog_gate
	var player: Player = bot.player
	player.lock_selector.release()
	player.camera.lock_target = null
	await game.call(&"_frames", 2)
	var to_gate: Vector3 = gate.global_position - player.global_position
	player.camera.yaw = atan2(-to_gate.x, -to_gate.z)
	player.camera.pitch = deg_to_rad(-6.0)
	await game.call(&"_frames", 30)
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
