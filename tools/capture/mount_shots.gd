class_name MountShots
extends RefCounted
## GR-READ 5/6 mounted evidence shots. Every shot renders through the game's own
## [ThirdPersonCamera] with its runtime FOV and pitch untouched: only the yaw is set (to the cat's
## heading at the start of the shot; the camera does not follow the cat afterwards, so turn/gallop
## frames show the cat leaving the initial view frame). Rider input is real
## input-action presses, so the cat turns, gallops and aims exactly as it does for a player.

## Frames the cat gets to settle or build speed before the frame is taken.
const IDLE_SETTLE_FRAMES: int = 90
const TURN_FRAMES: int = 28
const GALLOP_FRAMES: int = 70
const AIM_FRAMES: int = 45
## The turn shot steers this far (radians) to the right of the camera's heading.
const TURN_ANGLE: float = 1.1

var game: Node = null


func _init(game_capture: Node) -> void:
	game = game_capture


## Runs the shot named `shot` (`mounted_rear_idle`, `_turn`, `_gallop` or `mounted_aim`).
func run(shot: StringName) -> void:
	var bot: FightBot = await _seated_bot()
	var player: Player = bot.player
	var cat: CatMount = bot.cat
	player.camera.lock_target = null
	player.camera.yaw = cat.rotation.y
	var view: Basis = player.camera.get_flat_basis()
	match shot:
		&"mounted_rear_idle":
			await game.call(&"_frames", IDLE_SETTLE_FRAMES)
		&"mounted_rear_turn":
			bot.input.steer(view * Vector3.FORWARD.rotated(Vector3.UP, -TURN_ANGLE), view)
			await game.call(&"_frames", TURN_FRAMES)
		&"mounted_rear_gallop":
			bot.input.steer(view * Vector3.FORWARD, view)
			bot.input.hold(&"sprint")
			await game.call(&"_frames", GALLOP_FRAMES)
		&"mounted_aim":
			bot.input.hold(&"aim")
			await game.call(&"_frames", AIM_FRAMES)
	print(
		(
			"MountShots: %s fov=%.1f base_fov=%.1f pitch=%.1f arm=%.2f speed=%.2f seated=%s sha=%s"
			% [
				shot,
				player.camera.camera.fov,
				player.camera._base_fov,
				rad_to_deg(player.camera.pitch),
				player.camera._arm.spring_length,
				cat.velocity.length(),
				cat.rider_seated,
				OS.get_environment("CAPTURE_SHA")
			]
		)
	)
	game.get_tree().paused = true
	await game.get_tree().process_frame


func _seated_bot() -> FightBot:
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
		"rider to be seated away from camp"
	)
	game.call(&"_hold_bot", bot)
	BotClock.restore()
	await game.call(&"_frames", 2)
	return bot
