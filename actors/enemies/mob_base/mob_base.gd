class_name MobBase
extends BossBase
## Reusable small enemy built from the boss component stack. Unlike a boss, a mob
## never wins the run on death and never subscribes to the global reset signals:
## the encounter spot owns its revive/clear lifecycle. Mobs leash to their home so
## a player who runs past can escape, and a spot can open/close their attack gate.

## Only the roaming prefabs opt in to contact with the on-foot ranger.
const PLAYER_BODY := 2

## Spot anchor this mob returns to when the player leaves the leash.
@export var home_position: Vector3 = Vector3.ZERO
## Horizontal distance beyond which the mob drops its target and walks home.
@export_range(0.0, 100.0, 0.5) var leash_radius: float = 20.0
## Assignable one-attacker token hook. An unset gate means the mob may attack.
var attack_gate: Callable = Callable()

var returning_home: bool = false
var _home_marker: Node3D = null
## Collision layer while alive; cleared on death so a corpse never blocks the ranger or the cat.
var _live_collision_layer: int = 0
var _blocked_player: bool = false


func _ready() -> void:
	if home_position == Vector3.ZERO:
		home_position = global_position
	if stats != null:
		poise.apply_stats(stats)
	_live_collision_layer = collision_layer
	_blocked_player = get_collision_mask_value(PLAYER_BODY)
	super._ready()


func _on_died() -> void:
	super._on_died()
	# A fallen mob must not become a permanent obstacle: the cat has the mob layer in its
	# mask and a corpse at an encounter spot pins it for the rest of the run.
	collision_layer = 0
	set_collision_mask_value(PLAYER_BODY, false)


func _is_arena_boss() -> bool:
	return false


func _announce_defeat() -> void:
	# EventBus.actor_died already fired from HealthComponent; no boss/win signal.
	pass


func _connect_resets() -> void:
	# Encounter spots own mob resets (run_reset revives all, player_died only uncleared).
	pass


func may_start_attack() -> bool:
	if not attack_gate.is_valid():
		return true
	return bool(attack_gate.call())


func _physics_process(delta: float) -> void:
	if defeated or health.is_dead():
		super._physics_process(delta)
		return
	_check_leash()
	if returning_home:
		_walk_home(delta)
	super._physics_process(delta)


## A mob engaged mid-return drops the walk-home order immediately. BossBase.engage
## ignores calls while already engaged, so this also handles encounter spots that
## re-issue the same target after a leash-out.
func engage(new_target: Node3D) -> void:
	returning_home = false
	super.engage(new_target)


## Drops the target when it leaves the leash so the mob can walk back to its anchor.
func _check_leash() -> void:
	if defeated or health.is_dead() or target == null or not engaged:
		return
	if distance_to_target() > leash_radius:
		engaged = false
		target = null
		returning_home = true
		runner.cancel()
		current_move = null
		if state_machine.current_state_name != &"Dead":
			state_machine.transition_to(&"Idle")


func _walk_home(delta: float) -> void:
	var to_home: Vector3 = home_position - global_position
	to_home.y = 0.0
	if to_home.length() <= 0.6:
		returning_home = false
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var heading: Vector3 = to_home.normalized()
	velocity.x = heading.x * walk_speed
	velocity.z = heading.z * walk_speed
	if _home_marker == null:
		_home_marker = Node3D.new()
		_home_marker.name = "HomeMarker"
		add_child(_home_marker)
	_home_marker.global_position = home_position
	brain.turn_toward(self, _home_marker, delta)


## Revives a dead mob at its spot anchor with full health and no engagement.
func revive_at_home() -> void:
	global_position = home_position
	velocity = Vector3.ZERO
	reset_boss()


func reset_boss() -> void:
	# No "won" latch: a mob can be revived by its spot at any time.
	defeated = false
	collision_layer = _live_collision_layer
	set_collision_mask_value(PLAYER_BODY, _blocked_player)
	returning_home = false
	engaged = false
	target = null
	current_move = null
	speed_multiplier = 1.0
	health.invulnerable = false
	if lock_target != null:
		lock_target.enabled = true
	health.reset()
	poise.reset()
	brain.reset()
	phase_controller.reset()
	runner.cancel()
	_close_shockwave()
	state_machine.transition_to(&"Idle")
