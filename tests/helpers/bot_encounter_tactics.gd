class_name BotEncounterTactics
extends RefCounted
## Approach-encounter handling for [FightBot]. Only engaged spots with a live mob inside
## [ENGAGE_DISTANCE] claim the controls; the rest of the approach stays untouched. Mounted
## plans dismount before joining the fight (recorded on the bot as `encounter_mode`).

const ENGAGE_DISTANCE: float = 10.0
## Spend this long in the bow portion of each approach fight: the slice's goal is at least
## a quarter of the approach spent in combat, not two three-second cleanup kills.
const MIN_COMBAT_SECONDS: float = 11.5

var bot: FightBot = null
var _engage_mark: float = 0.0
## The bow/kite phase belongs to the single-mob spot. A pair must never enter it, even after
## one of the two dies and only one live mob remains; kiting then drains the pool on the way
## to the boss and the surviving skirmisher kills a winded player.
var _pair: bool = false
var _bow_noted: bool = false


func _init(owner: FightBot) -> void:
	bot = owner


func spots() -> Array[EncounterSpot]:
	var result: Array[EncounterSpot] = []
	var encounters: Node = bot.level.find_child("Encounters", true, false)
	if encounters == null:
		return result
	for child: Node in encounters.get_children():
		var spot := child as EncounterSpot
		if spot != null:
			result.append(spot)
	return result


## Called each TRAVEL tick. Returns true when control was handed to the encounter stage.
func may_engage() -> bool:
	for spot: EncounterSpot in spots():
		if spot.is_cleared() or not spot.is_engaged():
			continue
		var mob: MobBase = _nearest_live(spot)
		if mob == null:
			continue
		var body: Node3D = bot.player.mount if bot.player.mount != null else bot.player
		if FightBot.flat(mob.global_position - body.global_position).length() > ENGAGE_DISTANCE:
			continue
		bot.encounter = spot
		bot.target = mob
		_pair = _live_count(spot) > 1
		# Accumulate across spots: the approach test asserts one run taught melee and
		# arrow-on-mob, and the pair spot deliberately skips the bow phase.
		if bot.mob_hits.is_empty():
			bot.mob_hits = {&"melee": 0, &"mob_arrow": 0}
		_engage_mark = bot.approach_combat_time
		bot.watch_target(mob)
		if bot.player.mount != null:
			bot.encounter_mode = "mounted"
			bot.input.tap(&"interact")  # MountedState leaves the saddle on Interact.
		else:
			bot.encounter_mode = "foot"
		bot.note(
			(
				"encounter %s engaged at %.1f m (%s)"
				% [
					spot.name,
					FightBot.flat(mob.global_position - bot.player.global_position).length(),
					bot.encounter_mode
				]
			)
		)
		bot.stage = FightBot.Stage.ENCOUNTER
		return true
	return false


## One tick of the encounter stage: fight the mob until the spot clears, then travel on.
func step() -> void:
	var spot: EncounterSpot = bot.encounter
	if not _resolve_target(spot):
		return
	if bot.player.mount != null and bot.player.mount.rider_seated:
		bot.input.hold(&"aim", false)
		bot.input.hold(&"sprint", false)
		bot.input.steer(Vector3.ZERO, bot.view())
		bot.input.tap(&"interact")
		return
	bot.keep_lock()
	var flat_delta: Vector3 = FightBot.flat(bot.target.global_position - bot.player.global_position)
	if _dodge_threat(spot):
		return
	var distance: float = flat_delta.length()
	var live_count: int = _live_count(spot)
	# Bow phase: prove an arrow, then hold the mob at range while the approach combat budget
	# accrues. A pair punishes that kiting window, so skip it entirely for the whole fight —
	# including after one of the two dies, when a live_count check would wrongly re-enter it.
	if not _pair and live_count == 1:
		var bow_budget: float = MIN_COMBAT_SECONDS
		var bow_done: bool = (bot.mob_hits.get(&"mob_arrow", 0) as int) > 0
		if not bow_done or bot.approach_combat_time - _engage_mark < bow_budget:
			if not _bow_noted:
				bot.note("encounter bow phase")
				_bow_noted = true
			var away: Vector3 = -flat_delta.normalized()
			if distance < 8.0:
				bot.input.steer(bot.clear_heading(bot.player, away, [0.0, 45.0, -45.0]), bot.view())
				bot.input.hold(&"sprint", true)
			else:
				bot.input.steer(Vector3.ZERO, bot.view())
				bot.input.hold(&"sprint", false)
			if not bow_done and bot.clear_shot():
				bot.input.hold(&"aim")
				bot.shoot()
			return
	# Melee phase: close and swing until the spot clears.
	bot.input.hold(&"aim", false)
	# A winded bot cannot dodge the next telegraph and cannot trade blows: stepping out of
	# attack reach breaks the mob's hit chain and lets stamina refill before re-engaging.
	if bot.player.stamina.current < bot.player.stats.dodge_stamina_cost:
		bot.input.steer(-flat_delta.normalized(), bot.view())
		bot.input.hold(&"sprint", false)
		return
	if distance > 1.8:
		bot.input.steer(flat_delta.normalized(), bot.view())
		bot.input.hold(&"sprint", false)
		return
	bot.input.steer(Vector3.ZERO, bot.view())
	if not bot.busy():
		bot.input.tap(&"attack_light")


## Resolve the current encounter target, switching to the next live mob when one dies.
func _resolve_target(spot: EncounterSpot) -> bool:
	if spot == null:
		_done("spot lost")
		return false
	if not spot.is_cleared() and is_instance_valid(bot.target) and not bot.target.health.is_dead():
		return true
	if spot.is_cleared():
		_done("cleared")
		return false
	var next: MobBase = _nearest_live(spot)
	if next == null:
		_done("mob dead")
		return false
	bot.target = next
	bot.watch_target(next)
	bot.note("encounter target switch: %s" % next.name)
	return true


## Pair enemies trade blows while one waits on the attacker token. Dodge the mob that is
## actually about to land a hit, not whichever one has a telegraph: dodging the waiting mob's
## windup just walks the bot into the active attacker's blow.
func _dodge_threat(spot: EncounterSpot) -> bool:
	var threat: MobBase = null
	# i-frames open `iframe_start` seconds after the dodge press, while the hitbox poll
	# runs before the state machine on the same frame. A tap with only 2 frames of lead
	# would land the hit inside the vulnerable startup. Require enough lead for the
	# iframe ramp plus one physics frame of ordering slack.
	var lead: float = maxf(BotFootTactics.DODGE_LEAD, bot.player.stats.iframe_start + 2.0 / 60.0)
	for mob: MobBase in spot.mobs:
		if not is_instance_valid(mob) or mob.health.is_dead():
			continue
		if BotThreat.hit_in(mob) <= lead and BotThreat.within_reach(mob, bot.player):
			threat = mob
			break
	if threat == null:
		return false
	var stamina: StaminaComponent = bot.player.stamina
	if stamina.current < bot.player.stats.dodge_stamina_cost or stamina.is_winded():
		return false
	var foot: BotFootTactics = BotFootTactics.new(bot)
	bot.input.hold(&"aim", false)
	bot.input.hold(&"sprint", false)
	bot.input.steer(foot.evade_direction(), bot.view())
	if bot.input.tap(&"dodge"):
		bot.dodges += 1
		bot.note("dodged %s telegraph" % threat.name)
	return true


func _done(reason: String) -> void:
	bot.note("encounter done: %s" % reason)
	bot.input.hold(&"aim", false)
	bot.input.hold(&"sprint", false)
	bot.target = bot.boss
	bot.encounter = null
	_bow_noted = false
	bot.stage = FightBot.Stage.TRAVEL
	# On the mounted plan the cat was left behind to fight on foot; whistle it back.
	if bot.encounter_mode == "mounted" and bot.cat != null and not bot.cat.health.is_dead():
		bot.input.tap(&"call_mount")


func _live_count(spot: EncounterSpot) -> int:
	var count: int = 0
	for mob: MobBase in spot.mobs:
		if is_instance_valid(mob) and not mob.health.is_dead():
			count += 1
	return count


func _nearest_live(spot: EncounterSpot) -> MobBase:
	var best: MobBase = null
	var best_distance: float = INF
	for mob: MobBase in spot.mobs:
		if not is_instance_valid(mob) or mob.health.is_dead():
			continue
		var distance: float = (
			FightBot.flat(mob.global_position - bot.player.global_position).length()
		)
		if distance < best_distance:
			best = mob
			best_distance = distance
	return best
