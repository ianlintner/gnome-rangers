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


## A malformed section and an unfinished container return different errors.
## Both leave complete entries in ConfigFile; never treat I/O errors as damage.
static func _is_damaged(result: Error) -> bool:
	return result == ERR_PARSE_ERROR or result == ERR_FILE_CORRUPT


func _write_file(path: String, data: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var success := file.store_buffer(data)
	file.close()
	return success


## A full volume can report success until close. Reopen and check all bytes
## before either trusting a backup or replacing a player's only good copy.
func _write_verified(path: String, data: PackedByteArray) -> bool:
	if data.is_empty() or FileAccess.file_exists(path):
		return false
	if _write_file(path, data) and FileAccess.get_file_as_bytes(path) == data:
		return true
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return false


func _backup_damaged_file(original: String) -> bool:
	var file := FileAccess.open(original, FileAccess.READ)
	if file == null:
		return false
	var length := file.get_length()
	var raw := file.get_buffer(length)
	file.close()
	if raw.size() != length:
		return false
	var backup := original + ".corrupt"
	var suffix := 0
	while FileAccess.file_exists(backup):
		suffix += 1
		backup = original + ".corrupt.%d" % suffix
	return _write_verified(backup, raw)


func _replace_profile(config: ConfigFile, damaged: bool) -> bool:
	var original := ProjectSettings.globalize_path(_path)
	var staged := original + ".writing.%d" % Time.get_ticks_usec()
	if not _write_verified(staged, config.encode_to_text().to_utf8_buffer()):
		return false
	if not damaged or _backup_damaged_file(original):
		if DirAccess.rename_absolute(staged, original) == OK:
			return true
	DirAccess.remove_absolute(staged)
	return false


func save() -> bool:
	var config := ConfigFile.new()
	var error := config.load(_path) if FileAccess.file_exists(_path) else OK
	if error != OK and not _is_damaged(error):
		return false
	_save_gain(config, &"mouse_sensitivity", mouse_sensitivity)
	_save_gain(config, &"stick_sensitivity", stick_sensitivity)
	config.set_value(SECTION_INPUT, &"invert_y", invert_y)
	config.set_value(SECTION_VIDEO, &"fov", fov)
	config.set_value(SECTION_VIDEO, &"quality_tier", quality_tier)
	config.set_value(SECTION_AUDIO, &"master_volume", master_volume)
	config.set_value(SECTION_AUDIO, &"music_volume", music_volume)
	config.set_value(SECTION_AUDIO, &"sfx_volume", sfx_volume)
	config.set_value(SECTION_TUTORIAL, &"seen_tutorial", seen_tutorial)
	return _replace_profile(config, _is_damaged(error))


func load() -> bool:
	var config := ConfigFile.new()
	var result: Error = config.load(_path)
	# ConfigFile keeps complete entries before a syntax error. Recover those
	# preferences now; the first successful save also preserves the raw file.
	if result != OK and not _is_damaged(result):
		return false
	mouse_sensitivity = _gain(config, &"mouse_sensitivity")
	stick_sensitivity = _gain(config, &"stick_sensitivity")
	var invert: Variant = config.get_value(
		SECTION_INPUT, &"invert_y", config.get_value(&"controls", &"invert_y", false)
	)
	invert_y = invert if invert is bool else false
	fov = clampf(_finite_number(config.get_value(SECTION_VIDEO, &"fov", fov), 70.0), 50.0, 100.0)
	master_volume = _volume(config, &"master_volume", master_volume)
	music_volume = _volume(config, &"music_volume", music_volume)
	sfx_volume = _volume(config, &"sfx_volume", sfx_volume)
	var tier: Variant = config.get_value(SECTION_VIDEO, &"quality_tier", DEFAULT_TIER)
	quality_tier = TIER_HIGH if _finite_number(tier, DEFAULT_TIER) >= 1.0 else TIER_DEV
	var seen: Variant = config.get_value(SECTION_TUTORIAL, &"seen_tutorial", seen_tutorial)
	seen_tutorial = seen if seen is bool else false
	return true


## Only explicit per-device keys use the menu bounds. The original camera
## accepted any finite positive [controls] look_sensitivity.
static func _gain(config: ConfigFile, key: StringName) -> float:
	if config.has_section_key(SECTION_INPUT, key):
		var explicit := _finite_number(config.get_value(SECTION_INPUT, key), 1.0)
		return clampf(explicit, 0.25, 2.0)
	var legacy := _finite_number(config.get_value(&"controls", &"look_sensitivity", 1.0), 1.0)
	return legacy if legacy > 0.0 else 1.0


static func _save_gain(config: ConfigFile, key: StringName, value: float) -> void:
	# An unrelated save must not turn an inherited value into a clamped override.
	if (
		config.has_section_key(&"controls", &"look_sensitivity")
		and not config.has_section_key(SECTION_INPUT, key)
		and value == _gain(config, key)
	):
		return
	config.set_value(SECTION_INPUT, key, value)


static func _volume(config: ConfigFile, key: StringName, fallback: float) -> float:
	var value: Variant = config.get_value(SECTION_AUDIO, key, fallback)
	return clampf(_finite_number(value, fallback), 0.0, 1.0)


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
