class_name EncounterShots
extends RefCounted
## GR-ENCOUNTERS capture shots. Delegates from the single GameCapture registry so
## game_capture.gd stays under its 400 LOC cap. Every frame renders the real level,
## the real bot-driven fight and the real renderer; nothing is faked or composited.

## Which approach spot to park the bot at: 2 = single skirmisher, 5 = 1+1 pair.
const SPOTS: Dictionary = {
	&"approach_encounter_1": 2,
	&"approach_encounter_2": 5,
}

var game: Node = null
var _camera: Camera3D = null


func _init(game_capture: Node) -> void:
	game = game_capture


func approach_encounter_1() -> void:
	await _capture(SPOTS[&"approach_encounter_1"])


func approach_encounter_2() -> void:
	await _capture(SPOTS[&"approach_encounter_2"])


## Drives the real ON_FOOT bot to the requested encounter, waits for a mob to raise
## a weapon, then frames the player and every live mob together.
func _capture(spot_index: int) -> void:
	var bot: FightBot = await game.call(&"_start_bot", FightBot.Plan.ON_FOOT)
	var spot: EncounterSpot = _spot(bot, spot_index)
	if spot == null:
		push_error("EncounterShots: no encounter spot at waypoint %d" % spot_index)
		game.set(&"_failed", true)
		return
	# Walk the real approach: the bot handles the first encounter on the way, then
	# engages the requested one. Skipping the earlier spot is not allowed here — the
	# bot's state machine owns the driving and the seed makes it deterministic.
	await game.call(
		&"_until",
		func() -> bool: return bot.stage == FightBot.Stage.ENCOUNTER and bot.encounter == spot,
		"bot to engage encounter spot %d" % spot_index
	)
	# A windup gives a readable raised weapon / telegraph.
	var actors: Array[MobBase] = _live_mobs(spot)
	var heard: Array[bool] = [false]
	var on_windup := func(_move: BossMoveData) -> void: heard[0] = true
	for mob: MobBase in actors:
		mob.windup_started.connect(on_windup)
	await game.call(
		&"_until", func() -> bool: return heard[0], "mob windup at spot %d" % spot_index
	)
	for mob: MobBase in actors:
		if mob.windup_started.is_connected(on_windup):
			mob.windup_started.disconnect(on_windup)
	# Let the telegraph bloom a couple of frames before the shutter, then park the
	# bot so it does not run out of frame or kill the mob before the PNG is written.
	await game.call(&"_frames", 3)
	game.call(&"_hold_bot", bot)
	BotClock.restore()
	# Re-read the live set: a mob can die between the windup and the freeze.
	actors = _live_mobs(spot)
	if actors.is_empty():
		push_error("EncounterShots: no live mobs at spot %d by capture time" % spot_index)
		game.set(&"_failed", true)
		return
	_frame(spot, bot.player, actors)
	_freeze()
	print(
		(
			(
				"EncounterShots: spot=%d engaged=%s player=%s mobs=%d cam=%s "
				+ "player_hp=%.2f mob_hp=%s"
			)
			% [
				spot_index,
				spot.is_engaged(),
				bot.player.global_position,
				actors.size(),
				_camera.global_position,
				bot.player.health.current / bot.player.health.max_health,
				actors.map(func(m: MobBase) -> float: return m.health.current / m.health.max_health)
			]
		)
	)


func _spot(bot: FightBot, waypoint: int) -> EncounterSpot:
	var encounters: Node = bot.level.find_child("Encounters", true, false)
	if encounters == null:
		return null
	return encounters.get_node_or_null("EncounterSpot%d" % waypoint) as EncounterSpot


func _live_mobs(spot: EncounterSpot) -> Array[MobBase]:
	var result: Array[MobBase] = []
	for mob: MobBase in spot.mobs:
		if is_instance_valid(mob) and not mob.health.is_dead():
			result.append(mob)
	return result


## A 3/4 side-on camera that frames the gnome and every mob in the spot together.
## The focus is biased towards the mobs so the player stays visible at the edge
## instead of the group sitting in the corner of the frame.
func _frame(spot: EncounterSpot, player: Player, mobs: Array[MobBase]) -> void:
	var centre: Vector3 = spot.global_position
	var focus: Vector3 = centre
	var mob_sum: Vector3 = Vector3.ZERO
	for mob: MobBase in mobs:
		mob_sum += mob.global_position
	if not mobs.is_empty():
		centre = mob_sum / float(mobs.size())
	focus = centre.lerp(player.global_position, 0.35)
	focus.y += 0.9
	var spread: float = 0.0
	for mob: MobBase in mobs:
		spread = maxf(spread, FightBot.flat(mob.global_position - centre).length())
	spread = maxf(spread, FightBot.flat(player.global_position - centre).length())
	var distance: float = clampf(6.0 + spread * 1.0, 9.0, 14.0)
	# Approach runs -Z; a camera on the +Z / +X quarter sees the path and the glade
	# without clipping the HUD or the dense trees on the far side of the trail.
	var eye: Vector3 = focus + Vector3(0.72, 0.0, 0.7).normalized() * distance
	eye.y = focus.y + 2.4
	if is_instance_valid(_camera):
		_camera.free()
	var camera := Camera3D.new()
	camera.name = "EncounterCaptureCamera"
	camera.fov = 46.0
	camera.near = 0.05
	bot_parent(spot).add_child(camera)
	camera.global_position = eye
	camera.look_at(focus)
	camera.make_current()
	_camera = camera


func bot_parent(spot: Node) -> Node3D:
	var parent: Node = spot.get_parent()
	while parent != null and not (parent is Node3D):
		parent = parent.get_parent()
	return parent as Node3D


func _freeze() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.paused = true
		await tree.process_frame
