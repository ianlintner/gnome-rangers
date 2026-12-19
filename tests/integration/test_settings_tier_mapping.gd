extends GutTest
## Settings → GameFlow → live RootfallHollow quality tier. Regression for the
## inverted mapping that made the default HIGH setting render the DEV tier.

const MAIN: PackedScene = preload("res://main.tscn")
const TIER_CFG: String = "user://test_settings_tier.cfg"

var _main: Node = null


func before_each() -> void:
	GameState.clear()
	Settings.discard_test_config(TIER_CFG)
	Settings.configure_for_tests(TIER_CFG)
	_main = MAIN.instantiate() as Node
	add_child_autofree(_main)


func after_each() -> void:
	_main.free()
	get_tree().paused = false
	GameState.clear()
	Settings.configure_for_tests(Settings.DEFAULT_PATH)
	Settings.discard_test_config(TIER_CFG)


func _level_tier() -> int:
	return (_main.level() as RootfallHollow).quality_tier


func _write_saved_tier(value: int) -> void:
	var config := ConfigFile.new()
	config.set_value("video", "quality_tier", value)
	config.save(TIER_CFG)


func _press_graphics(menu: Node) -> void:
	for button: Button in menu.buttons():
		if button.text.begins_with("Graphics"):
			button.pressed.emit()
			return
	fail_test("no Graphics button")


func test_clean_profile_starts_level_on_dev() -> void:
	_main.start_new_game()
	assert_eq(_level_tier(), RootfallHollow.QualityTier.DEV, "no cfg -> Performance")


func test_cfg_without_video_key_starts_on_dev() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "master_volume", 0.5)
	config.save(TIER_CFG)
	_main.start_new_game()
	assert_eq(_level_tier(), RootfallHollow.QualityTier.DEV)


func test_saved_values_map_to_actual_level_tier() -> void:
	var expected: Dictionary = {
		0: RootfallHollow.QualityTier.DEV,
		1: RootfallHollow.QualityTier.HIGH,
		2: RootfallHollow.QualityTier.HIGH,
	}
	for saved: int in expected:
		_write_saved_tier(saved)
		_main.start_new_game()
		assert_eq(_level_tier(), expected[saved], "saved %d" % saved)


func test_toggle_from_title_saves_reloads_and_reaches_level() -> void:
	_main.open_settings(&"title")
	var menu: Node = _main.current_menu()
	assert_eq(menu.option_labels()[7], "Graphics: Performance")
	_press_graphics(menu)
	assert_eq(menu.option_labels()[7], "Graphics: Quality")
	var reloaded := Settings.new()
	reloaded.load()
	assert_eq(reloaded.quality_tier, Settings.TIER_HIGH, "persisted")
	_main.start_new_game()
	assert_eq(_level_tier(), RootfallHollow.QualityTier.HIGH)


func test_toggle_from_pause_applies_live_and_cycles_two_modes_only() -> void:
	_main.start_new_game()
	assert_eq(_level_tier(), RootfallHollow.QualityTier.DEV)
	_main.pause()
	_main.open_settings(&"paused")
	var menu: Node = _main.current_menu()
	_press_graphics(menu)
	assert_eq(_level_tier(), RootfallHollow.QualityTier.HIGH, "Quality applied live")
	_press_graphics(menu)
	assert_eq(_level_tier(), RootfallHollow.QualityTier.DEV, "second press returns, no 3rd mode")
	assert_eq(menu.option_labels()[7], "Graphics: Performance")


func test_legacy_ultra_shows_quality_and_toggles_to_performance() -> void:
	_write_saved_tier(2)
	_main.open_settings(&"title")
	var menu: Node = _main.current_menu()
	assert_eq(menu.option_labels()[7], "Graphics: Quality")
	_press_graphics(menu)
	assert_eq(menu.option_labels()[7], "Graphics: Performance")


func test_settings_quality_tier_reaches_live_level() -> void:
	var settings := Settings.new()
	settings.quality_tier = Settings.TIER_DEV
	assert_true(settings.save())
	_main.start_new_game()
	var level: RootfallHollow = _main.level() as RootfallHollow
	assert_not_null(level, "a real level must be installed for the tier to reach")
	if level == null:
		return
	assert_eq(
		level.quality_tier,
		RootfallHollow.QualityTier.DEV,
		"Settings DEV must apply the level's DEV tier"
	)
	settings.quality_tier = Settings.TIER_HIGH
	assert_true(settings.save())
	_main._apply_settings()
	assert_eq(
		level.quality_tier,
		RootfallHollow.QualityTier.HIGH,
		"Settings HIGH must apply the level's HIGH tier"
	)
