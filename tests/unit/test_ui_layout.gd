extends GutTest
## 1280x720 layout regression: menus centred, controls columns aligned, and the
## prompt / boss bar / HUD overlay card sharing no pixels. Geometry is measured
## from laid-out global rects in a host SubViewport, never from offset constants.

const SIZE: Vector2 = Vector2(1280.0, 720.0)
const CENTER_TOLERANCE: float = 4.0
const COLUMN_TOLERANCE: float = 1.0

const MENUS: Array[PackedScene] = [
	preload("res://ui/menus/title.tscn"),
	preload("res://ui/menus/pause.tscn"),
	preload("res://ui/menus/death.tscn"),
	preload("res://ui/menus/victory.tscn"),
	preload("res://ui/menus/controls_page.tscn"),
]
const CARD: PackedScene = preload("res://ui/hud/controls_card.tscn")
const HUD: PackedScene = preload("res://ui/hud/hud.tscn")

var _host: SubViewport = null


func before_each() -> void:
	GameState.clear()
	_host = SubViewport.new()
	_host.size = Vector2i(int(SIZE.x), int(SIZE.y))
	_host.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(_host)


func after_each() -> void:
	EventBus.boss_defeated.emit(null)
	MusicDirector.boss_player().stop()
	GameState.clear()
	if is_instance_valid(_host):
		_host.free()
	_host = null


func test_each_menu_centres_its_stack_at_1280x720() -> void:
	for packed: PackedScene in MENUS:
		var menu: Control = packed.instantiate() as Control
		_host.add_child(menu)
		await _settle()
		var centre: Control = menu.get_node("Centre") as Control
		var rect: Rect2 = centre.get_global_rect()
		var centre_point: Vector2 = rect.get_center()
		assert_almost_eq(
			centre_point.x, SIZE.x * 0.5, CENTER_TOLERANCE, "%s centre x" % menu.scene_file_path
		)
		assert_almost_eq(
			centre_point.y, SIZE.y * 0.5, CENTER_TOLERANCE, "%s centre y" % menu.scene_file_path
		)
		if not absf(centre_point.y - SIZE.y * 0.5) <= CENTER_TOLERANCE:
			assert_true(
				Rect2(Vector2.ZERO, SIZE).encloses(rect), "%s fits on-screen" % menu.scene_file_path
			)
		menu.free()


func test_controls_card_headers_sit_over_their_columns() -> void:
	var card: ControlsCard = CARD.instantiate() as ControlsCard
	_host.add_child(card)
	await _settle()
	var grid: GridContainer = card.get_node("Rows/Glyphs") as GridContainer
	assert_not_null(grid, "Glyphs grid exists")
	if grid == null:
		return
	var expected: Array[String] = ["ACTION", "KB / MOUSE", "GAMEPAD"]
	for i: int in range(expected.size()):
		var header: Label = grid.get_child(i) as Label
		assert_not_null(header, "header %d is a Label" % i)
		if header == null:
			continue
		assert_eq(header.text, expected[i], "header %d text" % i)
		var cell: Control = grid.get_child(i + expected.size()) as Control
		assert_not_null(cell, "row 1 cell %d exists" % i)
		if cell == null:
			continue
		assert_almost_eq(
			header.global_position.x,
			cell.global_position.x,
			COLUMN_TOLERANCE,
			"header %d aligns with its column" % i
		)
	var hint: Label = card.get_node("Rows/DismissHint") as Label
	assert_not_null(hint, "dismiss hint exists")
	if hint != null:
		assert_gte(hint.get_theme_font_size(&"font_size"), 12, "hint is legible")
		var keys: String = ControlsCard.glyphs_for_actions(ControlsCard.CONFIRM_ACTIONS, false)
		var pad: String = ControlsCard.glyphs_for_actions(ControlsCard.CONFIRM_ACTIONS, true)
		assert_string_contains(hint.text, "dismiss", "hint says how to dismiss")
		assert_string_contains(hint.text, keys, "hint names the bound keyboard keys")
		assert_string_contains(hint.text, pad, "hint names the bound gamepad button")
	card.free()


func test_hud_prompt_boss_and_overlay_card_do_not_overlap() -> void:
	var hud: Hud = HUD.instantiate() as Hud
	_host.add_child(hud)
	EventBus.boss_engaged.emit(null)
	var prompt: PromptPanel = hud.get_node("PromptPanel") as PromptPanel
	assert_not_null(prompt, "HUD owns a prompt panel")
	var card: ControlsCard = CARD.instantiate() as ControlsCard
	card.layout_as_hud_overlay()
	hud.add_child(card)
	await _settle()
	var screen: Rect2 = Rect2(Vector2.ZERO, SIZE)
	var prompt_rect: Rect2 = prompt.get_global_rect()
	var boss_rect: Rect2 = hud.boss_root().get_global_rect()
	var card_rect: Rect2 = card.get_global_rect()
	assert_true(prompt.is_prompt_visible(), "fog prompt is on screen")
	assert_true(hud.boss_root().visible, "boss bar is on screen")
	assert_false(
		prompt_rect.intersects(boss_rect),
		"prompt clears the boss bar: %s / %s" % [prompt_rect, boss_rect]
	)
	assert_false(
		prompt_rect.intersects(card_rect),
		"prompt clears the controls card: %s / %s" % [prompt_rect, card_rect]
	)
	assert_false(
		boss_rect.intersects(card_rect),
		"boss bar clears the controls card: %s / %s" % [boss_rect, card_rect]
	)
	assert_true(screen.encloses(prompt_rect), "prompt fits on-screen: %s" % prompt_rect)
	assert_true(screen.encloses(boss_rect), "boss bar fits on-screen: %s" % boss_rect)
	assert_true(screen.encloses(card_rect), "controls card fits on-screen: %s" % card_rect)
	var glyphs: GridContainer = card.get_node("Rows/Glyphs") as GridContainer
	var hint: Label = card.get_node("Rows/DismissHint") as Label
	assert_true(
		card_rect.encloses(glyphs.get_global_rect()),
		"12 rows and header fit in card: %s / %s" % [glyphs.get_global_rect(), card_rect]
	)
	assert_true(
		card_rect.encloses(hint.get_global_rect()),
		"hint fits in card: %s / %s" % [hint.get_global_rect(), card_rect]
	)


func _settle() -> void:
	for _i: int in range(4):
		await get_tree().process_frame
