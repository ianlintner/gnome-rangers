class_name Settings
extends RefCounted
## Player-facing preferences, persisted to `user://settings.cfg`.
##
## Deliberately a plain RefCounted value object rather than an autoload: menus create one,
## edit it, call [method save], and the main scene calls [method apply]. Tests can redirect
## the file with [method configure_for_tests]. Only the small ConfigFile helper owns I/O.

const SECTION_INPUT := &"input"
const SECTION_VIDEO := &"video"
const SECTION_AUDIO := &"audio"
const SECTION_TUTORIAL := &"tutorial"

const DEFAULT_PATH := "user://settings.cfg"

## Saved quality values keep the on-disk indices (0 = DEV, 1 = HIGH); note this is the
## opposite order of RootfallHollow.QualityTier, so main.gd converts explicitly. The player
## sees two modes: Performance (DEV tier, the default when nothing is saved) and Quality
## (HIGH tier, opt-in). Legacy files may hold 2 (the old unimplemented ULTRA); it resolves
## to HIGH, exactly what it rendered before, so no third mode is ever presented.
const TIER_DEV: int = 0
const TIER_HIGH: int = 1
const TIER_LABEL_DEV: String = "Performance"
const TIER_LABEL_HIGH: String = "Quality"
const DEFAULT_TIER: int = TIER_DEV

static var _path: String = DEFAULT_PATH

@export_range(0.25, 2.0, 0.05) var mouse_sensitivity: float = 1.0
@export_range(0.25, 2.0, 0.05) var stick_sensitivity: float = 1.0
@export var invert_y: bool = false
@export_range(50.0, 100.0, 1.0) var fov: float = 70.0
@export_range(0.0, 1.0, 0.01) var master_volume: float = 1.0
@export_range(0.0, 1.0, 0.01) var music_volume: float = 0.8
@export_range(0.0, 1.0, 0.01) var sfx_volume: float = 0.9
@export_range(0, 1, 1) var quality_tier: int = DEFAULT_TIER
## True once the first-run controls card has been dismissed.
@export var seen_tutorial: bool = false


## Redirects the config path; used by tests and nothing else.
static func configure_for_tests(path: String) -> void:
	_path = path


## Maps any saved index onto the two presented modes: <= 0 is DEV, anything higher
## (including legacy 2 and out-of-range values) is HIGH.
static func normalize_tier(value: int) -> int:
	return TIER_DEV if value <= TIER_DEV else TIER_HIGH


static func tier_label(value: int) -> String:
	return TIER_LABEL_DEV if normalize_tier(value) == TIER_DEV else TIER_LABEL_HIGH


static func config_path() -> String:
	return _path


## Removes a redirected test config so headless runs do not litter user://.
## The player's real settings file is deliberately never removed here.
static func discard_test_config(path: String = _path) -> void:
	if path == DEFAULT_PATH:
		return
	var absolute: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(absolute):
		DirAccess.remove_absolute(absolute)


func save() -> bool:
	var config := ConfigFile.new()
	# Preserve other sections such as legacy control bindings.
	if FileAccess.file_exists(_path) and config.load(_path) != OK:
		return false
	config.set_value(SECTION_INPUT, &"mouse_sensitivity", mouse_sensitivity)
	config.set_value(SECTION_INPUT, &"stick_sensitivity", stick_sensitivity)
	config.set_value(SECTION_INPUT, &"invert_y", invert_y)
	config.set_value(SECTION_VIDEO, &"fov", fov)
	config.set_value(SECTION_VIDEO, &"quality_tier", quality_tier)
	config.set_value(SECTION_AUDIO, &"master_volume", master_volume)
	config.set_value(SECTION_AUDIO, &"music_volume", music_volume)
	config.set_value(SECTION_AUDIO, &"sfx_volume", sfx_volume)
	config.set_value(SECTION_TUTORIAL, &"seen_tutorial", seen_tutorial)
	return config.save(_path) == OK


func load() -> bool:
	var config := ConfigFile.new()
	var result: Error = config.load(_path)
	if result != OK:
		return false
	# Old profiles stored a single sensitivity. Migrate each missing key independently.
	var legacy := _finite_number(config.get_value(&"controls", &"look_sensitivity", 1.0), 1.0)
	if legacy <= 0.0:
		legacy = 1.0
	var mouse: Variant = config.get_value(SECTION_INPUT, &"mouse_sensitivity", legacy)
	var stick: Variant = config.get_value(SECTION_INPUT, &"stick_sensitivity", legacy)
	var invert: Variant = config.get_value(
		SECTION_INPUT, &"invert_y", config.get_value(&"controls", &"invert_y", false)
	)
	mouse_sensitivity = clampf(_finite_number(mouse, 1.0), 0.25, 2.0)
	stick_sensitivity = clampf(_finite_number(stick, 1.0), 0.25, 2.0)
	invert_y = invert if invert is bool else false
	fov = clampf(_finite_number(config.get_value(SECTION_VIDEO, &"fov", fov), 70.0), 50.0, 100.0)
	master_volume = clampf(
		float(config.get_value(SECTION_AUDIO, &"master_volume", master_volume)), 0.0, 1.0
	)
	music_volume = clampf(
		float(config.get_value(SECTION_AUDIO, &"music_volume", music_volume)), 0.0, 1.0
	)
	sfx_volume = clampf(float(config.get_value(SECTION_AUDIO, &"sfx_volume", sfx_volume)), 0.0, 1.0)
	quality_tier = normalize_tier(
		int(config.get_value(SECTION_VIDEO, &"quality_tier", DEFAULT_TIER))
	)
	seen_tutorial = bool(config.get_value(SECTION_TUTORIAL, &"seen_tutorial", seen_tutorial))
	return true


static func _finite_number(value: Variant, fallback: float) -> float:
	if not (value is float or value is int):
		return fallback
	return float(value) if is_finite(float(value)) else fallback


## Apply audio now. GameFlow passes camera and graphics settings to the active scene.
func apply() -> void:
	_set_bus_volume(&"Master", master_volume)
	_set_bus_volume(&"Music", music_volume)
	_set_bus_volume(&"SFX", sfx_volume)


func _set_bus_volume(bus_name: StringName, volume: float) -> void:
	var bus_index: int = AudioServer.get_bus_index(bus_name)
	if bus_index < 0:
		return
	AudioServer.set_bus_volume_db(bus_index, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(bus_index, volume <= 0.0)
