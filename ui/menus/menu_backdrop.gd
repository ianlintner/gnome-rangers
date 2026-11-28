class_name MenuBackdrop
extends CanvasLayer
## Slow camera flyover of Rootfall Hollow behind the title screen.
##
## The level is instanced with `spawn_actors = false` and its processing disabled:
## no player, no boss, no input and no gameplay simulation. Only this script's
## camera moves. The host frees the whole layer when a run starts.

const LEVEL: PackedScene = preload("res://levels/rootfall_hollow/rootfall_hollow.tscn")
## Seconds for one full pass of the camera along the first part of the path.
const LOOP_SECONDS: float = 48.0
const CAMERA_HEIGHT: float = 6.0
const LOOK_AHEAD: float = 0.14
const SIDE_SWAY: float = 3.0

var _level: Node = null
var _elapsed: float = 0.0

@onready var _viewport: SubViewport = $ViewportContainer/Viewport
@onready var _camera: Camera3D = $ViewportContainer/Viewport/FlyoverCamera


func _ready() -> void:
	_level = LEVEL.instantiate()
	_level.set(&"spawn_actors", false)
	# The flyover is visual only: never start the level's ambient loop a second
	# time, and never keep its stream referenced after the backdrop is freed.
	var ambient: AudioStreamPlayer = (
		_level.find_child("AmbientLoop", true, false) as AudioStreamPlayer
	)
	if ambient != null:
		ambient.autoplay = false
		ambient.stream = null
	_viewport.add_child(_level)
	_level.process_mode = Node.PROCESS_MODE_DISABLED
	_camera.make_current()
	_fly(0.0)


func _process(delta: float) -> void:
	_elapsed = fmod(_elapsed + delta, LOOP_SECONDS)
	_fly(_elapsed / LOOP_SECONDS)


func _fly(t: float) -> void:
	var start: Vector3 = RootfallLayout.path_point(0)
	var end: Vector3 = RootfallLayout.path_point(3)
	var position: Vector3 = start.lerp(end, t)
	position.y = CAMERA_HEIGHT
	position.x += sin(t * TAU) * SIDE_SWAY
	var look: Vector3 = start.lerp(end, minf(t + LOOK_AHEAD, 1.0))
	look.y = 2.0
	_camera.global_position = position
	_camera.look_at(look)
