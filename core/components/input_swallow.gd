class_name InputSwallow
extends RefCounted
## Lets UI consume a button press so polling gameplay code does not act on it too.
##
## `Input.action_release` is not enough: Godot stamps a press for the next physics tick, and
## `Input.is_action_just_pressed` stays true there even after the release. Gameplay that shares
## a button with a dismissable overlay polls [method just_pressed] instead.

## Action name -> physics frame on which its consumed press would be reported.
static var _frames: Dictionary = {}


## Releases `action` and voids its pending press. Call while handling the press itself.
static func swallow(action: StringName) -> void:
	_frames[action] = Engine.get_physics_frames() + 1
	Input.action_release(action)


## `Input.is_action_just_pressed`, minus presses consumed by [method swallow].
static func just_pressed(action: StringName) -> bool:
	if _frames.get(action, -1) == Engine.get_physics_frames():
		return false
	return Input.is_action_just_pressed(action)
