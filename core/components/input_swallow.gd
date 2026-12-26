class_name InputSwallow
extends Node
## Lets UI consume a button press so polling gameplay code does not act on it too.
##
## `Input.action_release` is not enough: Godot stamps a press for the next physics tick, and
## `Input.is_action_just_pressed` stays true there even after the release. Every gameplay
## "just pressed" check therefore polls [method just_pressed] instead.
##
## The one instance (added under the root on first use) watches the raw events that follow:
## key repeat of the consumed press is voided again, a fresh press is let through.

const NODE_NAME := "InputSwallow"

## Action name -> physics frame on which its consumed press would be reported.
static var _frames: Dictionary = {}


## Releases `action` and voids its pending press. Call while handling the press itself.
static func swallow(action: StringName) -> void:
	_ensure_watcher()
	_void_press(action)


## `Input.is_action_just_pressed`, minus presses consumed by [method swallow].
static func just_pressed(action: StringName) -> bool:
	if _frames.get(action, -1) == Engine.get_physics_frames():
		return false
	return Input.is_action_just_pressed(action)


static func _void_press(action: StringName) -> void:
	_frames[action] = Engine.get_physics_frames() + 1
	Input.action_release(action)


static func _ensure_watcher() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	if root.has_node(NODE_NAME):
		return
	var watcher := InputSwallow.new()
	watcher.name = NODE_NAME
	watcher.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(watcher)


func _input(event: InputEvent) -> void:
	if not event.is_pressed():
		return
	for action: StringName in _frames.keys():
		if not event.is_action(action):
			continue
		if event.is_echo():
			# Still the consumed press, held: the repeat has pressed the action again.
			_void_press(action)
		else:
			_frames.erase(action)
