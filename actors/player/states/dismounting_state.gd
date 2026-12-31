class_name DismountingState
extends PlayerState
## Stepping down beside the cat: the rider lands next to it and is free after
## `MountStats.dismount_duration`.

var _duration: float = 0.0
var _elapsed: float = 0.0
var _from_seat := Vector3.ZERO


func enter(_previous_state_name: StringName = &"") -> void:
	var cat: CatMount = player.mount
	_duration = cat.stats.dismount_duration if cat != null else 0.0
	_elapsed = 0.0
	_from_seat = Vector3.ZERO
	if cat != null:
		# Landing and collision are immediate. Keep the mesh where it was for the
		# first frame and bring it over the flank to the actual landing point.
		var seat := player.model.global_position
		cat.detach_rider(false)
		_from_seat = player.model.to_local(seat)
		player.animator.pose_rider(1.0, _from_seat, true)


func exit() -> void:
	player.animator.pose_rider()


func physics_update(delta: float) -> void:
	if player.mount != null:
		# The exit closed on entry. Never locomote a still-attached rider.
		state_machine.transition_to(&"Mounted")
		return
	player.locomote(Vector3.ZERO, player.stats.deceleration, delta)
	_elapsed += delta
	var progress := clampf(_elapsed / maxf(0.01, _duration), 0.0, 1.0)
	var step := smoothstep(0.0, 1.0, progress)
	var lift := Vector3.UP * sin(PI * step) * 0.24
	player.animator.pose_rider(1.0 - step, (1.0 - step) * _from_seat + lift, true)
	if _elapsed >= _duration:
		state_machine.transition_to(&"Idle")
