class_name BotSkarnTactics
extends RefCounted
## Arena tactics against Skarn for a [BriarBot]: step or gallop out of the painted lanes, roll
## a javelin or blow that is about to land, sip the flask when low and safe, pounce into the
## recovery, and otherwise shoot from the mid band. The first tactic that claims a tick wins.

const MELEE_RANGE: float = 2.9
const PUNISH_REACH: float = 4.4
const BOW_BAND: Vector2 = Vector2(6.5, 17.0)
const POUNCE_RUN_UP: float = 7.0
const HEAL_BELOW: float = 0.45
const HEAL_SAFE_DISTANCE: float = 5.0
## On foot, seconds spent strafing between two arrows: a player watches Skarn rather than
## loosing at the bow's full rate.
const SHOT_REST: float = 3.5
const FOLLOW_THROUGH: float = 0.1
## In the saddle, seconds spent only riding after a loose, to steady the cat before the next draw.
const SADDLE_SHOT_REST: float = 1.0

var bot: BriarBot = null
var _shot_rest: float = 0.0
var _saddle_rest: float = 0.0
var _orbit: float = 1.0
var _orbit_age: float = 0.0


func _init(owner: BriarBot) -> void:
	bot = owner


func step() -> void:
	bot.keep_lock()
	_orbit_age += bot.get_physics_process_delta_time()
	_shot_rest -= bot.get_physics_process_delta_time()
	_saddle_rest -= bot.get_physics_process_delta_time()
	if _orbit_age >= 2.5:
		_orbit_age = 0.0
		var centre: Vector3 = bot.level.arena_center() - bot.player.global_position
		_orbit = 1.0 if FightBot.side(_to_boss()).dot(centre) >= 0.0 else -1.0
	if bot.busy():
		return
	var ride: CatMount = bot.player.mount
	if ride != null:
		_saddle(ride)
	elif bot.plan == BriarBot.Plan.MOUNTED and _cat_available() and _calm():
		bot.input.hold(&"aim", false)
		bot.remount()
	else:
		_foot()


# --- On foot --------------------------------------------------------------------------------


func _foot() -> void:
	if _evade():
		return
	if _sip():
		_move(bot.player, -_to_boss() if _distance() < BOW_BAND.y else Vector3.ZERO)
		return
	if _punish():
		return
	if _keep_band():
		return
	if _shot_rest > SHOT_REST - FOLLOW_THROUGH:
		return  # keep the string hand still until the loose has registered
	if _shot_rest > 0.0 or not bot.clear_shot():
		_move(bot.player, FightBot.side(_to_boss()) * _orbit)
		return
	bot.input.hold(&"sprint", false)
	bot.input.steer(Vector3.ZERO, bot.view())
	if _spare_stamina() and bot.shoot():
		_shot_rest = SHOT_REST


## Rolls a hit about to land, or steps out of a painted lane.
func _evade() -> bool:
	var escape: Vector3 = BotSkarnThreat.incoming(bot, _orbit)
	if escape != Vector3.ZERO:
		var stamina: StaminaComponent = bot.player.stamina
		_move(bot.player, escape)
		if stamina.current >= bot.player.stats.dodge_stamina_cost and not stamina.is_winded():
			if bot.input.tap(&"dodge"):
				bot.dodges += 1
		return true
	escape = BotSkarnThreat.lane_escape(bot, bot.player, _orbit)
	if escape != Vector3.ZERO:
		_move(bot.player, escape)
		return true
	return false


## Outside the bow band: open the gap again, or walk in.
func _keep_band() -> bool:
	if _distance() < BOW_BAND.x:
		_move(bot.player, -_to_boss() + FightBot.side(_to_boss()) * _orbit * 3.0)
	elif _distance() > BOW_BAND.y:
		_move(bot.player, _to_boss())
	else:
		return false
	return true


## Skarn is open and close: swing, or step in to swing.
func _punish() -> bool:
	if not BotThreat.boss_open(bot.boss) or _distance() > PUNISH_REACH:
		return false
	if _distance() > MELEE_RANGE:
		_move(bot.player, _to_boss())
		return true
	_move(bot.player, _to_boss().normalized() * 0.3)
	if _spare_stamina():
		bot.input.tap(&"attack_light")
	return true


# --- Saddle ---------------------------------------------------------------------------------


func _saddle(ride: CatMount) -> void:
	if ride.state_machine.current_state_name == &"Pounce":
		bot.input.steer(Vector3.ZERO, bot.view())
		return
	var escape: Vector3 = BotSkarnThreat.incoming(bot, _orbit)
	if escape == Vector3.ZERO:
		escape = BotSkarnThreat.lane_escape(bot, ride, _orbit)
	if escape != Vector3.ZERO:
		_ride(ride, escape, true)
		return
	if ride.state_machine.current_state_name == &"Ridden" and _sip():
		_ride(ride, -_to_boss(), false)
		return
	if _pounce(ride):
		return
	if _distance() < BOW_BAND.x:
		_ride(ride, -_to_boss() + FightBot.side(_to_boss()) * _orbit, true)
		return
	var circle: Vector3 = FightBot.side(_to_boss()) * _orbit
	if _distance() > BOW_BAND.y:
		circle += _to_boss().normalized()
	_shoot_from_saddle(ride, circle)


## Draws and looses while circling, resting the bow for a moment after each arrow.
func _shoot_from_saddle(ride: CatMount, circle: Vector3) -> void:
	if _saddle_rest > SADDLE_SHOT_REST - FOLLOW_THROUGH:
		return  # keep the string hand still until the loose has registered
	if _saddle_rest > 0.0 or not bot.clear_shot():
		_ride(ride, circle, false)
		return
	_ride(ride, circle, false, true)
	if bot.shoot():
		_saddle_rest = SADDLE_SHOT_REST


## Punish: once an arrow has landed, pounce into a recovery (the volley's above all).
func _pounce(ride: CatMount) -> bool:
	if bot.hits[&"mounted_arrow"] == 0 or ride.pounce_cooldown_left > 0.0 or not bot.locked():
		return false
	if not BotThreat.boss_open(bot.boss) or _distance() > POUNCE_RUN_UP * 2.0:
		return false
	_ride(ride, _to_boss(), true)
	if ride.can_pounce(bot.boss) and bot.input.tap(&"attack_heavy"):
		bot.note("pounce at %.1f m" % _distance())
	return true


## Holds a sip in progress, or starts one when hurt and nothing is about to hit.
func _sip() -> bool:
	var player: Player = bot.player
	if player.flask.is_sipping():
		return true
	if player.health.current > player.health.max_health * HEAL_BELOW:
		return false
	if player.flask.charges <= 0 or _distance() < HEAL_SAFE_DISTANCE or not _calm():
		return false
	bot.input.hold(&"aim", false)
	bot.input.hold(&"sprint", false)
	# The bow must be down and the sprint released before the flask answers.
	bot.input.tap(&"heal")
	return true


## Nothing winding up and nothing in the air.
func _calm() -> bool:
	return (
		bot.boss.runner.phase != AttackRunner.Phase.WINDUP
		and bot.boss.javelins.active_javelins().is_empty()
	)


func _cat_available() -> bool:
	return not bot.cat.health.is_dead() and bot.cat.state_machine.current_state_name != &"Flee"


func _spare_stamina() -> bool:
	return bot.player.stamina.current > bot.player.stats.dodge_stamina_cost + 10.0


func _move(body: PhysicsBody3D, direction: Vector3) -> void:
	bot.input.hold(&"aim", false)
	bot.input.hold(&"sprint", false)
	var heading: Vector3 = Vector3.ZERO
	if direction != Vector3.ZERO:
		heading = bot.clear_heading(body, direction)
	bot.input.steer(heading, bot.view())


func _ride(ride: CatMount, direction: Vector3, gallop: bool, drawing: bool = false) -> void:
	if not drawing:
		bot.input.hold(&"aim", false)
	bot.input.hold(&"sprint", gallop and not bot.player.stamina.is_winded())
	bot.input.steer(bot.clear_heading(ride, direction), bot.view())


func _to_boss() -> Vector3:
	var body: Node3D = bot.player.mount if bot.player.mount != null else bot.player
	return FightBot.flat(bot.boss.global_position - body.global_position)


func _distance() -> float:
	return _to_boss().length()
