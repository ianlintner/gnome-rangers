class_name BotSkarnThreat
extends RefCounted
## What a [BriarBot] reads off Skarn: javelins in flight, blows about to land and the lanes
## painted for the windup. Public state only.

## Roll this many seconds before a hit lands, so the i-frames cover it.
const DODGE_LEAD: float = 0.1
## A flying javelin passing closer than this to the gnome will hit.
const JAVELIN_MISS: float = 1.0
## Half-width kept clear of a lane's centre line.
const LANE_CLEAR: float = 1.5
const LUNGE_LENGTH: float = 9.0


## The way out of a javelin or blow that is about to land; zero when none is.
static func incoming(bot: BriarBot, orbit: float) -> Vector3:
	var body: Node3D = bot.player.mount if bot.player.mount != null else bot.player
	for javelin: Javelin in bot.boss.javelins.active_javelins():
		var velocity: Vector3 = FightBot.flat(javelin.velocity)
		var offset: Vector3 = FightBot.flat(body.global_position - javelin.global_position)
		var seconds: float = offset.dot(velocity) / maxf(velocity.length_squared(), 0.001)
		if seconds < 0.0 or seconds > DODGE_LEAD + 0.1:
			continue
		var miss: Vector3 = offset - velocity * seconds
		if miss.length() <= JAVELIN_MISS:
			var away: Vector3 = FightBot.side(velocity)
			return away if away.dot(miss) >= 0.0 else -away
	var move: BossMoveData = bot.boss.current_move
	if move == null or not move.attack.melee_hitbox or BotThreat.hit_in(bot.boss) > DODGE_LEAD:
		return Vector3.ZERO
	var reach: float = LUNGE_LENGTH if move.id == &"spear_lunge" else BotThreat.reach(bot.boss)
	if _to_boss(bot).length() > reach:
		return Vector3.ZERO
	return FightBot.side(_to_boss(bot)) * orbit - _to_boss(bot).normalized() * 0.5


## Sideways out of the lane painted for the windup in progress; zero when already clear.
static func lane_escape(bot: BriarBot, body: Node3D, orbit: float) -> Vector3:
	var move: BossMoveData = bot.boss.current_move
	if move == null or bot.boss.runner.phase != AttackRunner.Phase.WINDUP:
		return Vector3.ZERO
	var forward: Vector3 = FightBot.flat(-bot.boss.global_basis.z).normalized()
	var offset: Vector3 = FightBot.flat(body.global_position - bot.boss.global_position)
	if move.id == &"briar_sweep" or move.id == &"backstep_vault":
		var sweeping: bool = move.id == &"briar_sweep"
		return offset if sweeping and offset.length() < BotThreat.reach(bot.boss) else Vector3.ZERO
	if move.id == &"spear_lunge" and offset.length() > LUNGE_LENGTH:
		return Vector3.ZERO
	var angle: float = forward.signed_angle_to(offset.normalized(), Vector3.UP)
	var lanes: Array[float] = [0.0]
	if move.id == &"javelin_volley":
		lanes = LaneTelegraph.FAN_DEGREES
	for lane: float in lanes:
		var gap: float = angle - deg_to_rad(lane)
		# Narrower than the lane spacing, so the volley leaves a slot between two lanes.
		var clear: float = minf(atan(LANE_CLEAR / maxf(offset.length(), 1.0)), deg_to_rad(6.0))
		if absf(gap) < clear:
			var turn: float = signf(gap) if absf(gap) > 0.01 else orbit
			return forward.rotated(Vector3.UP, angle + turn * PI / 2.0)
	return Vector3.ZERO


static func _to_boss(bot: BriarBot) -> Vector3:
	var body: Node3D = bot.player.mount if bot.player.mount != null else bot.player
	return FightBot.flat(bot.boss.global_position - body.global_position)
