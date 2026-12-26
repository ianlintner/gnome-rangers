class_name InputSwallow
extends Node
## Lets UI consume a button press so polling gameplay code does not act on it too.
##
## `Input.action_release` is not enough: Godot stamps a press for the next physics tick, and
## `Input.is_action_just_pressed` stays true there even after the release. Every gameplay
## "just pressed" check therefore polls [method just_pressed] instead.
##
## The one instance (added under the root on first use) watches the raw events that follow.
## The consumed physical press stays consumed until that key or button is released: its key
## repeats are voided, while a fresh press, on this or another binding, is let through.

const NODE_NAME := "InputSwallow"

## Action name -> physics frame on which its consumed press would be reported.
static var _frames: Dictionary = {}
## Action name -> id of the physical input whose press was consumed and is still held.
static var _consumed: Dictionary = {}
## Action name -> {id: true} for other bindings pressed since, and still held.
static var _others: Dictionary = {}


## Releases `action` and voids its pending press. Call while handling `event`, the press itself.
static func swallow(action: StringName, event: InputEvent) -> void:
	_ensure_watcher()
	_consumed[action] = _press_id(event)
	_others[action] = {}
	_void_press(action)


## `Input.is_action_just_pressed`, minus presses consumed by [method swallow].
static func just_pressed(action: StringName) -> bool:
	if _frames.get(action, -1) == Engine.get_physics_frames():
		return false
	return Input.is_action_just_pressed(action)


static func _void_press(action: StringName) -> void:
	_frames[action] = Engine.get_physics_frames() + 1
	Input.action_release(action)


## Which physical key, button or axis `event` comes from.
static func _press_id(event: InputEvent) -> String:
	var code: int = 0
	if event is InputEventKey:
		var key: InputEventKey = event
		code = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	elif event is InputEventJoypadButton:
		code = (event as InputEventJoypadButton).button_index
	elif event is InputEventMouseButton:
		code = (event as InputEventMouseButton).button_index
	elif event is InputEventJoypadMotion:
		code = (event as InputEventJoypadMotion).axis
	return "%s:%d:%d" % [event.get_class(), event.device, code]


static func _ensure_watcher() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	if root.has_node(NODE_NAME):
		return
	var watcher := InputSwallow.new()
	watcher.name = NODE_NAME
	watcher.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(watcher)


func _input(event: InputEvent) -> void:
	var id: String = _press_id(event)
	# _frames lists every action ever swallowed; _consumed only those still held.
	for action: StringName in _frames.keys():
		if not event.is_action(action):
			continue
		var others: Dictionary = _others[action]
		var is_consumed: bool = _consumed.get(action, "") == id
		if not event.is_pressed():
			others.erase(id)
			if is_consumed:
				_consumed.erase(action)
		elif event.is_echo():
			# The repeat has pressed the action again. While another binding holds it there
			# is no new edge, and releasing it would drop that binding's press.
			if is_consumed and others.is_empty():
				_void_press(action)
		else:
			# A fresh press is reported, even on the tick the consumed one was due.
			_frames[action] = -1
			if is_consumed:
				_consumed.erase(action)
			else:
				others[id] = true
