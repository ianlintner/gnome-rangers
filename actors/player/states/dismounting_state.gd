class_name DismountingState
extends PlayerState
## Stepping down beside the cat: the rider lands next to it and is free after
## `MountStats.dismount_duration`.

var _remaining: float = 0.0


func enter(_previous_state_name: StringName = &"") -> void:
	var cat: CatMount = player.mount
	_remaining = cat.stats.dismount_duration if cat != null else 0.0
	if cat != null:
		cat.detach_rider(false)


func physics_update(delta: float) -> void:
	if player.mount != null:
		# The exit closed on entry. Never locomote a still-attached rider.
		state_machine.transition_to(&"Mounted")
		return
	player.locomote(Vector3.ZERO, player.stats.deceleration, delta)
	_remaining -= delta
	if _remaining <= 0.0:
		state_machine.transition_to(&"Idle")
