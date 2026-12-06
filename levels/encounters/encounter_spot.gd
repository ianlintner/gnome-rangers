class_name EncounterSpot
extends Node3D
## Reusable mob spawner with an Area3D trigger. Spawns its mobs at `_ready`, anchors
## them to their offsets, hands them a one-attacker gate and owns their lifecycle.
## A cleared spot stays cleared until a new run; an uncleared spot revives its mobs
## when the player dies so there is no re-kill farming between rests.

## Emitted once when the player enters the trigger and the fight starts.
signal engaged(player: Node3D)
## Emitted once when the last mob dies.
signal cleared

## Group the on-foot player joins (see [constant Player.GROUP]).
const PLAYER_GROUP: StringName = &"player"
## How close to home a mob must be to count as returned (metres).
const HOME_EPSILON: float = 0.8

## Scenes to spawn, one mob per entry.
@export var mob_scenes: Array[PackedScene] = []
## World-space offsets from the spot centre, paired by index with `mob_scenes`.
## An empty array spreads mobs evenly along the local X axis.
@export var spawn_offsets: Array[Vector3] = []
@export_range(1.0, 60.0, 0.5) var trigger_radius: float = 12.0

var mobs: Array[MobBase] = []
var _engaged: bool = false
var _cleared: bool = false
var _attacker: MobBase = null

@onready var _trigger: Area3D = $Trigger as Area3D
@onready var _trigger_shape: CollisionShape3D = $Trigger/Shape as CollisionShape3D


## True while the spot is engaged (`engaged` fires on entry).
func is_engaged() -> bool:
	return _engaged


## True once every mob has died, until the next run reset (`cleared` fires once).
func is_cleared() -> bool:
	return _cleared


func _ready() -> void:
	if _trigger_shape != null and _trigger_shape.shape is SphereShape3D:
		(_trigger_shape.shape as SphereShape3D).radius = trigger_radius
	if _trigger != null:
		_trigger.body_entered.connect(_on_body_entered)
	EventBus.player_died.connect(_on_player_died)
	GameState.run_reset.connect(_on_run_reset)
	_spawn_mobs()


func _exit_tree() -> void:
	if EventBus.player_died.is_connected(_on_player_died):
		EventBus.player_died.disconnect(_on_player_died)
	if GameState.run_reset.is_connected(_on_run_reset):
		GameState.run_reset.disconnect(_on_run_reset)


func _spawn_mobs() -> void:
	for i: int in range(mob_scenes.size()):
		var packed: PackedScene = mob_scenes[i]
		if packed == null:
			continue
		var mob := packed.instantiate() as MobBase
		if mob == null:
			continue
		add_child(mob)
		var offset: Vector3 = spawn_offsets[i] if i < spawn_offsets.size() else _default_offset(i)
		mob.home_position = global_position + offset
		mob.global_position = mob.home_position
		mob.attack_gate = Callable(self, "_may_attack").bind(mob)
		mob.state_machine.state_changed.connect(_on_mob_state_changed.bind(mob))
		mob.health.died.connect(_on_mob_died)
		mobs.append(mob)


func _default_offset(index: int) -> Vector3:
	var centre: float = float(mob_scenes.size() - 1) * 0.5
	return Vector3((float(index) - centre) * 2.0, 0.0, 0.0)


## The player that `body` represents: the player itself or the cat's rider.
func _player_for(body: Node3D) -> Node3D:
	if body == null:
		return null
	if body.is_in_group(PLAYER_GROUP):
		return body
	var cat := body as CatMount
	if cat != null and cat.rider != null:
		return cat.rider
	return null


func _on_body_entered(body: Node3D) -> void:
	var player: Node3D = _player_for(body)
	if player == null or _engaged or _cleared:
		return
	var any_live: bool = false
	for mob: MobBase in mobs:
		if mob == null or not is_instance_valid(mob) or mob.health.is_dead():
			continue
		any_live = true
		mob.engage(player)
	if not any_live:
		return
	_engaged = true
	engaged.emit(player)


func _physics_process(_delta: float) -> void:
	if not _engaged:
		return
	var any_live: bool = false
	for mob: MobBase in mobs:
		if mob == null or not is_instance_valid(mob) or mob.health.is_dead():
			continue
		any_live = true
		if (
			mob.engaged
			or mob.returning_home
			or mob.global_position.distance_to(mob.home_position) > HOME_EPSILON
		):
			return
	if not any_live or _attacker == null:
		_engaged = false


## Gate installed on every mob. The token is claimed synchronously when the
## state machine transitions into Attack, so two mobs cannot both pass it.
func _may_attack(mob: MobBase) -> bool:
	return _attacker == null or _attacker == mob


func _on_mob_state_changed(_from: StringName, to: StringName, mob: MobBase) -> void:
	if to == &"Attack":
		if _attacker == null:
			_attacker = mob
	elif _attacker == mob:
		_attacker = null


func _on_mob_died() -> void:
	if _cleared:
		return
	for mob: MobBase in mobs:
		if mob == null or not is_instance_valid(mob) or not mob.health.is_dead():
			return
	_cleared = true
	if _attacker != null:
		_attacker = null
	_engaged = false
	cleared.emit()
	EventBus.encounter_cleared.emit(self)


func _on_player_died() -> void:
	if _cleared:
		return
	_revive_mobs()


func _on_run_reset() -> void:
	_cleared = false
	_revive_mobs()


func _revive_mobs() -> void:
	_attacker = null
	_engaged = false
	for mob: MobBase in mobs:
		if mob == null or not is_instance_valid(mob):
			continue
		mob.revive_at_home()
