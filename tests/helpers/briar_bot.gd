class_name BriarBot
extends Node
## Scripted player for the Act II fights (`tests/integration/test_skarn_fight.gd`).
##
## Like [FightBot] it reads public state only and acts through [BotInput]. It rests at the
## Briar Hollow camp, walks the approach (clearing the vanguard glade), rests at the forward
## ring and crosses the gate. In the arena, [BotSkarnTactics] fights on foot or from the
## saddle; IDLE just stands there. No wall-clock reads: a run depends only on the seeds.

enum Plan { ON_FOOT, MOUNTED, IDLE }
enum Stage { REST, TRAVEL, FORWARD_REST, CALL_MOUNT, GATE, FIGHT, STAND, DONE }

const EDGE_MARGIN: float = 6.0
const HEADING_PROBE: float = 1.6
const AROUND_ANGLES: Array[float] = [0.0, 35.0, -35.0, 70.0, -70.0, 110.0, -110.0, 150.0]
const MAX_AIM_ERROR: float = 0.03
const FULL_DRAW: float = 0.95
const BUSY_STATES: Array[StringName] = [
	&"Dodge", &"Stagger", &"KnockedOff", &"Mounting", &"Dismounting", &"Dead"
]

var plan: Plan = Plan.IDLE
var stage: Stage = Stage.REST
var level: BriarHollow = null
var player: Player = null
var boss: Skarn = null
var cat: CatMount = null
var input := BotInput.new()
var game_time: float = 0.0
## Hits landed on Skarn by damage type.
var hits: Dictionary = {
	&"melee": 0, &"arrow": 0, &"pounce": 0, &"mounted_arrow": 0, &"volley_pounce": 0
}
var dodges: int = 0
var flask_uses: int = 0
var deaths: int = 0
var max_phase: int = 1
## Latched on the clear: resting at the forward ring revives the pair.
var vanguard_cleared: bool = false
var engaged_at: float = -1.0
var phase2_at: float = -1.0
var ended_at: float = -1.0
var journal: PackedStringArray = []

var _tactics: BotSkarnTactics = null
var _approach: BotBriarApproach = null
## True while the latest pounce was one started in a volley's recovery.
var _volley_pounce: bool = false


func _init(target_level: BriarHollow, bot_plan: Plan) -> void:
	name = "BriarBot"
	level = target_level
	plan = bot_plan
	process_physics_priority = -100


## Seeds every RNG a fight draws on: the global one, Skarn's brain and each vanguard brain.
static func seed_fight(target_level: BriarHollow, value: int) -> void:
	seed(value)
	target_level.boss.brain.set_seed(value)
	var spot := target_level.get_node(^"VanguardEncounter") as EncounterSpot
	for index: int in spot.mobs.size():
		spot.mobs[index].brain.set_seed(value + index + 1)


func _ready() -> void:
	player = level.player
	boss = level.boss as Skarn
	cat = level.mount
	_tactics = BotSkarnTactics.new(self)
	_approach = BotBriarApproach.new(self)
	for hurtbox: Node in boss.find_children("*", "HurtboxComponent", true, false):
		(hurtbox as HurtboxComponent).damaged.connect(_on_boss_hit)
	player.hurtbox.damaged.connect(_on_player_hit)
	var spot := level.get_node(^"VanguardEncounter") as EncounterSpot
	spot.cleared.connect(func() -> void: vanguard_cleared = true)
	EventBus.boss_engaged.connect(_on_engaged)
	EventBus.boss_phase_changed.connect(_on_phase)
	EventBus.boss_defeated.connect(_on_defeated)
	EventBus.player_died.connect(_on_died)
	EventBus.flask_used.connect(_on_flask)
	EventBus.cat_pounced.connect(_on_pounce)
	player.bow.fired.connect(_on_arrow_fired)


func _exit_tree() -> void:
	EventBus.boss_engaged.disconnect(_on_engaged)
	EventBus.boss_phase_changed.disconnect(_on_phase)
	EventBus.boss_defeated.disconnect(_on_defeated)
	EventBus.player_died.disconnect(_on_died)
	EventBus.flask_used.disconnect(_on_flask)
	EventBus.cat_pounced.disconnect(_on_pounce)
	release()


func release() -> void:
	BotInput.release_all()
	Input.action_release(&"heal")


## Game seconds from engage to the end of the fight (or now).
func fight_time() -> float:
	if engaged_at < 0.0:
		return 0.0
	return (ended_at if ended_at >= 0.0 else game_time) - engaged_at


func phase2_time() -> float:
	if phase2_at < 0.0:
		return 0.0
	return (ended_at if ended_at >= 0.0 else game_time) - phase2_at


func summary_line() -> String:
	return (
		"SKARN_METRICS plan=%s duration=%.1fs phase2=%.1fs flask=%d deaths=%d hp=%.0f hits=%s"
		% [
			Plan.keys()[plan],
			fight_time(),
			phase2_time(),
			flask_uses,
			deaths,
			player.health.current,
			hits
		]
	)


func note(text: String) -> void:
	journal.append("[%.1fs] %s" % [game_time, text])


func _physics_process(delta: float) -> void:
	game_time += delta
	input.begin_tick()
	if stage == Stage.DONE or stage == Stage.STAND:
		return
	if boss.health.is_dead() or player.health.is_dead():
		stage = Stage.DONE
		release()
		return
	match stage:
		Stage.REST:
			if GameState.checkpoint == null:
				input.tap(&"interact")
			else:
				stage = Stage.TRAVEL
		Stage.TRAVEL:
			if not _approach.fight_vanguard():
				_approach.walk_to_forward_ring()
		Stage.FORWARD_REST:
			if GameState.checkpoint == level.get_node(^"ForwardCheckpoint"):
				note("rested at the forward ring")
				stage = Stage.CALL_MOUNT if plan == Plan.MOUNTED else Stage.GATE
			else:
				input.tap(&"interact")
		Stage.CALL_MOUNT:
			remount()
			if player.mount != null and player.mount.rider_seated:
				note("mounted")
				stage = Stage.GATE
		Stage.GATE:
			_approach.cross_gate()
		Stage.FIGHT:
			_tactics.step()


# --- Shared with the tactics ----------------------------------------------------------------


## Whistles the cat until it waits beside the player, then climbs on.
func remount() -> void:
	if busy():
		return
	var distance: float = FightBot.flat(cat.global_position - player.global_position).length()
	if cat.is_mountable() and distance <= cat.stats.mount_range:
		input.steer(Vector3.ZERO, view())
		input.tap(&"interact")
		return
	if cat.state_machine.current_state_name != &"Called":
		input.tap(&"call_mount")
	input.steer(_approach.path_direction(player.global_position, cat.global_position), view())


func keep_lock() -> void:
	if locked():
		return
	var to_boss: Vector3 = FightBot.flat(boss.global_position - player.global_position)
	if input.look_towards(player.get_view_forward(), to_boss) < 0.5:
		input.tap(&"lock_on")


func locked() -> bool:
	return player.lock_selector.current_target == boss


func busy() -> bool:
	return BUSY_STATES.has(player.state_machine.current_state_name)


func head_position() -> Vector3:
	var head := boss.get_node_or_null(^"HurtboxBody/CollisionShape3D") as Node3D
	return head.global_position if head != null else boss.lock_target.global_position


## Raises the bow, aims at Skarn's head and looses once fully drawn. True on the loose.
func shoot() -> bool:
	input.hold(&"aim")
	var camera: Camera3D = player.camera.camera
	var reticle: Vector2 = camera.get_viewport().get_visible_rect().size * 0.5
	var eye: Vector3 = camera.project_ray_origin(reticle)
	var error: float = input.look_towards(camera.project_ray_normal(reticle), head_position() - eye)
	var aiming: bool = [&"Aim", &"MountedAim"].has(player.state_machine.current_state_name)
	if aiming and player.bow.get_draw_ratio() >= FULL_DRAW and error <= MAX_AIM_ERROR:
		return input.tap(&"fire")
	return false


## True when both the reticle ray and the flight line from the muzzle reach Skarn.
func clear_shot() -> bool:
	var camera: Camera3D = player.camera.camera
	var reticle: Vector2 = camera.get_viewport().get_visible_rect().size * 0.5
	var muzzle: Vector3 = player.global_position + Vector3.UP * player.bow.data.muzzle_height
	return (
		_reaches_boss(camera.project_ray_origin(reticle), head_position())
		and _reaches_boss(muzzle, head_position())
	)


func _reaches_boss(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(
		from, to + (to - from).normalized(), Arrow.HIT_MASK
	)
	query.collide_with_areas = true
	query.exclude = [player.hurtbox.get_rid()]
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	var hurtbox := hit.get("collider") as HurtboxComponent
	return hurtbox != null and hurtbox.actor == boss


## A heading near `wanted`, bent in from the arena edge and turned clear of scenery.
func clear_heading(body: PhysicsBody3D, wanted: Vector3) -> Vector3:
	var heading: Vector3 = FightBot.flat(wanted).normalized()
	var to_centre: Vector3 = FightBot.flat(level.arena_center() - body.global_position)
	var edge: float = to_centre.length() - (BriarLayout.ARENA_RADIUS - EDGE_MARGIN)
	if edge > 0.0:
		heading = (heading + to_centre.normalized() * clampf(edge / 2.0, 0.0, 2.0)).normalized()
	var turn: float = 1.0 if FightBot.side(heading).dot(to_centre) >= 0.0 else -1.0
	for degrees: float in AROUND_ANGLES:
		var turned: Vector3 = heading.rotated(Vector3.UP, deg_to_rad(degrees) * turn)
		if not body.test_move(body.global_transform, turned * HEADING_PROBE):
			return turned
	return to_centre.normalized()


func view() -> Basis:
	return player.get_view_basis()


# --- Events ---------------------------------------------------------------------------------


func _on_boss_hit(info: DamageInfo) -> void:
	var kind: StringName = info.damage_type
	if kind == &"arrow" and info.attack.get_meta(&"mounted", false):
		kind = &"mounted_arrow"
	hits[kind] = (hits.get(kind, 0) as int) + 1
	if kind == &"pounce" and _volley_pounce:
		hits[&"volley_pounce"] += 1


## Each shot carries its own [AttackData] copy, so the saddle is recorded on it at the loose.
func _on_arrow_fired(arrow: Arrow, _draw_ratio: float) -> void:
	arrow.hitbox.attack.set_meta(&"mounted", player.mount != null)


func _on_pounce() -> void:
	var move: BossMoveData = boss.current_move
	_volley_pounce = (
		boss.runner.phase == AttackRunner.Phase.RECOVERY
		and move != null
		and move.id == &"javelin_volley"
	)
	note("pounce from %s recovery=%s" % [move.id if move != null else &"-", _volley_pounce])


func _on_player_hit(info: DamageInfo) -> void:
	var attack: String = info.attack.resource_name if info.attack != null else "?"
	note("hit by %s (%.0f) in %s" % [attack, info.amount, player.state_machine.current_state_name])


func _on_engaged(_boss: Node) -> void:
	engaged_at = game_time
	ended_at = -1.0
	phase2_at = -1.0


func _on_phase(_boss: Node, phase: int) -> void:
	max_phase = maxi(max_phase, phase)
	if phase >= 2 and phase2_at < 0.0:
		phase2_at = game_time


func _on_defeated(_boss: Node) -> void:
	ended_at = game_time


func _on_died() -> void:
	deaths += 1
	if ended_at < 0.0:
		ended_at = game_time


func _on_flask(_actor: Node) -> void:
	flask_uses += 1
