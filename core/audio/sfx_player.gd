extends Node
## Autoload that maps the existing EventBus signals to the procedural one-shot bank.
## Players are created once and routed through the SFX bus; no actor owns a player.

const BANK: Dictionary = {
	&"swing": "res://assets/audio/sfx/swing.wav",
	&"flesh_hit": "res://assets/audio/sfx/flesh_hit.wav",
	&"armour_hit": "res://assets/audio/sfx/armour_hit.wav",
	&"arrow_loose": "res://assets/audio/sfx/arrow_loose.wav",
	&"arrow_impact": "res://assets/audio/sfx/arrow_impact.wav",
	&"whistle": "res://assets/audio/sfx/whistle.wav",
	&"pounce": "res://assets/audio/sfx/pounce.wav",
	&"grukk_roar": "res://assets/audio/sfx/grukk_roar.wav",
	&"grukk_slam": "res://assets/audio/sfx/grukk_slam.wav",
	&"ui_confirm": "res://assets/audio/sfx/ui_confirm.wav",
	&"ui_back": "res://assets/audio/sfx/ui_back.wav",
	&"mount_settle": "res://assets/audio/sfx/mount_settle.wav",
	&"checkpoint_chime": "res://assets/audio/sfx/checkpoint_chime.wav",
	&"flask_sip": "res://assets/audio/sfx/flask_sip.wav",
}

var _players: Dictionary[StringName, AudioStreamPlayer] = {}


func _ready() -> void:
	# UI cues fire from the pause menu; the players must keep processing while paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for cue: StringName in BANK.keys():
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.name = String(cue)
		player.bus = &"SFX"
		player.stream = load(BANK[cue]) as AudioStream
		add_child(player)
		_players[cue] = player
	EventBus.hit_feedback.connect(_on_hit_feedback)
	EventBus.attack_swung.connect(_on_attack_swung)
	EventBus.arrow_loose.connect(_on_arrow_loose)
	EventBus.cat_whistled.connect(_on_cat_whistled)
	EventBus.cat_pounced.connect(_on_cat_pounced)
	EventBus.boss_roar.connect(_on_boss_roar)
	EventBus.boss_slam.connect(_on_boss_slam)
	EventBus.ui_sound.connect(_on_ui_sound)
	# Confirmation cues: only the completed mount and a completed rest, never proximity.
	EventBus.mount_mounted.connect(_on_mount_mounted)
	EventBus.checkpoint_rested.connect(_on_checkpoint_rested)
	EventBus.flask_used.connect(_on_flask_used)


func _play(cue: StringName) -> void:
	if not _players.has(cue):
		return
	var player: AudioStreamPlayer = _players[cue]
	if not player.playing:
		player.play()


func _on_hit_feedback(info: DamageInfo) -> void:
	if info.damage_type == &"arrow":
		_play(&"arrow_impact")
	elif info.target is BossBase or info.is_weak_point:
		_play(&"armour_hit")
	else:
		_play(&"flesh_hit")


func _on_attack_swung(actor: Node) -> void:
	if actor != null and actor.is_in_group(&"player"):
		_play(&"swing")


func _on_arrow_loose(shooter: Node) -> void:
	if shooter != null and shooter.is_in_group(&"player"):
		_play(&"arrow_loose")


func _on_cat_whistled() -> void:
	_play(&"whistle")


func _on_cat_pounced() -> void:
	_play(&"pounce")


func _on_mount_mounted() -> void:
	_play(&"mount_settle")


func _on_checkpoint_rested(_checkpoint: Node) -> void:
	_play(&"checkpoint_chime")


func _on_flask_used(_actor: Node) -> void:
	_play(&"flask_sip")


func _on_boss_roar(_boss: Node) -> void:
	_play(&"grukk_roar")


func _on_boss_slam(_boss: Node) -> void:
	_play(&"grukk_slam")


func _on_ui_sound(action: StringName) -> void:
	if action == &"back" or action == &"ui_back":
		_play(&"ui_back")
	else:
		_play(&"ui_confirm")
