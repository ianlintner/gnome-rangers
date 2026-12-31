extends GutTest
## 1280x720 layout regression: menus centred, controls columns aligned, and the
## prompt / boss bar / HUD overlay card sharing no pixels. Geometry is measured
## from laid-out global rects in a host SubViewport, never from offset constants.

const SIZE: Vector2 = Vector2(1280.0, 720.0)
const CENTER_TOLERANCE: float = 4.0
const COLUMN_TOLERANCE: float = 1.0

const CONTROLS_PAGE: PackedScene = preload("res://ui/menus/controls_page.tscn")
const MENUS: Array[PackedScene] = [
	preload("res://ui/menus/title.tscn"),
	preload("res://ui/menus/pause.tscn"),
	preload("res://ui/menus/death.tscn"),
	preload("res://ui/menus/victory.tscn"),
	CONTROLS_PAGE,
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
		assert_gte(hint.get_theme_font_size(&"font_size"), 16, "hint is legible")
		assert_gt(
			hint.get_theme_font_size(&"font_size"),
			grid.get_child(3).get_theme_font_size(&"font_size"),
			"hint is more prominent than the body"
		)
		assert_lt(hint.text.length(), 32, "hint is short")
		assert_string_contains(hint.text, "dismiss", "hint says how to dismiss")
		assert_string_contains(hint.text, "E", "names the key")
		assert_string_contains(hint.text, "A", "names the pad button")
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
	_assert_lesson_fits(card)


func test_overlay_card_leaves_bars_prompt_and_reticle_clear_at_720p_and_1080p() -> void:
	for size: Vector2 in [SIZE, Vector2(1920.0, 1080.0)]:
		_host.size = Vector2i(int(size.x), int(size.y))
		var hud: Hud = HUD.instantiate() as Hud
		_host.add_child(hud)
		EventBus.mount_mounted.emit()
		EventBus.aim_changed.emit(true)
		EventBus.mount_prompt_changed.emit(true, false)
		var card: ControlsCard = CARD.instantiate() as ControlsCard
		card.layout_as_hud_overlay()
		hud.add_child(card)
		await _settle()
		var screen: Rect2 = Rect2(Vector2.ZERO, size)
		var card_rect: Rect2 = card.get_global_rect()
		var bars: Rect2 = hud.get_node("BarsPanel").get_global_rect()
		var prompt: Rect2 = hud.get_node("PromptPanel").get_global_rect()
		var reticle: Rect2 = Rect2(size * 0.5 - Vector2(52.0, 52.0), Vector2(104.0, 104.0))
		assert_true(screen.encloses(card_rect), "card on screen at %s" % size)
		assert_true(screen.encloses(bars), "bars on screen at %s" % size)
		_assert_lesson_fits(card)
		assert_false(card_rect.intersects(bars), "card clears the bars at %s" % size)
		assert_false(card_rect.intersects(prompt), "card clears the prompt at %s" % size)
		assert_false(card_rect.intersects(reticle), "card leaves the reticle visible at %s" % size)
		assert_true(hud.reticle_root().visible, "reticle visible")
		assert_false(prompt.intersects(reticle), "prompt clears the reticle at %s" % size)
		hud.free()
	_host.size = Vector2i(int(SIZE.x), int(SIZE.y))


func test_flask_counter_and_boss_poise_bar_fit_at_720p_and_1080p() -> void:
	for size: Vector2 in [SIZE, Vector2(1920.0, 1080.0)]:
		_host.size = Vector2i(int(size.x), int(size.y))
		var hud: Hud = HUD.instantiate() as Hud
		_host.add_child(hud)
		EventBus.boss_engaged.emit(null)
		EventBus.mount_mounted.emit()
		EventBus.aim_changed.emit(true)
		var card: ControlsCard = CARD.instantiate() as ControlsCard
		card.layout_as_hud_overlay()
		hud.add_child(card)
		await _settle()
		var flask: Rect2 = (hud.get_node("FlaskCounter") as Control).get_global_rect()
		var boss: Rect2 = hud.boss_root().get_global_rect()
		var prompt: Rect2 = hud.get_node("PromptPanel").get_global_rect()
		var card_rect: Rect2 = card.get_global_rect()
		var others: Array[Rect2] = [
			hud.get_node("BarsPanel").get_global_rect(),
			card_rect,
			prompt,
			boss,
			Rect2(size * 0.5 - Vector2(52.0, 52.0), Vector2(104.0, 104.0)),
		]
		assert_true(Rect2(Vector2.ZERO, size).encloses(flask), "flask on screen at %s" % size)
		for other: Rect2 in others:
			assert_false(flask.intersects(other), "flask %s clears %s" % [flask, other])
		assert_false(boss.intersects(prompt), "boss %s clears prompt %s" % [boss, prompt])
		assert_false(boss.intersects(card_rect), "boss %s clears card %s" % [boss, card_rect])
		assert_true(Rect2(Vector2.ZERO, size).encloses(boss), "boss on screen at %s" % size)
		var poise: Control = hud.find_child("BossPoiseBar", true, false) as Control
		assert_true(boss.encloses(poise.get_global_rect()), "poise bar inside Boss")
		assert_almost_eq(poise.size.y, BossPoiseBar.BAR_HEIGHT, 0.5)
		_assert_lesson_fits(card)
		assert_gte(prompt.position.y - card_rect.end.y, 8.0, "card keeps its gap to the prompt")
		hud.free()
	_host.size = Vector2i(int(SIZE.x), int(SIZE.y))


func _settle() -> void:
	for _i: int in range(4):
		await get_tree().process_frame


## The first-run lesson and full reference are different layouts. Measure the
## visible rows (including their children), not a hidden sibling's stale rect.
func _assert_lesson_fits(card: ControlsCard) -> void:
	var bounds := card.get_global_rect()
	var captions: Array[String] = []
	for item in card.find_children("*", "Label", true, false):
		var line := item as Label
		if line.is_visible_in_tree():
			captions.append(line.text)
			assert_true(bounds.encloses(line.get_global_rect()), "%s inside lesson" % line.text)
			assert_true(bounds.encloses(line.get_parent().get_global_rect()), "row inside lesson")
	for expected: String in [
		"RANGER BASICS", "Lock on", "Switch target", "All controls", "Dismiss"
	]:
		assert_has(captions, expected)


func test_all_controls_including_cycle_and_pounce_fit_the_visible_pause_card() -> void:
	for size: Vector2i in [Vector2i(SIZE), Vector2i(1920, 1080)]:
		_host.size = size
		var page := CONTROLS_PAGE.instantiate()
		_host.add_child(page)
		await _settle()
		var card := page.get_node("Centre/ControlsCard") as ControlsCard
		var card_rect := card.get_global_rect()
		var glyphs := card.get_node("Rows/Glyphs") as GridContainer
		assert_true(glyphs.is_visible_in_tree())
		assert_true(Rect2(Vector2.ZERO, Vector2(size)).encloses(card_rect))
		assert_true(card_rect.encloses(card.get_node("Rows").get_global_rect()))
		assert_true(card_rect.encloses(glyphs.get_global_rect()), "all rows and header fit")
		assert_eq(glyphs.get_child_count(), 3 * (ControlsCard.GROUPS.size() + 1))
		for cell: Control in glyphs.get_children():
			assert_true(cell.is_visible_in_tree())
			assert_true(card_rect.encloses(cell.get_global_rect()), "cell inside pause reference")
		page.free()
