extends GutTest
## Mount-settle and checkpoint-chime cues: routing, waveform limits, pinned hashes, volume.

const SFX_DIR: String = "res://assets/audio/sfx/"
const SETTLE: StringName = &"mount_settle"
const CHIME: StringName = &"checkpoint_chime"
const SIP: StringName = &"flask_sip"
const HASHES: Dictionary = {
	"armour_hit": "c63cf9b0c70c390db82a31692fa7ea0ea225cdf978fb2ce7b527687c17f2b7fb",
	"arrow_impact": "71e4a7545496d66e3700f708c01168a69577e415ff87271c2ecb93e2a0a8885f",
	"arrow_loose": "1ea54bda7c78d04b000d6f644f00517f1c1437cc45cc3063736a1ea6a25a5a25",
	"checkpoint_chime": "dc468d8944b2bf4df7cff41d2e183f3716943b927d0f2bfc283f11bcd66c1d70",
	"flask_sip": "ec30a445eadf34a2bbce353f92b3fd52a918b2ef9df423c840e0b5f42cd0dc52",
	"flesh_hit": "d4d925fcd5af578d3b23a68038e18393dd8295949a99a12310dfd04eee2427bb",
	"grukk_roar": "a0f4086b02149242f8d6397c6caf5e59918a0e9582a138161651188a23e295cf",
	"grukk_slam": "03d0f994894827416cfde3ae17cbd514fd9d8a4f5d9734d29e2ca801684bc702",
	"mount_settle": "3ffb5b1df217eb510eb86e79bb0e0be4c003b48cde9cf35d0ebd7680ec99e5e0",
	"pounce": "3907444a598242b986d407aa3c4df60989be79c737efc68e1865b5d054a8608e",
	"swing": "338b10870f52fcaad7ce8a32f2d6c674b114980c4981cc1861ae5b00d03cb035",
	"ui_back": "da00c1779d8cbf193ed37a2d34d27c03504b87210d381aedb960b1525c7933e3",
	"ui_confirm": "11941ec40a8cb40aa7a260a0f4b9ac4ce82051502f1020290b0a1840782b5c76",
	"whistle": "f918aadc6468e82b9630533a4e17d22ab640735455403cabde65147d96cf75ed",
}

var _sfx: Node = null


func before_each() -> void:
	_sfx = get_tree().root.get_node("SFX")
	_stop_all()


func after_each() -> void:
	_stop_all()


func _stop_all() -> void:
	for child: Node in _sfx.get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()


func _player(cue: StringName) -> AudioStreamPlayer:
	return _sfx.get_node(String(cue)) as AudioStreamPlayer


func _listeners(sig: Signal) -> int:
	var count: int = 0
	for connection: Dictionary in sig.get_connections():
		if (connection["callable"] as Callable).get_object() == _sfx:
			count += 1
	return count


## Peak of the committed source WAV (16-bit mono PCM, 44-byte header); the imported
## stream is QOA-compressed, so its `data` is not raw PCM.
func _peak(cue: StringName) -> float:
	var data: PackedByteArray = FileAccess.get_file_as_bytes(SFX_DIR + "%s.wav" % cue)
	var peak: int = 0
	for i: int in range(44, data.size() - 1, 2):
		peak = maxi(peak, absi(data.decode_s16(i)))
	return float(peak) / 32768.0


func test_bank_players_use_sfx_bus() -> void:
	for cue: StringName in [SETTLE, CHIME, SIP]:
		var player: AudioStreamPlayer = _player(cue)
		assert_not_null(player, "%s player exists" % cue)
		assert_eq(player.bus, &"SFX")
		assert_not_null(player.stream)


func test_mounted_plays_only_settle() -> void:
	EventBus.mount_mounted.emit()
	assert_true(_player(SETTLE).playing)
	assert_false(_player(CHIME).playing)


func test_rested_plays_only_chime() -> void:
	EventBus.checkpoint_rested.emit(null)
	assert_true(_player(CHIME).playing)
	assert_false(_player(SETTLE).playing)


func test_flask_used_plays_only_the_sip() -> void:
	EventBus.flask_used.emit(null)
	assert_true(_player(SIP).playing)
	assert_false(_player(SETTLE).playing)
	assert_false(_player(CHIME).playing)


func test_whistle_and_pounce_do_not_trigger_confirm_cues() -> void:
	EventBus.cat_whistled.emit()
	EventBus.cat_pounced.emit()
	assert_false(_player(SETTLE).playing, "whistle alone is not a mount")
	assert_false(_player(CHIME).playing)


func test_single_listener_survives_reset_and_repeat() -> void:
	assert_eq(_listeners(EventBus.mount_mounted), 1)
	assert_eq(_listeners(EventBus.checkpoint_rested), 1)
	for round_index: int in 3:
		GameState.reset_run()
		EventBus.mount_mounted.emit()
		assert_true(_player(SETTLE).playing, "ride %d" % round_index)
		EventBus.checkpoint_rested.emit(null)
		assert_true(_player(CHIME).playing, "rest %d" % round_index)
		_stop_all()
	assert_eq(_listeners(EventBus.mount_mounted), 1)
	assert_eq(_listeners(EventBus.checkpoint_rested), 1)


func test_new_cues_are_short_nonsilent_and_below_minus_one_dbfs() -> void:
	var limit: float = db_to_linear(-1.0)
	for cue: StringName in [SETTLE, CHIME, SIP]:
		var stream: AudioStreamWAV = load(SFX_DIR + "%s.wav" % cue) as AudioStreamWAV
		assert_not_null(stream)
		assert_lt(stream.get_length(), 1.0, "%s is a one-shot" % cue)
		var peak: float = _peak(cue)
		assert_gt(peak, 0.5, "%s is not silent" % cue)
		assert_lte(peak, limit, "%s peak <= -1 dBFS" % cue)


func test_wav_hashes_pinned_and_unrelated_unchanged() -> void:
	for cue: String in HASHES:
		assert_eq(FileAccess.get_sha256(SFX_DIR + "%s.wav" % cue), HASHES[cue], cue)


func test_sfx_zero_mutes_and_restores_without_touching_music() -> void:
	var sfx_bus: int = AudioServer.get_bus_index(&"SFX")
	var music_bus: int = AudioServer.get_bus_index(&"Music")
	var settings: Settings = Settings.new()
	settings.music_volume = 0.8
	settings.sfx_volume = 0.9
	settings.apply()
	var music_db: float = AudioServer.get_bus_volume_db(music_bus)
	settings.sfx_volume = 0.0
	settings.apply()
	assert_lt(AudioServer.get_bus_volume_db(sfx_bus), -60.0, "SFX muted at zero")
	assert_almost_eq(AudioServer.get_bus_volume_db(music_bus), music_db, 0.001, "Music unaffected")
	EventBus.mount_mounted.emit()
	assert_eq(_player(SETTLE).bus, &"SFX", "cue still routes through the muted bus")
	settings.sfx_volume = 0.9
	settings.apply()
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx_bus), linear_to_db(0.9), 0.01)
	assert_almost_eq(AudioServer.get_bus_volume_db(music_bus), music_db, 0.001)
