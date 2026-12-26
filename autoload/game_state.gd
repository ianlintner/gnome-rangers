extends Node
## Global run state, autoloaded as `GameState`.
##
## Deliberately small: it holds the last rested checkpoint, the transform the
## player respawns at, and the current boss reset tokens. It is not a general
## gameplay singleton — everything else belongs in a component or a state.

## Emitted when a checkpoint becomes the active respawn point.
signal checkpoint_set(checkpoint: Node)

## Emitted after `reset_run`, so listeners can put the world back to its start.
signal run_reset

## The checkpoint node the player last rested at, or null before the first rest.
var checkpoint: Node = null

## Where the player is placed on respawn. Falls back to `spawn_transform`.
var respawn_transform: Transform3D = Transform3D.IDENTITY

## Where the level starts the player when no checkpoint has been set.
var spawn_transform: Transform3D = Transform3D.IDENTITY

## Monotonic counter bumped whenever the world should reset (death, new run).
## Bosses and other world state watch this instead of being reset directly.
var reset_token: int = 0

## True from `reset_run` until `clear`; gating Continue needs a run to resume.
var run_active: bool = false

## Which act the run is in: 1 Rootfall Hollow, 2 Briar Hollow.
var current_act: int = 1

var _boss_defeated: bool = false
# A rested camp may sit on an identity transform, so the transform alone cannot say.
var _has_respawn: bool = false


## Records `checkpoint` as the active respawn point and copies its transform.
func set_checkpoint(checkpoint_node: Node, transform: Transform3D) -> void:
	checkpoint = checkpoint_node
	respawn_transform = transform
	_has_respawn = true
	checkpoint_set.emit(checkpoint_node)


## Called on death: returns the player to the last rested checkpoint.
func respawn_transform_for_player() -> Transform3D:
	if checkpoint != null and is_instance_valid(checkpoint) and checkpoint is Node3D:
		return (checkpoint as Node3D).global_transform
	return respawn_transform if _has_respawn else spawn_transform


## Drops the level-owned checkpoint node while keeping its transform, so a
## Continue after Quit to title still knows where the player was.
func detach_checkpoint() -> void:
	checkpoint = null


## True when a New Game or a checkpoint has created something to continue.
func has_resume_point() -> bool:
	return run_active or checkpoint != null


## Tells every listener to put the world back to its starting state.
func reset_run() -> void:
	run_active = true
	_boss_defeated = false
	reset_token += 1
	run_reset.emit()


## Starts `act` from its own starting camp: the previous level's checkpoint and
## transforms are dropped, then the world resets.
func begin_act(act: int) -> void:
	current_act = maxi(act, 1)
	checkpoint = null
	respawn_transform = Transform3D.IDENTITY
	spawn_transform = Transform3D.IDENTITY
	_has_respawn = false
	reset_run()


## Marks the run as won. The victory screen listens for `EventBus.game_won`.
func mark_won() -> void:
	if _boss_defeated:
		return
	_boss_defeated = true
	EventBus.game_won.emit()


func is_won() -> bool:
	return _boss_defeated


## Test helper: clears all run state without emitting signals.
func clear() -> void:
	checkpoint = null
	respawn_transform = Transform3D.IDENTITY
	spawn_transform = Transform3D.IDENTITY
	reset_token = 0
	current_act = 1
	_boss_defeated = false
	_has_respawn = false
	run_active = false
