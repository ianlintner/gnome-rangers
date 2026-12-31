class_name MountingState
extends MountedState
## Climbing into the saddle: the body glides onto the cat's saddle bone over
## `MountStats.mount_duration`, then the ride begins.

var _elapsed: float = 0.0


func enter(_previous_state_name: StringName = &"") -> void:
	_elapsed = 0.0
	player.animator.pose_rider(0.0, -player.mounted_model_offset)


func exit() -> void:
	player.animator.pose_rider()


func physics_update(delta: float) -> void:
	if ride_lost():
		return
	_elapsed += delta
	var duration: float = maxf(cat.stats.mount_duration, 0.01)
	var progress := clampf(_elapsed / duration, 0.0, 1.0)
	if not cat.place_rider(progress):
		# An overlap at every visited step leaves no safe exit yet.
		if player.mount == null:
			state_machine.transition_to(&"Idle")
		return
	var lift := smoothstep(0.0, 0.8, progress)
	player.animator.pose_rider(
		smoothstep(0.05, 0.85, progress), (lift - 1.0) * player.mounted_model_offset
	)
	if _elapsed >= duration:
		cat.finish_mounting()
		state_machine.transition_to(&"Mounted")
