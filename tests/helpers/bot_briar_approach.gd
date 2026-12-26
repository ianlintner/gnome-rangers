class_name BotBriarApproach
extends RefCounted
## The road to Skarn for a [BriarBot]: navmesh walking, the vanguard pair and the fog gate.

const WAYPOINT_REACHED: float = 1.5
const PATH_REFRESH: float = 1.0
const REST_DISTANCE: float = 1.2
const VANGUARD_DISTANCE: float = 10.0
const VANGUARD_MELEE: float = 1.8

var bot: BriarBot = null

var _path: PackedVector3Array = []
var _path_index: int = 0
var _path_age: float = INF


func _init(owner: BriarBot) -> void:
	bot = owner


func walk_to_forward_ring() -> void:
	var ring: Vector3 = (bot.level.get_node(^"ForwardCheckpoint") as Node3D).global_position
	if FightBot.flat(ring - bot.player.global_position).length() <= REST_DISTANCE:
		bot.input.steer(Vector3.ZERO, bot.view())
		bot.stage = BriarBot.Stage.FORWARD_REST
		return
	var spot := bot.level.get_node(^"VanguardEncounter") as EncounterSpot
	var goal: Vector3 = ring
	if bot.plan != BriarBot.Plan.IDLE and not bot.vanguard_cleared:
		goal = spot.global_position
	bot.input.steer(path_direction(bot.player.global_position, goal), bot.view())


## Clears the vanguard pair with light attacks, rolling out of their telegraphs.
func fight_vanguard() -> bool:
	var spot := bot.level.get_node(^"VanguardEncounter") as EncounterSpot
	if bot.plan == BriarBot.Plan.IDLE or spot.is_cleared() or not spot.is_engaged():
		return false
	var mob: MobBase = null
	var best: float = VANGUARD_DISTANCE
	var threat: bool = false
	for candidate: MobBase in spot.mobs:
		if candidate.health.is_dead():
			continue
		var distance: float = (
			FightBot.flat(candidate.global_position - bot.player.global_position).length()
		)
		if distance < best:
			best = distance
			mob = candidate
		var lead: float = bot.player.stats.iframe_start + 2.0 / 60.0
		if BotThreat.hit_in(candidate) <= lead and BotThreat.within_reach(candidate, bot.player):
			threat = true
	if mob == null:
		return false
	var toward: Vector3 = FightBot.flat(mob.global_position - bot.player.global_position)
	if bot.busy():
		return true
	if threat and bot.player.stamina.current >= bot.player.stats.dodge_stamina_cost:
		bot.input.steer(FightBot.side(toward), bot.view())
		if bot.input.tap(&"dodge"):
			bot.dodges += 1
	elif toward.length() > VANGUARD_MELEE:
		bot.input.steer(toward, bot.view())
	else:
		# A small push keeps the gnome facing the mob it swings at.
		bot.input.steer(toward.normalized() * 0.3, bot.view())
		if bot.player.stamina.current > bot.player.stats.dodge_stamina_cost:
			bot.input.tap(&"attack_light")
	return true


func cross_gate() -> void:
	if (
		bot.level.fog_gate.is_engaged()
		and BriarLayout.in_arena(
			Vector2(bot.player.global_position.x, bot.player.global_position.z), -6.0
		)
	):
		bot.input.steer(Vector3.ZERO, bot.view())
		if bot.plan == BriarBot.Plan.IDLE:
			bot.note("standing idle in the arena")
			bot.stage = BriarBot.Stage.STAND
			bot.release()
		else:
			bot.note("fight")
			bot.stage = BriarBot.Stage.FIGHT
		return
	var body: Node3D = bot.player.mount if bot.player.mount != null else bot.player
	# Through the gate first, then on to the arena once across.
	var goal: Vector3 = BriarLayout.GATE_POS
	if bot.level.fog_gate.is_engaged() or body.global_position.z < BriarLayout.GATE_POS.z + 2.0:
		goal = BriarLayout.ARENA_CENTER
	bot.input.steer(path_direction(body.global_position, goal), bot.view())


func path_direction(from: Vector3, goal: Vector3) -> Vector3:
	_path_age += bot.get_physics_process_delta_time()
	if _path_age >= PATH_REFRESH or _path_index >= _path.size():
		_path = NavigationServer3D.map_get_path(
			bot.player.get_world_3d().navigation_map, from, goal, true
		)
		_path_index = 1 if _path.size() > 1 else 0
		_path_age = 0.0
	while _path_index < _path.size() - 1:
		if FightBot.flat(_path[_path_index] - from).length() > WAYPOINT_REACHED:
			break
		_path_index += 1
	if _path.is_empty():
		return FightBot.flat(goal - from)
	return FightBot.flat(_path[_path_index] - from)
