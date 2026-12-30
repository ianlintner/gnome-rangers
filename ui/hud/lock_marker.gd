class_name LockMarker
extends Node2D
## Hollow sight with a dark outer stroke for both pale sky and dark armour.
## Resolve the announced actor's active lock point once, not its origin at its feet.

const RADIUS := 16.0

var _point: Node


func _init() -> void:
	name = "LockOn"
	visible = false


func track(actor: Node) -> void:
	_point = actor if is_instance_valid(actor) else null
	if _point != null:
		for child in actor.get_children():
			if child is LockOnTarget and child.is_locked:
				_point = child
				break
	visible = _point != null


func project(camera: Camera3D, center: Vector2) -> void:
	if not is_instance_valid(_point) or not _point.is_inside_tree():
		hide()
		return
	if camera == null or not (_point is Node3D):
		position = center
		show()
		return
	var world_point := (_point as Node3D).global_position
	if _point is LockOnTarget:
		world_point = _point.get_lock_position()
	visible = not camera.is_position_behind(world_point)
	if visible:
		var margin := Vector2.ONE * (RADIUS + 5.0)
		var corner := get_viewport().get_visible_rect().size - margin
		position = camera.unproject_position(world_point).clamp(margin, corner)


func _draw() -> void:
	var ring := PackedVector2Array()
	for tip: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
		ring.append(tip * RADIUS)
	draw_polyline(ring, Palette.FOREST_SHADOW, 7.0, true)
	draw_polyline(ring, Palette.RIM_LIGHT, 3.0, true)
	draw_circle(Vector2.ZERO, 4.0, Palette.FOREST_SHADOW)
	draw_circle(Vector2.ZERO, 2.5, Palette.BLANKET_OCHRE)
