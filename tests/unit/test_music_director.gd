extends GutTest
## Boss music: EventBus-driven crossfade, phase lift, ducking bus and Settings.

const DIRECTOR_SCRIPT: Script = preload("res://core/audio/music_director.gd")
const BOSS_WAV: String = "res://assets/audio/boss_loop.wav"
const SKARN_WAV: String = "res://assets/audio/skarn_loop.wav"
const AMBIENT_WAV: String = "res://assets/audio/forest_ambient_loop.wav"
const AMBIENT_DB: float = -14.0

var _autoload: Node = null


func before_each() -> void:
	# The real autoload also hears these signals; shorten its fades so it cannot
	# race the instance under test for the shared ambient player.
	_autoload = get_tree().root.get_node_or_null("MusicDirector")
	if _autoload != null:
		_autoload.set("crossfade_seconds", 0.02)
		_autoload.set("phase_seconds", 0.02)


func after_each() -> void:
	EventBus.boss_defeated.emit(null)


func _make_level() -> AudioStreamPlayer:
	var host: Node = Node.new()
	host.name = "LevelHost"
	add_child_autofree(host)
	var ambient: AudioStreamPlayer = AudioStreamPlayer.new()
	ambient.name = "AmbientLoop"
	ambient.bus = &"Music"
	ambient.stream = load(AMBIENT_WAV) as AudioStream
	ambient.volume_db = AMBIENT_DB
	ambient.autoplay = true
	host.add_child(ambient)
	return ambient


func _make_director() -> Node:
	var director: Node = DIRECTOR_SCRIPT.new()
	director.name = "DirectorUnderTest"
	director.set("crossfade_seconds", 0.02)
	director.set("phase_seconds", 0.02)
	add_child_autofree(director)
	return director


func test_boss_engaged_starts_boss_stream_on_music_bus() -> void:
	var ambient: AudioStreamPlayer = _make_level()
	var director: Node = _make_director()
	EventBus.boss_engaged.emit(null)
	assert_true(director.is_boss_active(), "director is in the boss state")
	assert_true(director.boss_player().playing, "boss stream started")
	assert_not_null(director.boss_player().stream, "boss stream loaded")
	assert_eq(director.boss_player().stream.resource_path, BOSS_WAV)
	assert_eq(director.boss_player().bus, &"Music", "boss player uses the Music bus")
	assert_eq(director.ambient_player(), ambient, "ambient found by node name without scene edits")


func test_skarn_swaps_the_loop_and_others_restore_the_default() -> void:
	_make_level()
	var director: Node = _make_director()
	var skarn: Skarn = (
		(load("res://actors/bosses/briar_hunter/skarn.tscn") as PackedScene).instantiate() as Skarn
	)
	autofree(skarn)
	EventBus.boss_engaged.emit(skarn)
	assert_eq(director.boss_player().stream.resource_path, SKARN_WAV)
	assert_true(director.boss_player().playing)
	var grukk: Node = (
		(load("res://actors/bosses/orc_brute/grukk.tscn") as PackedScene).instantiate()
	)
	autofree(grukk)
	EventBus.boss_engaged.emit(grukk)
	assert_eq(director.boss_player().stream.resource_path, BOSS_WAV, "Grukk keeps his loop")
	EventBus.boss_engaged.emit(skarn)
	EventBus.boss_engaged.emit(null)
	assert_eq(director.boss_player().stream.resource_path, BOSS_WAV, "no boss, default")


func test_boss_defeated_stops_boss_after_fade() -> void:
	var ambient: AudioStreamPlayer = _make_level()
	var director: Node = _make_director()
	EventBus.boss_engaged.emit(null)
	assert_true(director.boss_player().playing)
	EventBus.boss_defeated.emit(null)
	await get_tree().create_timer(0.1).timeout
	assert_false(director.boss_player().playing, "boss stream stopped after the fade")
	assert_false(director.is_boss_active())
	assert_almost_eq(ambient.volume_db, AMBIENT_DB, 0.2, "ambience restored")


func test_player_died_stops_boss_after_fade() -> void:
	_make_level()
	var director: Node = _make_director()
	EventBus.boss_engaged.emit(null)
	assert_true(director.boss_player().playing)
	EventBus.player_died.emit()
	await get_tree().create_timer(0.1).timeout
	assert_false(director.boss_player().playing, "death stops the boss loop")
	assert_false(director.is_boss_active())


func test_phase_two_lifts_the_loop_and_phase_one_resets_it() -> void:
	_make_level()
	var director: Node = _make_director()
	EventBus.boss_engaged.emit(null)
	EventBus.boss_phase_changed.emit(null, 2)
	await get_tree().create_timer(0.08).timeout
	assert_gt(director.boss_player().pitch_scale, 1.01, "phase 2 raises the tempo/pitch")
	EventBus.boss_phase_changed.emit(null, 1)
	await get_tree().create_timer(0.08).timeout
	assert_almost_eq(director.boss_player().pitch_scale, 1.0, 0.01, "phase 1 resets")


func test_reengage_keeps_the_original_ambient_level() -> void:
	var ambient: AudioStreamPlayer = _make_level()
	_make_director()
	EventBus.boss_engaged.emit(null)
	await get_tree().create_timer(0.08).timeout
	EventBus.boss_engaged.emit(null)
	EventBus.boss_defeated.emit(null)
	await get_tree().create_timer(0.1).timeout
	assert_almost_eq(
		ambient.volume_db, AMBIENT_DB, 0.2, "re-engage does not duck the restore level"
	)


func test_removing_level_returns_to_ambient() -> void:
	var host: Node = Node.new()
	host.name = "LevelHost"
	add_child_autofree(host)
	var ambient: AudioStreamPlayer = AudioStreamPlayer.new()
	ambient.name = "AmbientLoop"
	ambient.bus = &"Music"
	ambient.stream = load(AMBIENT_WAV) as AudioStream
	ambient.volume_db = AMBIENT_DB
	host.add_child(ambient)
	var director: Node = _make_director()
	EventBus.boss_engaged.emit(null)
	assert_true(director.boss_player().playing)
	host.queue_free()
	await get_tree().create_timer(0.1).timeout
	assert_false(director.boss_player().playing, "title return stops the boss loop")
	assert_false(director.is_boss_active())


func test_music_bus_has_sidechain_compressor_from_sfx() -> void:
	var music: int = AudioServer.get_bus_index(&"Music")
	assert_gte(music, 0, "Music bus exists")
	assert_gt(AudioServer.get_bus_effect_count(music), 0, "Music bus has an effect")
	var effect: AudioEffect = AudioServer.get_bus_effect(music, 0)
	assert_true(effect is AudioEffectCompressor, "ducking uses a compressor")
	var compressor: AudioEffectCompressor = effect as AudioEffectCompressor
	assert_eq(compressor.sidechain, &"SFX", "SFX is the sidechain source")
	assert_lte(compressor.threshold, -12.0, "threshold is a modest duck")
	assert_gte(compressor.ratio, 2.0)


func test_settings_volumes_still_apply() -> void:
	var director: Node = _make_director()
	_make_level()
	EventBus.boss_engaged.emit(null)
	assert_eq(director.boss_player().bus, &"Music")
	var music: int = AudioServer.get_bus_index(&"Music")
	var sfx: int = AudioServer.get_bus_index(&"SFX")
	var settings: Settings = Settings.new()
	settings.music_volume = 0.35
	settings.sfx_volume = 0.55
	settings.apply()
	assert_almost_eq(AudioServer.get_bus_volume_db(music), linear_to_db(0.35), 0.01)
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx), linear_to_db(0.55), 0.01)
	settings.music_volume = 0.8
	settings.sfx_volume = 0.9
	settings.apply()
