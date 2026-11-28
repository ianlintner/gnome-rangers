class_name MenuBackdropHost
extends Node
## Owns the title flyover. It exists only while no level is loaded: the title and
## its settings/controls sub-screens show it; pause, death, victory and gameplay
## show the real level instead. Keeps this lifecycle out of `main.gd`.

const BACKDROP: PackedScene = preload("res://ui/menus/menu_backdrop.tscn")

var _flow: GameFlow = null
var _backdrop: CanvasLayer = null


func _ready() -> void:
	_flow = get_parent() as GameFlow
	if _flow == null:
		push_error("MenuBackdropHost must be a child of GameFlow")
		return
	_flow.state_changed.connect(_on_state_changed)
	_sync()


func _exit_tree() -> void:
	if _flow != null and _flow.state_changed.is_connected(_on_state_changed):
		_flow.state_changed.disconnect(_on_state_changed)


func _on_state_changed(_state: StringName) -> void:
	_sync()


func _sync() -> void:
	var wanted: bool = _flow.level() == null and _flow.state_name() != &"playing"
	if wanted and _backdrop == null:
		_backdrop = BACKDROP.instantiate() as CanvasLayer
		_backdrop.name = "MenuBackdrop"
		add_child(_backdrop)
	elif not wanted and _backdrop != null:
		_backdrop.free()
		_backdrop = null
