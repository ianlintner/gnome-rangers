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
