extends Node3D
## Exercise the real web-tier mount, not a duplicated model or animation.
## godot --audio-driver Dummy --resolution 1280x720 --fixed-fps 60 \
##   --rendering-driver opengl3 res://tools/capture/cat_fit.tscn

const ROOTFALL := preload("res://levels/rootfall_hollow/rootfall_hollow.tscn")
const OUTPUT := "res://out/cat-fit/"
const SIZE := Vector2i(640, 360)
var _cat: CatMount
var _camera: Camera3D
var _fur: ShaderMaterial
var _pad: MeshInstance3D
var _failed := false
var _sheet := Image.create_empty(1280, 1080, false, Image.FORMAT_RGB8)
var _count := 0


func _ready() -> void:
	RenderingServer.render_loop_enabled = false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	if get_viewport().get_visible_rect().size != Vector2(1280, 720):
		push_error("Use --resolution 1280x720 for the paired pixel test.")
		get_tree().quit(1)
		return
	var level := ROOTFALL.instantiate() as RootfallHollow
	level.quality_tier = RootfallHollow.QualityTier.WEB
	add_child(level)
	_cat = level.mount
	var sk := _cat.model.find_child("Skeleton3D", true, false) as Skeleton3D
	_pad = sk.get_node("SaddlePad/Blanket") as MeshInstance3D
	_fur = (sk.get_node("Cat") as MeshInstance3D).get_active_material(0) as ShaderMaterial
	_camera = Camera3D.new()
	_camera.fov = 43
	add_child(_camera)
	await get_tree().process_frame
	await _shot("front", Vector3(-0.54, 1.08, -2.19), Vector3(0, 0.88, -0.61))
	await _shot("side", Vector3(3.25, 1.15, 0.35), Vector3(0, 0.75, 0))
	await _shot("rear", Vector3(1.15, 1.45, 3.65), Vector3(0, 0.8, -0.3))
	var player := level.player
	player.global_position = _cat.to_global(Vector3(1.6, 0, 0.4))
	await get_tree().physics_frame
	await _interact()
	for tick: int in 120:
		await get_tree().physics_frame
		if _cat.rider_seated:
			break
	_check(_cat.rider == player and _cat.rider_seated, "rider seated")
	await _shot("saddle", Vector3(1.15, 1.45, 3.65), Vector3(0, 0.9, -0.3))
	var start := _cat.global_position
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	for tick: int in 38:
		await get_tree().physics_frame
		_check(_cat.seat_transform().origin.distance_to(player.global_position) < 0.005, "seat")
	_check(_cat.global_position.distance_to(start) > 2.0, "gallop distance")
	await _shot("stride", Vector3(3.8, 1.4, -0.75), Vector3(0, 0.95, 0))
	Input.action_release(&"sprint")
	Input.action_release(&"move_forward")
	for tick: int in 48:
		await get_tree().physics_frame
	await _interact()
	for tick: int in 120:
		await get_tree().physics_frame
		if _cat.rider == null:
			break
	_check(_cat.rider == null and player.mount == null, "dismounted")
	for tick: int in 5:
		await get_tree().physics_frame
	_check(player.animator.current_node() != PlayerAnimator.RIDE, "boots down on release")
	await _shot("landing", Vector3(-1.86, 0.82, -2.65), Vector3(-0.5, 0.63, 0))
	_check(_sheet.save_webp(OUTPUT + "cat_fit.webp", true, 0.94) == OK, "contact sheet")
	print("cat fit: views=", _count, " failed=", _failed)
	level.queue_free()
	RenderingServer.render_loop_enabled = true
	_fur = null
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit.call_deferred(1 if _failed else 0)


func _interact() -> void:
	Input.action_press(&"interact")
	await get_tree().physics_frame
	Input.action_release(&"interact")


func _shot(label: String, offset: Vector3, target: Vector3) -> void:
	_camera.look_at_from_position(_cat.to_global(offset), _cat.to_global(target))
	_camera.make_current()
	_camera.force_update_transform()
	await get_tree().process_frame
	var image := _frame()
	_check(image.save_png(OUTPUT + label + ".png") == OK, label)
	# No physics or animation step between a frame and its negative control.
	# Only count markings attributable to the imported texture / actual pad.
	if label in ["front", "side"]:
		var original: Variant = _fur.get_shader_parameter("plain_fur")
		_fur.set_shader_parameter("plain_fur", true)
		var flat := _frame()
		_fur.set_shader_parameter("plain_fur", original)
		_pixels(label, image, flat)
	if label in ["side", "rear"]:
		_pad.hide()
		var bare := _frame()
		_pad.show()
		_pixels(label + " pad", image, bare)
	image.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
	var tile := Vector2i(_count % 2, _count >> 1) * SIZE
	_sheet.blit_rect(image, Rect2i(Vector2i.ZERO, SIZE), tile)
	_count += 1


func _frame() -> Image:
	RenderingServer.force_draw(false)
	var frame := get_viewport().get_texture().get_image()
	frame.convert(Image.FORMAT_RGB8)
	return frame


func _pixels(label: String, actual: Image, control: Image) -> void:
	var gold := 0
	var red := 0
	var eyes := Vector2i.ZERO
	var w := float(actual.get_width())
	var h := float(actual.get_height())
	for y: int in actual.get_height():
		for x: int in actual.get_width():
			var c := actual.get_pixel(x, y)
			if c.r < 0.36 or c.r - c.b < 0.15 or c.r - control.get_pixel(x, y).r < 0.12:
				continue
			if c.g > 0.36 and c.g - c.b > 0.17:
				gold += 1
				# Separate the eye bands; no credit for gold trim lower on the chest.
				if y > h * 0.38 and y < h * 0.54:
					if x > w * 0.46 and x < w * 0.53:
						eyes.x += 1
					if x > w * 0.55 and x < w * 0.62:
						eyes.y += 1
			if c.r - c.g > 0.25:
				red += 1
	print(label, " gold ", gold, " red ", red, " eye regions ", eyes)
	if label == "front":
		_check(eyes.x >= 5 and eyes.y >= 5, "two distinct gold eyes")
	if label.ends_with("pad"):
		_check(red >= 30 and gold >= 40, label + " red and gold trim")
	else:
		_check(red >= 1000, label + " chest and flank markings")


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed = true
		push_error("cat fit: " + label)
