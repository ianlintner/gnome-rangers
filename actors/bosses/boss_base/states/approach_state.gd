class_name BossApproachState
extends BossState
## Closes distance until a move becomes eligible; turns with a limited turn rate.
## A bounded unstick rule side-steps arena cover: when the boss barely moves despite walking,
## it detours sideways for a short time, alternating sides, then resumes the straight line.

## Fraction of the expected per-frame travel below which the boss counts as blocked.
const BLOCKED_FRACTION: float = 0.25
## Seconds of continuous blocking before a detour starts.
const STALL_TIME: float = 0.4
## Seconds a detour lasts.
const DETOUR_TIME: float = 1.2
## Detours lengthen with each consecutive stall; after this many the boss tries the other side.
const MAX_STREAK: int = 4
## Seconds of free walking that end a stall streak.
const CLEAR_TIME: float = 2.0

var _last_position: Vector3 = Vector3.ZERO
var _expected_step: float = 0.0
var _blocked_for: float = 0.0
var _detour_left: float = 0.0
var _detour_side: float = 1.0
var _streak: int = 0
var _free_for: float = 0.0


func enter(_previous: StringName = &"") -> void:
	# Stall state deliberately survives re-entry: a pinned boss keeps alternating Approach and
	# Attack, and a reset here would hide the stall.
	_expected_step = 0.0
	if boss != null:
		_last_position = boss.global_position


func physics_update(delta: float) -> void:
	if boss == null or boss.target == null:
		return
	boss.face_target(delta)
	var distance: float = boss.distance_to_target()
	if boss.may_start_attack() and not boss.brain.available_moves(distance).is_empty():
		if boss.choose_move() != null:
			state_machine.transition_to(&"Attack")
			return
	var direction: Vector3 = boss.target.global_position - boss.global_position
	direction.y = 0.0
	if direction.length() > boss.approach_stop_distance:
		var heading: Vector3 = _steer(direction.normalized(), delta)
		var speed: float = boss.walk_speed * boss.speed_multiplier
		boss.velocity.x = heading.x * speed
		boss.velocity.z = heading.z * speed
		_expected_step = speed * delta
	else:
		_expected_step = 0.0
		_blocked_for = 0.0
		boss.velocity.x = 0.0
		boss.velocity.z = 0.0
		if distance > 0.0:
			state_machine.transition_to(&"Strafe")


## Returns the walking heading: straight at the target, or sideways while detouring cover.
func _steer(toward: Vector3, delta: float) -> Vector3:
	var moved: Vector3 = boss.global_position - _last_position
	moved.y = 0.0
	_last_position = boss.global_position
	var blocked: bool = _expected_step > 0.0 and moved.length() < _expected_step * BLOCKED_FRACTION
	if blocked:
		_blocked_for += delta
	else:
		_blocked_for = 0.0
		_free_for += delta
		if _free_for >= CLEAR_TIME:
			_streak = 0
	var side := Vector3(-toward.z, 0.0, toward.x)
	if _detour_left > 0.0:
		if _blocked_for >= STALL_TIME:
			# The side-step is walled in too: try the other way round.
			_blocked_for = 0.0
			_detour_side *= -1.0
			_streak = 1
			_detour_left = DETOUR_TIME
		_detour_left -= delta
		return (side * _detour_side + toward * 0.25).normalized()
	if _blocked_for >= STALL_TIME:
		_blocked_for = 0.0
		_free_for = 0.0
		_streak += 1
		if _streak > MAX_STREAK:
			_streak = 1
			_detour_side *= -1.0
		_detour_left = DETOUR_TIME * _streak
		return side * _detour_side
	return toward
