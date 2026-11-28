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

## Quality tier indices match RootfallHollow.QualityTier where they overlap (0 = DEV,
## 1 = HIGH). Index 2 is reserved for an ULTRA preset and clamps to HIGH for now.
const TIER_DEV: int = 0
const TIER_HIGH: int = 1
const TIER_ULTRA: int = 2

static var _path: String = DEFAULT_PATH

@export_range(0.25, 2.0, 0.05) var mouse_sensitivity: float = 1.0
@export_range(0.25, 2.0, 0.05) var stick_sensitivity: float = 1.0
@export var invert_y: bool = false
@export_range(50.0, 100.0, 1.0) var fov: float = 70.0
@export_range(0.0, 1.0, 0.01) var master_volume: float = 1.0
@export_range(0.0, 1.0, 0.01) var music_volume: float = 0.8
@export_range(0.0, 1.0, 0.01) var sfx_volume: float = 0.9
@export_range(0, 2, 1) var quality_tier: int = TIER_HIGH
## True once the first-run controls card has been dismissed.
@export var seen_tutorial: bool = false


## Redirects the config path; used by tests and nothing else.
static func configure_for_tests(path: String) -> void:
	_path = path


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
	mouse_sensitivity = clampf(
		float(config.get_value(SECTION_INPUT, &"mouse_sensitivity", mouse_sensitivity)), 0.25, 2.0
	)
	stick_sensitivity = clampf(
		float(config.get_value(SECTION_INPUT, &"stick_sensitivity", stick_sensitivity)), 0.25, 2.0
	)
	invert_y = bool(config.get_value(SECTION_INPUT, &"invert_y", invert_y))
	fov = clampf(float(config.get_value(SECTION_VIDEO, &"fov", fov)), 50.0, 100.0)
	master_volume = clampf(
		float(config.get_value(SECTION_AUDIO, &"master_volume", master_volume)), 0.0, 1.0
	)
	music_volume = clampf(
		float(config.get_value(SECTION_AUDIO, &"music_volume", music_volume)), 0.0, 1.0
	)
	sfx_volume = clampf(float(config.get_value(SECTION_AUDIO, &"sfx_volume", sfx_volume)), 0.0, 1.0)
	quality_tier = clampi(int(config.get_value(SECTION_VIDEO, &"quality_tier", quality_tier)), 0, 2)
	seen_tutorial = bool(config.get_value(SECTION_TUTORIAL, &"seen_tutorial", seen_tutorial))
	return true


## Applies audio/video settings immediately. Input and FOV values are read by their owners.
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
